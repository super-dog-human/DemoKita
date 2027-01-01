// 5 分ごとに実行する。開催中のデモの集計と認証ログの書き出し、終了後の確定を行う
import { isDeepStrictEqual } from "node:util";
import { createHash } from "node:crypto";
import type { Context } from "./context.ts";
import { countCells, distanceMeters, groupCells, type Point } from "./geo.ts";
import { seedReview } from "./review.ts";
import { type Demo, demosBetween, keys, MAX_DEMO_DAYS, saveDemo } from "./model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, SLOT_MS, slotOf } from "./time.ts";

/** 処理中の参加認証が書き終わるまで待つ時間 */
const GRACE_MS = 30_000;
const FINALIZE_DAYS = 3;

const sha256 = (value: string) => createHash("sha256").update(value).digest("hex");

interface ExportCursor {
  seq: number;
  lastSlot: string;
  lastHash: string;
}

const LOG_FIELDS = [
  "participantId", "joinedAt", "cell", "distanceBand", "accuracyBand",
  "platform", "provider", "reRegistered", "appVersion", "duringEvent",
] as const;

async function cursorOf(ctx: Context, demoId: string): Promise<ExportCursor> {
  const item = await ctx.store.get(keys.demo(demoId), "EXPORT");
  return item ? (item.cursor as ExportCursor) : { seq: 0, lastSlot: "", lastHash: "" };
}

/**
 * 締まった 5 分枠の認証を、ハッシュでつないだファイルとして追記する。
 * 1 行目は見出し（直前のファイルのハッシュ）、2 行目以降が 1 件ずつ。
 */
export async function exportLog(ctx: Context, demo: Demo): Promise<ExportCursor> {
  const cursor = await cursorOf(ctx, demo.id);
  // 書き出し済みの枠は読み直さない（"$" は "#" の次の文字なので、その枠の項目をすべて飛ばす）
  const found = await Promise.all(["CHECKIN#", "STATUS#"].map((prefix) =>
    ctx.store.query(keys.demo(demo.id), { between: [`${prefix}${cursor.lastSlot}$`, `${prefix}~`] })));
  const fresh = found.flat()
    .map((item) => ({ item, slot: (item.joinedAt ?? item.at) as string }))
    .filter(({ slot }) => Date.parse(slot) + SLOT_MS + GRACE_MS <= ctx.now())
    .sort((a, b) => a.slot.localeCompare(b.slot));
  if (fresh.length === 0) return cursor;

  const seq = cursor.seq + 1;
  const lastSlot = fresh.at(-1)!.slot;
  const lines = [
    { type: "header", demoId: demo.id, seq, previousHash: cursor.lastHash, lastSlot },
    ...fresh.map(({ item }) =>
      item.type
        ? { type: item.type, participantId: item.participantId, at: item.at }
        : Object.fromEntries(LOG_FIELDS.map((f) => [f, item[f]])),
    ),
  ];
  let body = lines.map((l) => JSON.stringify(l)).join("\n") + "\n";
  const key = `logs/${demo.id}/${String(seq).padStart(6, "0")}.jsonl`;
  let next = { seq, lastSlot, lastHash: sha256(body) };
  if (!(await ctx.logs.create(key, body))) {
    // 前回、書き出し後に位置の記録に失敗した。書けているファイルに合わせる
    body = (await ctx.logs.get(key))!;
    next = { seq, lastSlot: JSON.parse(body.split("\n", 1)[0]).lastSlot, lastHash: sha256(body) };
  }
  await ctx.store.put({ pk: keys.demo(demo.id), sk: "EXPORT", cursor: next });
  return next;
}

// 会場を離れた人の移動が追えないように、公開するのは範囲内だけ
// まとめたマスは中心がずれるので、その大きさの分は外側まで認める
const withinRadius = <T extends { center: Point; size?: number }>(demo: Demo, cells: T[]) =>
  cells.filter((c) => distanceMeters(c.center, demo.startPoint) <= demo.radiusMeters + ((c.size ?? 50) > 50 ? c.size! / 2 : 0));

/**
 * 参加人数。確定して公開する人数と同じく、再登録の端末は除く。
 * 毎回全員を読まないように、締まった 5 分枠までの人数を覚えておき、その後の分だけを読んで足す
 */
async function headcount(ctx: Context, demo: Demo): Promise<number> {
  const pk = keys.demo(demo.id);
  // 審査用のデモは見本を作り直すので、毎回数え直す
  const saved = demo.reviewVersion ? undefined : await ctx.store.get(pk, "COUNT");
  const upto = (saved?.upto as string) ?? "";
  const before = (saved?.total as number) ?? 0;
  const members = await ctx.store.query(pk, { between: [`MEMBER#${upto}$`, "MEMBER#~"] });
  const fresh = members.filter((m) => !m.reRegistered);
  const closed = slotOf(ctx.now() - SLOT_MS - GRACE_MS);
  const counted = fresh.filter((m) => (m.joinedAt as string) <= closed).length;
  // 書き込みは読み取りより高いので、人数が増えたときだけ覚え直す
  if (!demo.reviewVersion && counted > 0) {
    await ctx.store.put({
      pk,
      sk: "COUNT",
      upto: closed,
      total: before + counted,
      expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS),
    });
  }
  return before + fresh.length;
}

export async function snapshot(ctx: Context, demo: Demo): Promise<void> {
  const pk = keys.demo(demo.id);
  const [presence, total] = await Promise.all([
    ctx.store.query(pk, { prefix: "PRESENCE#" }),
    headcount(ctx, demo),
  ]);
  const points = presence.map((p) => p.cell as Point);
  const cells = groupCells(points);
  const generatedAt = slotOf(ctx.now());
  // 内容が変わらない回は書かない
  const previous = await ctx.store.get(pk, "SNAPSHOT");
  if (!previous || !isDeepStrictEqual([previous.total, previous.cells], JSON.parse(JSON.stringify([total, cells])))) {
    await ctx.store.put({
      pk,
      sk: "SNAPSHOT",
      generatedAt,
      total,
      cells,
      expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS),
    });
  }
  // 審査用のデモは、Web に出すファイルを作らない
  if (points.length > 0 && !demo.reviewVersion) {
    // 翌日以降に公開する分は、1 人のマスも含めた 50m のまま残す
    const all = countCells(points);
    await ctx.heatmap.put(`snapshots/${demo.id}/${generatedAt}.json`, JSON.stringify({ time: generatedAt, cells: all }));
    // Web 版が開催中の移り変わりを 1 回で読めるように、書き足していく。こちらは 1 人だけのマスを出さない。
    // 滞在の人数は、出さない 1 人の分も含めて数える
    const saved = await ctx.heatmap.get(`live/${demo.id}.json`);
    const frames: { time: string }[] = saved ? JSON.parse(saved).frames : [];
    const present = withinRadius(demo, all).reduce((sum, c) => sum + c.count, 0);
    const frame = { time: generatedAt, present, cells: withinRadius(demo, cells) };
    await ctx.heatmap.put(`live/${demo.id}.json`, JSON.stringify({ total, frames: [...frames.filter((f) => f.time !== generatedAt), frame] }));
  }
}

/** 開催日が終わったデモの人数とヒートマップの時系列を確定する */
export async function finalize(ctx: Context, demo: Demo): Promise<void> {
  const pk = keys.demo(demo.id);
  // 人数がデモに入っていれば確定済みなので、何も読まない
  if (demo.total !== undefined) return;
  const done = await ctx.store.get(pk, "SUMMARY");
  if (done) {
    // 確定した後、デモに人数を入れられなかった分
    await saveDemo(ctx.store, { ...demo, total: done.total as number });
    return;
  }
  const cursor = await exportLog(ctx, demo);
  const checkins = await ctx.store.query(pk, { prefix: "CHECKIN#" });
  const first = checkins.filter((c) => !c.reRegistered);
  const rejected = await ctx.store.get(pk, "REJECTED");
  const summary = {
    demoId: demo.id,
    // 人数を検証するときに、どの範囲で数えたかが分かるように残す
    radiusMeters: demo.radiusMeters,
    total: first.length,
    duringEventHours: first.filter((c) => c.duringEvent).length,
    reRegistered: checkins.length - first.length,
    rejected: Object.fromEntries(Object.entries(rejected ?? {}).filter(([k]) => k !== "pk" && k !== "sk")),
    lastLogHash: cursor.lastHash,
  };
  const body = JSON.stringify(summary) + "\n";
  await ctx.logs.create(`logs/${demo.id}/summary.json`, body);
  const stored = (await ctx.logs.get(`logs/${demo.id}/summary.json`))!;

  const frames = [];
  for (const key of await ctx.heatmap.list(`snapshots/${demo.id}/`)) {
    const frame = JSON.parse((await ctx.heatmap.get(key))!);
    frame.cells = withinRadius(demo, frame.cells);
    frames.push(frame);
  }
  await ctx.heatmap.put(`timelines/${demo.id}.json`, JSON.stringify({ total: JSON.parse(stored).total, frames }));

  const { total, duringEventHours, reRegistered } = JSON.parse(stored);
  // これがあれば確定済み
  await ctx.store.put({ pk, sk: "SUMMARY", total, duringEventHours, reRegistered, logHash: sha256(stored) });
  await saveDemo(ctx.store, { ...demo, total });
}

export async function aggregate(ctx: Context): Promise<void> {
  const now = ctx.now();
  const today = jstDate(now);
  const from = jstDate(now - (MAX_DEMO_DAYS + FINALIZE_DAYS) * DAY_MS);
  for (const demo of await demosBetween(ctx.store, from, today)) {
    const endDate = jstDate(Date.parse(demo.endAt));
    try {
      if (demo.reviewVersion) {
        // 審査用のデモは、見本を入れて集計するだけ。消せない認証ログには残さない
        if (endDate >= today) {
          await seedReview(ctx, demo);
          await snapshot(ctx, demo);
        }
      } else if (endDate >= today) {
        await snapshot(ctx, demo);
        await exportLog(ctx, demo);
      } else if (now >= jstDayEnd(endDate) + SLOT_MS && endDate >= jstDate(now - FINALIZE_DAYS * DAY_MS)) {
        await finalize(ctx, demo);
      }
    } catch (e) {
      // 1 件の失敗で他のデモを止めない
      console.error("aggregate failed", demo.id, e);
    }
  }
}
