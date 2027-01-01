import assert from "node:assert/strict";
import { createHash, generateKeyPairSync, type KeyObject, sign } from "node:crypto";
import { test } from "node:test";
import { aggregate } from "../src/aggregator.ts";
import { devVerifier } from "../src/attest/dev.ts";
import type { DeviceRegistry } from "../src/attest/types.ts";
import type { Context } from "../src/context.ts";
import NG_WORDS from "../src/ng-words.json" with { type: "json" };
import { cellCenter, groupCells } from "../src/geo.ts";
import { findDemo, saveDemo, type Demo } from "../src/model.ts";
import { authorOf, setRestricted } from "../src/moderation.ts";
import { MemoryObjects } from "../src/objects.ts";
import { handle } from "../src/router.ts";
import { MemoryStore, type Store } from "../src/store.ts";
import { CachedStore } from "../src/store-cached.ts";
import { FirestoreStore } from "../src/store-firestore.ts";

const PLACE = { latitude: 35.6759, longitude: 139.7448 };
const NOON = Date.parse("2027-03-07T12:00:00+09:00");

// FIRESTORE_EMULATOR_HOST があれば、同じテストを Firestore エミュレータに対して行う
let stores = 0;
// クラウドと同じく使い回しを挟むので、書き換えた後に古い内容が返れば、テストが落ちる
const newStore = (now: () => number): Store =>
  new CachedStore(
    process.env.FIRESTORE_EMULATOR_HOST
      ? new FirestoreStore({ root: `test-${process.pid}-${Date.now()}-${++stores}`, now })
      : new MemoryStore(now),
    { now },
  );

function setup(devices?: DeviceRegistry) {
  const clock = { now: NOON };
  const notices: string[] = [];
  const logs = new MemoryObjects();
  const heatmap = new MemoryObjects();
  const ctx: Context = {
    store: newStore(() => clock.now),
    logs,
    heatmap,
    verifiers: [devVerifier()],
    devices,
    tokenSecret: "test",
    now: () => clock.now,
    notify: async (_, message) => void notices.push(message),
  };
  return { ctx, clock, notices, logs, heatmap };
}

type Setup = ReturnType<typeof setup>;

async function seed({ ctx }: Setup) {
  await saveDemo(ctx.store, {
    id: "demo1",
    title: "テストのデモ",
    startAt: new Date("2027-03-07T14:00:00+09:00").toISOString(),
    endAt: new Date("2027-03-07T16:00:00+09:00").toISOString(),
    startPoint: PLACE,
    radiusMeters: 500,
  });
}

async function call(s: Setup, method: string, path: string, options: { body?: unknown; token?: string; proof?: (body: Buffer) => string; headers?: Record<string, string> } = {}) {
  const url = new URL(path, "http://x");
  const body = Buffer.from(options.body === undefined ? "" : JSON.stringify(options.body));
  const response = await handle(s.ctx, {
    method,
    path: `/v1${url.pathname}`,
    query: Object.fromEntries(url.searchParams),
    headers: {
      "x-app-version": "1.0",
      "x-platform": "ios",
      authorization: options.token && `Bearer ${options.token}`,
      "x-integrity-proof": options.proof?.(body),
      ...options.headers,
    },
    body,
  });
  return { status: response.status, body: response.body as any };
}

/** アプリ側の開発用の鍵と同じ動き */
class Device {
  private key: KeyObject;
  readonly attestation: Buffer;
  private counter = 0;
  accountId = "";
  secret = "";
  token = "";
  private s: Setup;

  constructor(s: Setup) {
    this.s = s;
    const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
    this.key = privateKey;
    const jwk = publicKey.export({ format: "jwk" });
    this.attestation = Buffer.concat([Buffer.from([4]), Buffer.from(jwk.x!, "base64url"), Buffer.from(jwk.y!, "base64url")]);
  }

  proof = (body: Buffer) => {
    const counter = Buffer.alloc(4);
    counter.writeUInt32BE(++this.counter);
    return Buffer.concat([counter, sign("sha256", Buffer.concat([counter, body]), this.key)]).toString("base64");
  };

  async challenge() {
    return (await call(this.s, "POST", "/challenge")).body.challenge as string;
  }

  async register(extra: object = {}) {
    const res = await call(this.s, "POST", "/devices", {
      body: {
        challenge: await this.challenge(),
        provider: "dev",
        keyId: createHash("sha256").update(this.attestation).digest("base64"),
        attestation: this.attestation.toString("base64"),
        ...extra,
      },
    });
    if (res.status === 200) ({ accountId: this.accountId, recoverySecret: this.secret } = res.body);
    return res;
  }

  async login() {
    const res = await call(this.s, "POST", "/sessions", {
      body: { challenge: await this.challenge(), accountId: this.accountId },
      proof: this.proof,
    });
    this.token = res.body.token;
    return res;
  }

  location(patch: object = {}) {
    return { ...PLACE, horizontalAccuracy: 10, capturedAt: new Date(this.s.clock.now).toISOString(), simulated: false, externalAccessory: false, ...patch };
  }

  async checkIn(patch: object = {}, demoId = "demo1") {
    return call(this.s, "POST", `/demos/${demoId}/checkin`, {
      token: this.token,
      proof: this.proof,
      body: { challenge: await this.challenge(), demoId, location: this.location(patch) },
    });
  }

  request(method: string, path: string, body?: unknown, headers?: Record<string, string>) {
    return call(this.s, method, path, { token: this.token, body, headers });
  }
}

async function member(s: Setup) {
  const device = new Device(s);
  await device.register();
  await device.login();
  return device;
}

test("参加認証して、履歴と 5 分刻みの時刻が残る", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  s.clock.now = NOON + 7 * 60_000 + 12_345;
  const res = await a.checkIn();
  assert.equal(res.status, 200);
  assert.equal(res.body.joinedAt, "2027-03-07T03:05:00Z");
  const { counted, ...record } = res.body;
  assert.equal(counted, true);
  assert.deepEqual((await a.request("GET", "/me/history")).body.items, [record]);
});

test("同じアカウントの 2 回目は、最初の記録を返すだけ", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const first = await a.checkIn();
  s.clock.now += 10 * 60_000;
  assert.deepEqual((await a.checkIn()).body, { ...first.body, counted: false });
  assert.equal((await s.ctx.store.query("DEMO#demo1", { prefix: "CHECKIN#" })).length, 1);
});

test("条件を満たさない参加認証は理由を返し、件数を数える", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const cases: [object, string][] = [
    [{ latitude: PLACE.latitude + 0.01 }, "outside_area"],
    [{ horizontalAccuracy: 150 }, "low_accuracy"],
    [{ simulated: true }, "simulated_location"],
    [{ externalAccessory: true }, "simulated_location"],
    [{ capturedAt: new Date(NOON - 60_000).toISOString() }, "stale_location"],
  ];
  for (const [patch, code] of cases) assert.equal((await a.checkIn(patch)).body.code, code);
  s.clock.now = NOON + 86_400_000;
  await a.login();
  assert.equal((await a.checkIn()).body.code, "not_event_day");
  const rejected = await s.ctx.store.get("DEMO#demo1", "REJECTED");
  assert.equal(rejected!.simulated_location, 2);
  assert.equal(rejected!.outside_area, 1);
});

test("開催日なら開催時間の外でも認証できる", async () => {
  const s = setup();
  await seed(s);
  s.clock.now = Date.parse("2027-03-07T00:01:00+09:00");
  const a = await member(s);
  assert.equal((await a.checkIn()).status, 200);
});

test("署名の使い回し、改ざん、challenge の再利用は拒否する", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const challenge = await a.challenge();
  const body = { challenge, accountId: a.accountId };
  let used = "";
  const first = await call(s, "POST", "/sessions", { body, proof: (b) => (used = a.proof(b)) });
  assert.equal(first.status, 200);
  assert.equal((await call(s, "POST", "/sessions", { body, proof: () => used })).status, 401);
  const tampered = await call(s, "POST", "/sessions", {
    body: { challenge: await a.challenge(), accountId: a.accountId },
    proof: () => a.proof(Buffer.from("{}")),
  });
  assert.equal(tampered.status, 401);
  const other = await member(s);
  const stolen = await call(s, "POST", "/sessions", {
    body: { challenge: await a.challenge(), accountId: a.accountId },
    proof: other.proof,
  });
  assert.equal(stolen.status, 401);
});

test("同じ鍵で別のアカウントは作れない。復旧は秘密値が必要", async () => {
  const s = setup();
  const a = await member(s);
  const { accountId, secret } = a;
  assert.equal((await a.register()).status, 401);
  const next = new Device(s);
  assert.equal((await next.register({ recovery: { accountId, secret: "wrong" } })).body.code, "recovery_failed");
  assert.equal((await next.register({ recovery: { accountId, secret } })).status, 200);
  assert.equal(next.accountId, accountId);
  // 別の端末に移った後も、同じ値で戻れる
  assert.equal(next.secret, secret);
  assert.equal((await next.login()).status, 200);
});

test("再登録した端末は、主な人数から除いて別に数える", async () => {
  const registered = new Set<string>();
  const s = setup({
    async markRegistered(token) {
      const wasRegistered = registered.has(token);
      registered.add(token);
      return { wasRegistered };
    },
  });
  await seed(s);
  assert.equal((await new Device(s).register()).status, 400, "端末トークンがなければ登録できない");
  s.ctx.allowSimulatedLocation = true;
  assert.equal((await new Device(s).register()).status, 200, "staging の開発用の認証は、トークンがなくても登録できる");
  s.ctx.allowSimulatedLocation = false;
  const devices: Device[] = [];
  for (const token of ["phone-a", "phone-a", "phone-b"]) {
    const d = new Device(s);
    await d.register({ deviceToken: token });
    await d.login();
    const joined = await d.checkIn();
    // 同じ端末で登録し直した当日の参加は、数えないことを返す
    assert.equal(joined.body.counted, devices.length !== 1);
    assert.equal((await d.checkIn()).body.counted, false, "参加済みなら増えない");
    devices.push(d);
  }
  s.clock.now = Date.parse("2027-03-08T00:10:00+09:00");
  await aggregate(s.ctx);
  const count = await call(s, "GET", "/public/demos/demo1/count");
  assert.deepEqual([count.body.total, count.body.reRegistered], [2, 1]);
  assert.equal(count.body.duringEventHours, 0);

  // 登録し直した端末も、翌日からは普通に数える
  await saveDemo(s.ctx.store, {
    id: "demo2", title: "翌日のデモ", startPoint: PLACE, radiusMeters: 500,
    startAt: new Date("2027-03-08T14:00:00+09:00").toISOString(), endAt: new Date("2027-03-08T16:00:00+09:00").toISOString(),
  });
  await devices[1].login();
  assert.equal((await devices[1].checkIn({}, "demo2")).status, 200);
  s.clock.now += 86_400_000;
  await aggregate(s.ctx);
  const next = await call(s, "GET", "/public/demos/demo2/count");
  assert.deepEqual([next.body.total, next.body.reRegistered], [1, 0]);
});

test("集計、認証ログの連鎖、確定、公開ヒートマップ", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const b = await member(s);
  await a.checkIn();
  await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  s.clock.now += 6 * 60_000;
  await aggregate(s.ctx);
  await b.checkIn();
  // b は会場の中で 300m ほど離れている
  await b.request("POST", "/demos/demo1/ping", { location: b.location({ latitude: PLACE.latitude + 0.0027 }) });
  await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  s.clock.now += 6 * 60_000;
  await aggregate(s.ctx);

  const snapshot = await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  assert.deepEqual(snapshot.body.cells, [], "1 人だけのマスは出さない");
  assert.equal(snapshot.body.total, 2);

  // a と同じ場所に 2 人目が来ると、そのマスが出る
  const c = await member(s);
  await c.checkIn();
  await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  await b.request("POST", "/demos/demo1/ping", { location: b.location({ latitude: PLACE.latitude + 0.0027 }) });
  await c.request("POST", "/demos/demo1/ping", { location: c.location() });
  s.clock.now += 6 * 60_000;
  await aggregate(s.ctx);
  const together = await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  assert.deepEqual(together.body.cells.map((cell: any) => cell.count), [2]);

  const [first, second] = await Promise.all(["000001", "000002"].map((n) => s.logs.get(`logs/demo1/${n}.jsonl`)));
  assert.equal(JSON.parse(second!.split("\n")[0]).previousHash, createHash("sha256").update(first!).digest("hex"));
  assert.ok(!first!.includes(a.accountId), "ログにアカウント ID を入れない");
  assert.ok(!first!.includes(String(PLACE.latitude)), "ログに正確な座標を入れない");

  assert.equal((await call(s, "GET", "/public/demos/demo1/count")).status, 404);
  assert.equal((await a.request("GET", "/me/history")).body.items[0].total, undefined, "確定前は付けない");
  s.clock.now = Date.parse("2027-03-08T00:10:00+09:00");
  await aggregate(s.ctx);
  await aggregate(s.ctx);
  const count = await call(s, "GET", "/public/demos/demo1/count");
  assert.equal(count.body.total, 3);
  await a.login(); // 翌日なのでトークンは切れている
  const listed = async () => (await a.request("GET", "/demos?from=2027-03-01&to=2027-03-31")).body.demos.find((d: any) => d.id === "demo1");
  assert.equal((await listed()).total, 3, "確定した人数はデモにも付く");
  await saveDemo(s.ctx.store, { ...(await findDemo(s.ctx.store, "demo1")), total: undefined });
  assert.equal((await listed()).total, 3, "登録し直しても残る");
  assert.equal((await a.request("GET", "/me/history")).body.items[0].total, 3, "確定後は履歴にも人数が付く");
  await s.ctx.store.delete("DEMO#demo1", "SUMMARY");
  assert.equal((await a.request("GET", "/me/history")).body.items[0].total, 3, "履歴に写した後は、デモの確定値を読まない");
  await s.ctx.store.put({ pk: "DEMO#demo1", sk: "SUMMARY", total: 3 });
  const summary = await s.logs.get("logs/demo1/summary.json");
  assert.equal(count.body.logHash, createHash("sha256").update(summary!).digest("hex"));
  const heatmap = await call(s, "GET", "/public/demos/demo1/heatmap");
  assert.ok(heatmap.body.frames.length > 0);
  // 開催日の後に公開する分布には、1 人のマスも出す
  assert.deepEqual(heatmap.body.frames.at(-1).cells.map((cell: any) => cell.count).sort(), [1, 2]);
});

test("参加の終了と再開は、認証ログに行を書き足す", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  s.clock.now += 6 * 60_000;
  await a.request("POST", "/demos/demo1/leave");
  s.clock.now += 6 * 60_000;
  await a.checkIn();
  s.clock.now += 6 * 60_000;
  await aggregate(s.ctx);
  const log = (await s.logs.get("logs/demo1/000001.jsonl"))!.trim().split("\n").slice(1).map((l) => JSON.parse(l));
  assert.deepEqual(log.map((l) => l.type ?? "checkin"), ["checkin", "leave", "rejoin"]);
});

test("会場の外から送った位置は、ヒートマップに載せない", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  await a.request("POST", "/demos/demo1/ping", { location: a.location({ latitude: PLACE.latitude + 0.012 }) });
  assert.equal((await s.ctx.store.query("DEMO#demo1", { prefix: "PRESENCE#" })).length, 0);
});

test("メッセージの投稿、削除、通報", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const b = await member(s);
  await a.checkIn();
  await b.checkIn();

  const post = (d: Device, body: object) => d.request("POST", "/demos/demo1/messages", { location: d.location(), ...body });
  assert.equal((await post(a, {})).status, 400);
  assert.equal((await post(a, { text: "あ".repeat(101) })).status, 400);
  const mine = await post(a, { text: "カイロがあると嬉しい" });
  assert.equal(mine.status, 201);
  const at = a.location();
  assert.deepEqual(mine.body.position, { latitude: at.latitude, longitude: at.longitude }, "投稿の位置は丸めない");
  const away = { ...at, latitude: at.latitude + 0.01 };
  assert.equal((await post(b, { text: "帰り道", location: away })).body.code, "outside_area");
  // 会場にいたときの古い位置や、粗い位置では投稿できない
  const old = b.location({ capturedAt: new Date(s.clock.now - 10 * 60_000).toISOString() });
  assert.equal((await post(b, { text: "帰り道", location: old })).body.code, "stale_location");
  assert.equal((await post(b, { text: "帰り道", location: b.location({ horizontalAccuracy: 500 }) })).body.code, "low_accuracy");
  assert.equal((await post(a, { text: "連投" })).body.code, "rate_limited");

  const seen = (await b.request("GET", "/demos/demo1/messages")).body.messages;
  assert.deepEqual([seen.length, seen[0].mine], [1, false]);
  assert.deepEqual(seen[0].category, "info");
  assert.equal((await b.request("DELETE", `/demos/demo1/messages/${mine.body.id}`)).status, 404);

  const report = { demoId: "demo1", messageId: mine.body.id, reason: "spam" };
  assert.equal((await b.request("POST", "/reports", report)).status, 202);
  await b.request("POST", "/reports", report);
  assert.equal(s.notices.length, 1, "同じ人の同じ通報は 1 回だけ知らせる");

  const inTimeline = async () => (await b.request("GET", "/demos/demo1/timeline")).body.messages.map((m: any) => m.id);
  assert.deepEqual(await inTimeline(), [mine.body.id]);
  assert.equal((await a.request("DELETE", `/demos/demo1/messages/${mine.body.id}`)).status, 204);
  assert.deepEqual(await inTimeline(), [], "削除した投稿は、タイムラインにも出ない");
  assert.deepEqual((await b.request("GET", "/demos/demo1/messages")).body.messages, []);
  assert.equal((await a.request("GET", "/demos/demo1/messages")).body.messages.length, 0);
});

test("メッセージの種類は投稿者が選ぶ。改行は使えて、空行の連続はまとめる", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  const post = async (body: object) => {
    s.clock.now += 31_000;
    return (await a.request("POST", "/demos/demo1/messages", { location: a.location(), ...body })).body;
  };
  assert.equal((await post({ text: "通路があいています" })).category, "info");
  assert.equal((await post({ text: "人が倒れています", category: "urgent" })).category, "urgent");
  const lines = await post({ text: "1\n\n \n　\n\n2\n3" });
  assert.equal(lines.text, "1\n\n2\n3", "空行の連続は、空白だけの行を含めて 1 つにまとめる");
  assert.equal((await post({ text: "x", category: "other" })).code, "invalid_request");
  assert.equal((await post({ text: " \n\n " })).code, "invalid_request");
  assert.equal((await post({ text: "1行目\r\n\n\n\n2行目\n" })).text, "1行目\n\n2行目");
});

test("表示名を変えると、投稿済みのメッセージにも反映する", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const b = await member(s);
  await a.checkIn();
  await b.checkIn();
  await a.request("POST", "/demos/demo1/messages", { location: a.location(), text: "カイロがあると嬉しい" });
  await a.request("PATCH", "/me", { displayName: "はなこ" });
  assert.deepEqual((await a.request("GET", "/me")).body, { displayName: "はなこ", hasBlocks: false });
  assert.equal((await b.request("GET", "/demos/demo1/messages")).body.messages[0].displayName, "はなこ");
});

test("参加していない人は、メッセージを読むことも通報も投稿もできない。分布は開催日に見られる", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const viewer = await member(s);
  await a.checkIn();
  const posted = (await a.request("POST", "/demos/demo1/messages", { location: a.location(), text: "水があると嬉しい" })).body;
  const list = () => viewer.request("GET", "/demos/demo1/messages");
  assert.equal((await list()).body.code, "not_joined");
  const post = await viewer.request("POST", "/demos/demo1/messages", { location: viewer.location(), text: "水があると嬉しい" });
  assert.equal(post.body.code, "not_joined");
  await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  await aggregate(s.ctx);
  const heat = () => viewer.request("GET", "/demos/demo1/heatmap");
  assert.deepEqual((await heat()).body.cells, [], "1 人だけなら出さない");
  const target = { demoId: "demo1", messageId: posted.id };
  assert.equal((await viewer.request("POST", "/reports", { ...target, reason: "spam" })).body.code, "not_joined");
  s.clock.now = NOON + 86_400_000;
  await viewer.login();
  await a.login();
  assert.equal((await list()).body.code, "not_joined");
  assert.deepEqual((await heat()).body.cells, [], "開催日の後は出さない");
  assert.equal((await a.request("GET", "/demos/demo1/messages")).status, 200, "参加者は後から読める");
});

test("データを削除しても、開催中の参加人数は減らず、名前は残らない", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const b = await member(s);
  await a.request("PATCH", "/me", { displayName: "はなこ" });
  await a.checkIn();
  await b.checkIn();
  assert.equal((await a.request("DELETE", "/me")).status, 204);
  await b.request("POST", "/demos/demo1/ping", { location: b.location() });
  await aggregate(s.ctx);
  assert.equal((await b.request("POST", "/demos/demo1/ping", { location: b.location() })).body.total, 2);
  const { joins } = (await b.request("GET", "/demos/demo1/timeline")).body;
  assert.ok(joins.every((j: any) => j.displayName === null));
});

test("参加を終わると投稿と位置の送信ができなくなる。記録と人数は残り、再び参加しても増えない", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  const left = await a.request("POST", "/demos/demo1/leave");
  assert.equal(left.status, 200);
  assert.ok(left.body.leftAt);
  assert.equal((await a.request("POST", "/demos/demo1/ping", { location: a.location() })).status, 403);
  assert.equal((await a.request("POST", "/demos/demo1/messages", { location: a.location(), text: "投稿" })).status, 403);
  assert.equal((await a.request("GET", "/demos/demo1/messages")).status, 200);
  assert.equal((await a.request("GET", "/me/history")).body.items[0].leftAt, left.body.leftAt);
  const again = await a.checkIn();
  assert.equal(again.status, 200);
  assert.equal(again.body.leftAt, undefined);
  assert.equal(again.body.joinedAt, left.body.joinedAt);
  assert.equal((await a.request("POST", "/demos/demo1/ping", { location: a.location() })).status, 200);
  assert.equal((await a.request("GET", "/me/history")).body.items.length, 1);
});

test("管理者が制限した人の投稿は本人にだけ見え、参加者の一覧では匿名になる", async () => {
  const s = setup();
  await seed(s);
  const bad = await member(s);
  const other = await member(s);
  await bad.request("PATCH", "/me", { displayName: "迷惑な名前" });
  // 一覧には自分より後の参加が出るので、見る側が先に参加する
  await other.checkIn();
  s.clock.now += 1000;
  await bad.checkIn();
  const post = () => bad.request("POST", "/demos/demo1/messages", { location: bad.location(), text: "迷惑な投稿" });
  const before = (await post()).body;
  await other.request("POST", "/reports", { demoId: "demo1", messageId: before.id, reason: "other" });
  const account = await authorOf(s.ctx.store, "demo1", before.id);
  assert.equal(account, bad.accountId);
  await setRestricted(s.ctx.store, account, true);

  s.clock.now += 31_000;
  const after = await post();
  assert.equal(after.status, 201, "本人には成功したように見える");
  const texts = async (d: Device) => (await d.request("GET", "/demos/demo1/messages")).body.messages;
  assert.equal((await texts(bad)).length, 2);
  assert.equal((await texts(other)).length, 0);
  assert.ok(!("restricted" in (await texts(bad))[0]) && !("accountId" in (await texts(bad))[0]));
  const people = (await other.request("GET", "/demos/demo1/timeline")).body.joins;
  assert.equal(people.length, 2);
  assert.ok(people.every((p: any) => p.displayName === null));

  // 本人が投稿を消しても、通報の控えから調べられる
  await bad.request("DELETE", `/demos/demo1/messages/${before.id}`);
  assert.equal(await authorOf(s.ctx.store, "demo1", before.id), bad.accountId);
  await setRestricted(s.ctx.store, account, false);
  assert.equal((await texts(other)).length, 1);
});

test("表示名の変更と退会", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  await a.request("PATCH", "/me", { displayName: "たろう" });
  assert.equal((await a.request("GET", "/demos/demo1/timeline")).body.joins[0].displayName, "たろう");
  assert.equal((await a.request("DELETE", "/me")).status, 204);
  assert.equal((await a.request("GET", "/me/history")).body.items.length, 0);
  assert.equal((await a.login()).status, 401);
  assert.deepEqual((await s.ctx.store.query("DEMO#demo1", { prefix: "MEMBER#" })).map((m) => m.displayName), [null], "名前は残らない");
  assert.equal((await s.ctx.store.query("DEMO#demo1", { prefix: "CHECKIN#" })).length, 1, "参加の記録は残る");
});

test("タイムラインは、すべての投稿と自分の参加より後の参加を 50 件ずつ、欠けも重複もなく辿れる", async () => {
  const s = setup();
  await seed(s);
  const post = async (d: Device, text: string) => {
    s.clock.now += 31_000;
    await d.request("POST", "/demos/demo1/messages", { location: d.location(), text });
  };
  const early = await member(s);
  await early.checkIn();
  await post(early, "参加前の投稿");
  // 参加する前の投稿は出すが、参加のお知らせは、同じ 5 分の枠の中でも自分より前のものを出さない
  s.clock.now += 1000;
  const me = await member(s);
  await me.checkIn();
  for (let i = 0; i < 60; i++) {
    s.clock.now += 60_000;
    const other = await member(s);
    await other.checkIn();
    await post(other, `投稿${i}`);
  }
  await me.login();

  const texts: string[] = [];
  const joins: string[] = [];
  let before = "";
  let pages = 0;
  do {
    const { body, status } = await me.request("GET", `/demos/demo1/timeline${before && `?before=${before}`}`);
    assert.equal(status, 200);
    assert.ok(body.messages.length + body.joins.length <= 50);
    // 1 回目は、時刻の枠に関係なく、新しいものから 2 種類が交互に入る
    if (!before) assert.deepEqual([body.messages.length, body.joins.length], [25, 25]);
    texts.push(...body.messages.map((m: any) => m.text));
    joins.push(...body.joins.map((j: any) => j.id));
    before = body.next;
    pages++;
  } while (before && pages < 10);
  assert.deepEqual(texts, [...Array.from({ length: 60 }, (_, i) => `投稿${59 - i}`), "参加前の投稿"]);
  // 地図から消える 60 分を過ぎても、タイムラインには残る
  s.clock.now += 61 * 60_000;
  await me.login();
  assert.equal((await me.request("GET", "/demos/demo1/timeline?only=messages")).body.messages.length, 50);
  assert.equal(joins.length, 61, "自分と、後から参加した 60 人");
  assert.equal(new Set(joins).size, 61);
  const history = (await s.ctx.store.query("DEMO#demo1", { prefix: "CHECKIN#" })).map((c) => c.participantId as string);
  assert.ok(joins.every((j) => history.every((p) => !j.includes(p))), "一覧の ID に参加 ID を使わない");
  const only = async (kind: string) => (await me.request("GET", `/demos/demo1/timeline?only=${kind}`)).body;
  const messagesOnly = await only("messages");
  assert.deepEqual([messagesOnly.messages.length, messagesOnly.joins.length], [50, 0]);
  const joinsOnly = await only("joins");
  assert.deepEqual([joinsOnly.messages.length, joinsOnly.joins.length], [0, 50]);
  assert.equal((await me.request("GET", "/demos/demo1/timeline?only=x")).status, 400);
  assert.equal((await me.request("GET", "/demos/demo1/timeline?before=abc")).status, 400);
});

test("いいねは参加中の人が 1 回だけでき、件数だけが見える。制限した人の分は数えない", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  const b = await member(s);
  const viewer = await member(s);
  await a.checkIn();
  await b.checkIn();
  const posted = (await a.request("POST", "/demos/demo1/messages", { location: a.location(), text: "水があります" })).body;
  assert.deepEqual([posted.likes, posted.liked], [0, false]);
  const path = `/demos/demo1/messages/${posted.id}/like`;
  const seen = async (d: Device) => {
    const [m] = (await d.request("GET", "/demos/demo1/messages")).body.messages;
    return [m.likes, m.liked];
  };
  assert.equal((await viewer.request("PUT", path)).body.code, "not_joined");
  assert.deepEqual((await b.request("PUT", path)).body, { likes: 1, liked: true });
  assert.deepEqual((await b.request("PUT", path)).body, { likes: 1, liked: true });
  assert.deepEqual(await seen(a), [1, false]);
  assert.deepEqual((await a.request("PUT", path)).body, { likes: 2, liked: true });
  const [inTimeline] = (await b.request("GET", "/demos/demo1/timeline")).body.messages;
  assert.deepEqual([inTimeline.likes, inTimeline.liked], [2, true]);

  await setRestricted(s.ctx.store, b.accountId, true);
  assert.deepEqual(await seen(a), [1, true]);
  assert.deepEqual(await seen(b), [2, true], "本人には数えているように見える");
  assert.deepEqual((await b.request("DELETE", path)).body, { likes: 1, liked: false });
  assert.deepEqual((await b.request("PUT", path)).body, { likes: 2, liked: true });
  assert.deepEqual(await seen(a), [1, true]);
  await setRestricted(s.ctx.store, b.accountId, false);
  assert.deepEqual(await seen(a), [2, true]);

  assert.deepEqual((await a.request("DELETE", path)).body, { likes: 1, liked: false });
  assert.deepEqual((await a.request("DELETE", path)).body, { likes: 1, liked: false });
  await b.request("DELETE", "/me");
  assert.deepEqual(await seen(a), [0, false]);
});

test("Web 版は認証なしで読める。開催中は 1 人だけのマスを出さず、終われば出す", async () => {
  const s = setup();
  await seed(s);
  const heat = () => call(s, "GET", "/public/demos/demo1/heatmap");
  assert.equal((await heat()).status, 404);
  const a = await member(s);
  await a.checkIn();
  await a.request("POST", "/demos/demo1/ping", { location: a.location() });
  await aggregate(s.ctx);
  const live = (await heat()).body;
  assert.deepEqual([live.live, live.total, live.frames.length, live.frames[0].present, live.frames[0].cells], [true, 1, 1, 1, []]);
  s.clock.now = NOON + 86_400_000;
  await aggregate(s.ctx);
  const done = (await heat()).body;
  assert.equal(done.live, undefined);
  assert.deepEqual(done.frames[0].cells.map((c: any) => c.count), [1]);
});

test("開始時刻を変えて登録し直しても、一覧に同じデモが 2 件出ない", async () => {
  const s = setup();
  await seed(s);
  const listed = async () => (await call(s, "GET", "/public/demos?from=2027-03-07&to=2027-03-07")).body.demos;
  const [demo] = await listed();
  await saveDemo(s.ctx.store, { ...demo, startAt: new Date("2027-03-07T10:00:00+09:00").toISOString() });
  const after = await listed();
  assert.equal(after.length, 1);
  assert.notEqual(after[0].startAt, demo.startAt);
});

test("1 人ずつの参加者は、2 人以上になる大きさまでまとめる", () => {
  const origin = cellCenter(PLACE, 200);
  const at = (north: number, east: number) => cellCenter({ latitude: origin.latitude + north / 111_195, longitude: origin.longitude + east / 90_000 });
  // 同じマスの 2 人、近くのばらばらの 2 人、遠くの 1 人
  const groups = groupCells([at(20, 20), at(20, 20), at(-60, -60), at(60, -60), at(1500, 1500)]);
  assert.deepEqual(groups.map((g) => g.count), [2, 2]);
  assert.equal(groups[0].size, 50);
  assert.ok(groups[1].size > 50);
});

test("ブロックした投稿者のメッセージと名前は、自分にだけ出ない。解除すれば戻る", async () => {
  const s = setup();
  await seed(s);
  const me = await member(s);
  await me.checkIn();
  s.clock.now += 1000;
  const other = await member(s);
  await other.request("PATCH", "/me", { displayName: "はなこ" });
  await other.checkIn();
  await other.request("POST", "/demos/demo1/messages", { location: other.location(), text: "こんにちは" });
  const read = async (d: Device) => (await d.request("GET", "/demos/demo1/timeline")).body;
  const [message] = (await read(me)).messages;
  const hasBlocks = async () => (await me.request("GET", "/me")).body.hasBlocks;
  assert.equal(await hasBlocks(), false);
  assert.equal((await me.request("POST", "/blocks", { demoId: "demo1", messageId: message.id })).status, 204);
  assert.equal(await hasBlocks(), true);
  assert.deepEqual((await read(me)).messages, []);
  assert.equal((await me.request("GET", "/demos/demo1/messages")).body.messages.length, 0);
  assert.ok((await read(me)).joins.every((j: any) => j.displayName === null));
  assert.equal((await read(other)).messages.length, 1, "相手には分からない");
  assert.equal((await me.request("DELETE", "/blocks")).status, 204);
  assert.equal((await read(me)).messages.length, 1);
  assert.equal(await hasBlocks(), false);
});

test("禁止語（ng-words.json）と連絡先は、投稿にも表示名にも使えない", async () => {
  const s = setup();
  await seed(s);
  const a = await member(s);
  await a.checkIn();
  const post = async (text: string) => {
    s.clock.now += 31_000;
    return (await a.request("POST", "/demos/demo1/messages", { location: a.location(), text })).status;
  };
  for (const text of [`これは${[...NG_WORDS[0]].join(" ")}です`, "090-1234-5678 に電話して", "０３（１２３４）５６７８", "a@example.com", "https://example.com"]) {
    assert.equal(await post(text), 422, text);
  }
  assert.equal(await post("2027-03-07 14:00 に集合、参加は 1000 人"), 201);
  assert.equal((await a.request("PATCH", "/me", { displayName: NG_WORDS[0] })).body.code, "rejected_text");
});

test("審査用のデモは指定した版にだけ出し、見本を入れて、公開のファイルとログは残さない", async () => {
  const s = setup();
  await seed(s);
  await saveDemo(s.ctx.store, {
    id: "review", title: "審査用", startAt: "2027-03-07T00:00:00+09:00", endAt: "2027-03-08T00:00:00+09:00",
    startPoint: PLACE, radiusMeters: 500, reviewVersion: "1.0",
  });
  const me = await member(s);
  const path = "/demos?from=2027-03-01&to=2027-03-31";
  const ids = (body: any) => body.demos.map((d: any) => d.id).includes("review");
  assert.ok(ids((await me.request("GET", path)).body));
  assert.ok(!ids((await me.request("GET", path, undefined, { "x-app-version": "1.1" })).body));
  assert.ok(!ids((await me.request("GET", "/public/demos?from=2027-03-01&to=2027-03-31")).body));
  await aggregate(s.ctx);
  const heatmap = (await me.request("GET", "/demos/review/heatmap")).body;
  assert.ok(heatmap.cells.some((c: any) => c.count >= 2));
  assert.equal(heatmap.total, 24);
  assert.equal((await me.request("GET", "/public/demos/review/heatmap")).status, 404);
  assert.deepEqual(await s.ctx.logs.list("logs/review/"), []);
  // 見本の投稿は、集計を重ねても増えない。重なるのは 1 か所の 2 件だけ
  s.clock.now += 5 * 60_000;
  await aggregate(s.ctx);
  const posts = await s.ctx.store.query("DEMO#review", { prefix: "MSG#" });
  // それまでは、定期処理のたびに見本を書き直さない
  const written: string[] = [];
  const put = s.ctx.store.put.bind(s.ctx.store);
  s.ctx.store.put = (item, condition) => (written.push(item.sk), put(item, condition));
  s.clock.now += 11 * 60_000;
  await aggregate(s.ctx);
  assert.deepEqual(written, []);
  assert.equal((await s.ctx.store.query("DEMO#review", { prefix: "PRESENCE#" })).length, 24, "見本の位置は残る");
  s.ctx.store.put = put;
  // 45 分を過ぎたら作り直し、件数は増えない
  s.clock.now += 50 * 60_000;
  await aggregate(s.ctx);
  const renewed = await s.ctx.store.query("DEMO#review", { prefix: "MSG#" });
  assert.equal(renewed.length, 5);
  assert.ok(renewed.every((m) => posts.every((p) => p.sk !== m.sk)));
  assert.equal(posts.length, 5);
  // 参加の見本も増えず、後から参加した担当者のタイムラインにも出る
  assert.equal((await s.ctx.store.query("DEMO#review", { prefix: "MEMBER#" })).length, 24);
  s.clock.now = Date.parse("2027-03-07T12:00:00+09:00");
  await aggregate(s.ctx);
  assert.ok((await me.checkIn({}, "review")).status < 300);
  assert.equal((await me.request("GET", "/demos/review/timeline")).body.joins.length, 25);
  assert.equal(new Set(posts.map((m) => JSON.stringify(m.position))).size, 4);
});

test("別のデモに参加すると、前のデモの参加は終わり、人数は変わらない", async () => {
  const s = setup();
  await seed(s);
  const first = (await s.ctx.store.get("DEMO#demo1", "META"))!.demo as Demo;
  await saveDemo(s.ctx.store, { ...first, id: "demo-next" });
  const me = await member(s);
  await me.checkIn();
  assert.equal((await me.checkIn({}, "demo-next")).status, 200);
  const items = (await me.request("GET", "/me/history")).body.items;
  assert.deepEqual(items.map((i: any) => [i.demoId, Boolean(i.leftAt)]).sort(), [["demo-next", false], ["demo1", true]]);
  assert.equal((await me.request("GET", "/demos/demo1/timeline")).body.code, "not_joined");
  assert.equal((await me.request("GET", "/demos/demo-next/timeline")).status, 200);
  assert.equal((await s.ctx.store.query("DEMO#demo1", { prefix: "MEMBER#" })).length, 1);
});

test("参加人数と認証ログは、前回より後の分だけを読んで足していく", async () => {
  const s = setup();
  await seed(s);
  const join = async () => {
    const m = await member(s);
    await m.checkIn();
    return m;
  };
  const total = async () => (await s.ctx.store.get("DEMO#demo1", "SNAPSHOT"))?.total;

  const written: string[] = [];
  const put = s.ctx.store.put.bind(s.ctx.store);
  s.ctx.store.put = (item, condition) => (written.push(item.sk), put(item, condition));
  const writes = () => written.splice(0).filter((sk) => sk === "COUNT" || sk === "SNAPSHOT").sort();

  await join();
  await join();
  writes();
  await aggregate(s.ctx);
  assert.equal(await total(), 2, "締まる前の枠も数える");
  assert.deepEqual(writes(), ["SNAPSHOT"]);
  await aggregate(s.ctx);
  assert.deepEqual(writes(), [], "何も変わらなければ書かない");
  s.clock.now += 11 * 60_000;
  await aggregate(s.ctx);
  assert.equal(await total(), 2, "締まった枠を覚えても、二重に数えない");

  // 数え終えた分は読み直さないことを、元の項目を消して確かめる
  for (const prefix of ["MEMBER#", "CHECKIN#"]) {
    for (const item of await s.ctx.store.query("DEMO#demo1", { prefix })) await s.ctx.store.delete(item.pk, item.sk);
  }
  await join();
  await aggregate(s.ctx);
  assert.equal(await total(), 3);
  s.clock.now += 11 * 60_000;
  await aggregate(s.ctx);
  await aggregate(s.ctx);
  assert.equal(await total(), 3);

  const logs = await Promise.all(["000001", "000002"].map((n) => s.logs.get(`logs/demo1/${n}.jsonl`)));
  assert.deepEqual(logs.map((log) => log!.trim().split("\n").length - 1), [2, 1], "各回の新しい分だけを書き出す");
  assert.equal(await s.logs.get("logs/demo1/000003.jsonl"), undefined);
});
