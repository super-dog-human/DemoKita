import assert from "node:assert/strict";
import { test } from "node:test";
import type { Context } from "../src/context.ts";
import { geminiJudge, type Judgement } from "../src/gemini.ts";
import { gsiGeocode } from "../src/geocode.ts";
import { ApiError } from "../src/errors.ts";
import { announcementUrl } from "../src/handlers/submissions.ts";
import { setRestricted } from "../src/moderation.ts";
import { findDemo, saveDemo } from "../src/model.ts";
import { MemoryObjects } from "../src/objects.ts";
import { handle } from "../src/router.ts";
import { MemoryStore } from "../src/store.ts";
import { signToken } from "../src/token.ts";

const NOW = Date.parse("2027-03-01T12:00:00+09:00");
const PLACE = { latitude: 35.6759, longitude: 139.7448 };
const GOOD: Judgement = {
  verdict: "publish", reason: "主催者の告知", title: "テストの行動", organizer: "テストの会", venue: "テスト公園",
  address: "東京都千代田区永田町1丁目7", date: "2027-03-07", sessions: [], continuous: false, startTime: "14:00", endTime: "", fetched: true,
};

const shareId = (n: number) => `0f8fad5b-d9cb-469f-a165-7086772895${String(n).padStart(2, "0")}`;

async function setup(judgement: Partial<Judgement> | Error = {}, overrides: Partial<Context> = {}) {
  const mails: string[] = [];
  let judged = 0;
  const ctx: Context = {
    store: new MemoryStore(() => NOW), logs: new MemoryObjects(), heatmap: new MemoryObjects(), verifiers: [],
    tokenSecret: "test", now: () => NOW,
    notify: async (subject, message) => void mails.push(`${subject}\n${message}`),
    judge: async () => {
      judged++;
      if (judgement instanceof Error) throw judgement;
      return { ...GOOD, ...judgement };
    },
    geocode: async () => PLACE,
    devices: {
      validate: async (token: string) => { if (token !== "real") throw new ApiError("invalid_proof"); },
      markRegistered: async () => ({ wasRegistered: false }),
    },
    ...overrides,
  };
  await ctx.store.put({ pk: "DEVICE#a1", sk: "PROFILE", restricted: false });
  const submit = async (url: string, id = shareId(1), token = "real") => {
    const response = await handle(ctx, {
      method: "POST", path: "/v1/submissions", query: {},
      headers: { "x-device-token": token, "x-share-id": id },
      body: Buffer.from(JSON.stringify({ url })),
    });
    return { status: response.status, ...(response.body as { result?: string; code?: string }) };
  };
  return { ctx, submit, mails, judged: () => judged };
}

const demos = async (ctx: Context) => (await ctx.store.query("DEMOS")).length;

test("条件がそろえば掲載し、同じ URL はもう一度判定しない", async () => {
  const s = await setup();
  assert.equal((await s.submit("https://example.org/a?utm_source=x")).result, "published");
  assert.equal((await s.submit("https://example.org/a")).result, "published");
  assert.equal(s.judged(), 1);
  assert.equal(s.mails.length, 1);
  assert.match(s.mails[0]!, /自動で掲載しました/);
  assert.match(s.mails[0]!, /アカウントID: share-0f8fad5b/);
  const item = (await s.ctx.store.query("DEMOS"))[0]!;
  const demo = await findDemo(s.ctx.store, (item.demo as { id: string }).id);
  assert.equal(demo.endAt, new Date("2027-03-07T16:00:00+09:00").toISOString());
});

test("確かめられないものは掲載せず、人に知らせる", async () => {
  const cases: [Partial<Judgement> | Error, Partial<Context>?][] = [
    [{ verdict: "review" }],
    [{ fetched: false }],
    [{ fetched: false, verdict: "reject" }],
    [{ date: "2027-02-01" }],
    [{ date: "2028-12-01" }],
    [{ startTime: "" }],
    [{ organizer: "" }],
    [{ title: "連絡は 090-1234-5678" }],
    [new Error("Gemini 500")],
    [{}, { geocode: async () => undefined }],
    [{}, { judge: undefined }],
    [{}, { autoPublish: false }],
  ];
  for (const [judgement, overrides] of cases) {
    const s = await setup(judgement, overrides);
    assert.equal((await s.submit("https://example.org/a")).result, "review", JSON.stringify([judgement, overrides]));
    assert.equal(await demos(s.ctx), 0);
    assert.equal(s.mails.length, 1);
  }
});

test("断る場合もメールで知らせる。断ったサイトは AI に送らない", async () => {
  const s = await setup({ verdict: "reject" });
  assert.equal((await s.submit("https://example.org/a")).result, "rejected");
  assert.equal((await s.submit("https://democalendar.jp/demo-1")).result, "rejected");
  assert.equal(s.judged(), 1);
  assert.equal(s.mails.length, 2);
  assert.equal(await demos(s.ctx), 0);
});

test("掲載済みの会場は位置を使い回し、同じ開始時刻は人が確認する", async () => {
  let geocoded = 0;
  const s = await setup({}, { geocode: async () => (geocoded++ === 0 ? PLACE : undefined) });
  assert.equal((await s.submit("https://example.org/a")).result, "published");
  assert.equal((await s.submit("https://example.org/b")).result, "review");
  assert.match(s.mails[1]!, /同じ会場と開始時刻/);
  assert.equal(geocoded, 1);
});

test("1 日の件数を超えると断る。制限した端末の依頼は処理しない", async () => {
  const s = await setup({ verdict: "reject" });
  for (let i = 0; i < 5; i++) assert.equal((await s.submit(`https://example.org/${i}`)).status, 200);
  assert.equal((await s.submit("https://example.org/6")).status, 429);
  await setRestricted(s.ctx.store, `share-${shareId(2)}`, true);
  assert.equal((await s.submit("https://example.org/7", shareId(2))).result, "review");
  assert.equal(s.judged(), 5);
  // 識別子を変えても、全体の上限は超えられない
  const statuses = [];
  for (let i = 10; i < 30; i++) {
    for (let j = 0; j < 5; j++) statuses.push((await s.submit(`https://example.org/${i}-${j}`, shareId(i))).status);
  }
  assert.equal(statuses.filter((v) => v === 200).length, 95);
});

test("住所で引けなければ AI の推定した位置を使い、住所と離れていれば人が確認する", async () => {
  const noExact = (near?: typeof PLACE) => ({ geocode: async (_: string, rough?: boolean) => (rough ? near : undefined) });
  const ok = await setup({ point: PLACE }, noExact(PLACE));
  assert.equal((await ok.submit("https://example.org/a")).result, "published");
  assert.match(ok.mails[0]!, /AI の推定（住所の周辺であることは確認）/);

  const unchecked = await setup({ point: PLACE, address: "" }, noExact());
  assert.equal((await unchecked.submit("https://example.org/a")).result, "published");
  assert.match(unchecked.mails[0]!, /未確認/);

  const far = await setup({ point: { latitude: 34.7, longitude: 135.5 } }, noExact(PLACE));
  assert.equal((await far.submit("https://example.org/a")).result, "review");
  assert.match(far.mails[0]!, /住所と離れている/);
});

const session = (date: string, extra = {}) => ({ date, startTime: "14:00", endTime: "17:00", venue: "テスト公園", address: GOOD.address, ...extra });

test("複数の日に開くデモは、日ごとの時刻と会場で掲載し、過ぎた日は除く", async () => {
  const s = await setup({
    sessions: [session("2027-02-28"), session("2027-03-07"), session("2027-03-08", { startTime: "10:00", endTime: "", venue: "駅前広場" })],
  });
  assert.equal((await s.submit("https://example.org/a")).result, "published");
  const saved = (await s.ctx.store.query("DEMOS")).map((i) => i.demo as { id: string; venue: string; startAt: string; endAt: string });
  assert.deepEqual(saved.map((d) => [d.id.slice(-9), d.venue, d.startAt, d.endAt]), [
    ["-20270307", "テスト公園", new Date("2027-03-07T14:00:00+09:00").toISOString(), new Date("2027-03-07T17:00:00+09:00").toISOString()],
    ["-20270308", "駅前広場", new Date("2027-03-08T10:00:00+09:00").toISOString(), new Date("2027-03-08T12:00:00+09:00").toISOString()],
  ]);
  assert.equal(s.mails.length, 1);

  const many = await setup({ sessions: Array.from({ length: 8 }, (_, i) => session(`2027-03-${10 + i}`)) });
  assert.equal((await many.submit("https://example.org/a")).result, "review");
  assert.match(many.mails[0]!, /7 回を超える/);

  const vague = await setup({ sessions: [session("2027-03-07"), session("2027-03-08", { startTime: "" })] });
  assert.equal((await vague.submit("https://example.org/a")).result, "review");
  assert.match(vague.mails[0]!, /開始時刻がわからない/);
  assert.equal(await demos(vague.ctx), 0);
});

test("夜通し続くデモは 1 件にまとめる", async () => {
  const s = await setup({ sessions: [session("2027-03-07"), session("2027-03-08")], continuous: true, endTime: "09:00" });
  assert.equal((await s.submit("https://example.org/a")).result, "published");
  const saved = (await s.ctx.store.query("DEMOS")).map((i) => i.demo as { endAt: string });
  assert.deepEqual(saved.map((d) => d.endAt), [new Date("2027-03-08T09:00:00+09:00").toISOString()]);
});

test("共有の依頼で掲載しなかったものは、依頼した人の情報なしで一覧に残る", async () => {
  const s = await setup({ verdict: "review" });
  await s.submit("https://example.org/a");
  const items = await s.ctx.store.query("PENDING");
  const pending = items[0]!.pending as { source: string; drafts: unknown[] };
  assert.deepEqual([items.length, pending.source, pending.drafts.length], [1, "share", 1]);
  assert.doesNotMatch(JSON.stringify(items), /share-0f8fad5b/);
});

test("端末の確認ができない依頼は受け付けない", async () => {
  const s = await setup();
  assert.equal((await s.submit("https://example.org/a", shareId(1), "fake")).status, 401);
  assert.equal((await s.submit("https://example.org/a", "a1")).status, 401);
  const bearer = await handle(s.ctx, {
    method: "POST", path: "/v1/submissions", query: {}, headers: { authorization: `Bearer ${signToken("a1", NOW + 60_000, "test")}` },
    body: Buffer.from(JSON.stringify({ url: "https://example.org/a" })),
  });
  assert.equal(bearer.status, 401);
  assert.equal(s.judged(), 0);
});

test("当日に登録し直した端末の修正依頼は受け付けない", async () => {
  const s = await correction({}, { startTime: "15:00" }, undefined, {}, { reRegisteredOn: "2027-03-01" });
  assert.equal(s.status, 429);
  assert.equal(s.judged(), 0);
});

test("メールを送れなければ失敗にして、出し直せる", async () => {
  let fail = true;
  const s = await setup({ verdict: "review" }, { notify: async () => { if (fail) throw new Error("mail"); } });
  assert.equal((await s.submit("https://example.org/a")).status, 500);
  fail = false;
  assert.equal((await s.submit("https://example.org/a")).result, "review");
});

test("AI が判定できなかった URL は、出し直すと判定し直す", async () => {
  const s = await setup(new Error("Gemini 500"));
  await s.submit("https://example.org/a");
  await s.submit("https://example.org/a");
  assert.equal(s.judged(), 2);
});

const listed = {
  id: "d1", title: "テストの行動", venue: "テスト公園", organizer: "テストの会", startPoint: PLACE, radiusMeters: 500,
  startAt: new Date("2027-03-07T14:00:00+09:00").toISOString(), endAt: new Date("2027-03-07T16:00:00+09:00").toISOString(),
};

async function correction(judgement: Partial<Judgement> | Error, changes: unknown, url = "https://example.org/change", overrides: Partial<Context> = {}, profile = {}) {
  const s = await setup(judgement, overrides);
  await s.ctx.store.put({ pk: "DEVICE#a1", sk: "PROFILE", restricted: false, ...profile });
  await saveDemo(s.ctx.store, listed);
  const response = await handle(s.ctx, {
    method: "POST", path: "/v1/demos/d1/corrections", query: {},
    headers: { authorization: `Bearer ${signToken("a1", NOW + 60_000, "test")}` },
    body: Buffer.from(JSON.stringify({ url, changes })),
  });
  return { ...s, status: response.status, result: (response.body as { result?: string }).result, demo: await findDemo(s.ctx.store, "d1") };
}

test("修正は、依頼の値がページと一致すれば反映し、直す前の内容を知らせる", async () => {
  const s = await correction({ startTime: "15:00" }, { startTime: "15:00" });
  assert.equal(s.result, "published");
  assert.equal(s.demo.startAt, new Date("2027-03-07T15:00:00+09:00").toISOString());
  assert.equal(s.demo.endAt, new Date("2027-03-07T17:00:00+09:00").toISOString());
  assert.equal((await s.ctx.store.query("DEMOS")).length, 1);
  assert.match(s.mails[0]!, /直す前の内容/);
  assert.match(s.mails[0]!, /アカウントID: a1/);
});

test("修正がページと違う、会場の位置がわからない、読ませないサイトは、人が確認する", async () => {
  const cases = [
    await correction({}, { startTime: "15:00" }),
    await correction({ venue: "別の広場" }, { venue: "別の広場" }, undefined, { geocode: async () => undefined }),
    await correction({}, { title: "テストの行動" }, "https://democalendar.jp/demo-1"),
    await correction({ verdict: "review" }, { title: "テストの行動" }),
  ];
  for (const s of cases) {
    assert.equal(s.result, "review");
    assert.deepEqual(s.demo.startAt, listed.startAt);
    assert.equal(s.demo.venue, "テスト公園");
    assert.equal(s.mails.length, 1);
  }
  assert.equal(cases[2]!.judged(), 0);
});

test("修正は、決まった項目と形だけを受け付ける", async () => {
  for (const changes of [{}, { radiusMeters: "900" }, { date: "3月7日" }, { startTime: "25:00" }, { endTime: "13:00" }, { title: 1 }, "x"]) {
    assert.equal((await correction({}, changes)).status, 400, JSON.stringify(changes));
  }
});

test("デモの報告はメールで知らせ、同じ報告は繰り返さない", async () => {
  const s = await setup();
  await saveDemo(s.ctx.store, listed);
  await s.ctx.store.put({ pk: "DEVICE#a1", sk: "PROFILE", restricted: false });
  const report = async (body: unknown) => (await handle(s.ctx, {
    method: "POST", path: "/v1/demos/d1/reports", query: {},
    headers: { authorization: `Bearer ${signToken("a1", NOW + 60_000, "test")}` },
    body: Buffer.from(JSON.stringify(body)),
  })).status;
  assert.equal(await report({ reason: "ended" }), 202);
  assert.equal(await report({ reason: "ended" }), 202);
  assert.equal(await report({ reason: "other" }), 400);
  assert.equal(await report({ reason: "toString" }), 400);
  assert.equal(await report({ reason: "other", detail: "場所が違う" }), 202);
  assert.equal(s.mails.length, 2);
  assert.match(s.mails[1]!, /理由: その他\n詳細: 場所が違う/);
  assert.equal((await s.ctx.store.query("DEMOS")).length, 1);
});

test("公開されたページの https の URL だけを受け付ける", () => {
  for (const url of ["http://example.org/", "https://localhost/", "https://127.0.0.1/", "https://[::1]/", "https://a.internal/", "https://u:p@example.org/", "https://example.org:8443/", "text"]) {
    assert.throws(() => announcementUrl(url), url);
  }
  assert.equal(announcementUrl("https://example.org/p?id=1&fbclid=x#top").href, "https://example.org/p?id=1");
});

test("Gemini の応答は、ページの取得が成功したときだけ読めたとみなす", async () => {
  const answer = (status: string[]) => (async () => new Response(JSON.stringify({
    steps: [
      ...status.map((s) => ({ type: "url_context_result", result: [{ url: "x", status: s }] })),
      { type: "model_output", content: [{ type: "text", text: JSON.stringify({ ...GOOD, verdict: "publish" }) }] },
    ],
  }))) as typeof fetch;
  assert.equal((await geminiJudge("k", "m", answer(["success"]))("u", "d")).fetched, true);
  assert.equal((await geminiJudge("k", "m", answer([]))("u", "d")).fetched, false);
  assert.equal((await geminiJudge("k", "m", answer(["success", "unsafe"]))("u", "d")).fetched, false);
});

test("X の投稿は、公開 API で取った本文を Gemini に渡す", async () => {
  const sent: string[] = [];
  const send = (async (input: string | URL | Request, init?: RequestInit) => {
    if (String(input).startsWith("https://publish.x.com/oembed")) {
      return Response.json({ html: '<blockquote><p>3月7日 14時<br>テスト公園 &amp; 周辺</p>&mdash; テストの会 (@test) <a href="x">2027年3月1日</a></blockquote>' });
    }
    sent.push(String(init?.body));
    return Response.json({ steps: [{ type: "model_output", content: [{ type: "text", text: JSON.stringify(GOOD) }] }] });
  }) as typeof fetch;
  assert.equal((await geminiJudge("k", "m", send)("https://x.com/test/status/1", "d")).fetched, true);
  const body = JSON.parse(sent[0]!) as { input: string; tools?: unknown };
  assert.match(body.input, /3月7日 14時\nテスト公園 & 周辺— テストの会 \(@test\) 2027年3月1日/);
  assert.equal(body.tools, undefined);
  assert.equal(announcementUrl("https://x.com/test/status/1?s=46&t=abc").href, "https://x.com/test/status/1");
  const missing = (async () => new Response("", { status: 404 })) as typeof fetch;
  await assert.rejects(geminiJudge("k", "m", missing)("https://x.com/test/status/2", "d"), /oEmbed 404/);
});

test("番地まで一致した住所だけを位置にする", async () => {
  const found = (title: string) => (async () => new Response(JSON.stringify([{ geometry: { coordinates: [139.7, 35.6] }, properties: { title } }]))) as typeof fetch;
  assert.deepEqual(await gsiGeocode(found("東京都千代田区永田町一丁目7番"))("永田町1丁目7"), { latitude: 35.6, longitude: 139.7 });
  assert.equal(await gsiGeocode(found("東京都千代田区永田町"))("永田町1丁目7"), undefined);
  assert.equal(await gsiGeocode(found("東京都千代田区永田町一丁目"))("国会正門前"), undefined);
});
