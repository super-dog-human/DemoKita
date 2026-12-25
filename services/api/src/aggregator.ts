// 5 分ごとに実行する。開催中のデモの集計と認証ログの書き出し、終了後の確定を行う
import { createHash } from "node:crypto";
import type { Context } from "./context.ts";
import { countCells, distanceMeters, type Point } from "./geo.ts";
import { type Demo, demosBetween, keys, MAX_DEMO_DAYS } from "./model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, SLOT_MS, slotOf } from "./time.ts";

/** 処理中の参加認証が書き終わるまで待つ時間 */
const GRACE_MS = 30_000;
const FINALIZE_DAYS = 3;
const PARTICIPANT_LIMIT = 100;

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
  const [checkins, cancels] = await Promise.all(
    ["CHECKIN#", "CANCEL#"].map((prefix) => ctx.store.query(keys.demo(demo.id), { prefix })),
  );
  const fresh = [...checkins, ...cancels]
    .map((item) => ({ item, slot: (item.joinedAt ?? item.cancelledAt) as string }))
    .filter(({ slot }) => slot > cursor.lastSlot && Date.parse(slot) + SLOT_MS + GRACE_MS <= ctx.now())
    .sort((a, b) => a.slot.localeCompare(b.slot));
  if (fresh.length === 0) return cursor;

  const seq = cursor.seq + 1;
  const lastSlot = fresh.at(-1)!.slot;
  const lines = [
    { type: "header", demoId: demo.id, seq, previousHash: cursor.lastHash, lastSlot },
    ...fresh.map(({ item }) =>
      item.cancelledAt
        ? { type: "cancel", participantId: item.participantId, cancelledAt: item.cancelledAt }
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

export async function snapshot(ctx: Context, demo: Demo): Promise<void> {
  const pk = keys.demo(demo.id);
  const [presence, members] = await Promise.all([
    ctx.store.query(pk, { prefix: "PRESENCE#" }),
    ctx.store.query(pk, { prefix: "MEMBER#" }),
  ]);
  const cells = countCells(presence.map((p) => p.cell as Point));
  const participants = members
    .map((m) => ({
      // 一覧は全員に同じものを返すので、制限した人は匿名にする
      displayName: m.restricted ? null : (m.displayName as string | null),
      demoCount: m.restricted || m.hideDemoCount ? undefined : (m.demoCount as number),
      joinedAt: m.joinedAt as string,
    }))
    .sort((a, b) => b.joinedAt.localeCompare(a.joinedAt))
    .slice(0, PARTICIPANT_LIMIT);
  const generatedAt = slotOf(ctx.now());
  await ctx.store.put({
    pk,
    sk: "SNAPSHOT",
    generatedAt,
    cells,
    participants,
    expiresAt: epochSeconds(ctx.now() + DAY_MS),
  });
  if (cells.length > 0) {
    await ctx.heatmap.put(`snapshots/${demo.id}/${generatedAt}.json`, JSON.stringify({ time: generatedAt, cells }));
  }
}

/** 開催日が終わったデモの人数とヒートマップの時系列を確定する */
export async function finalize(ctx: Context, demo: Demo): Promise<void> {
  const pk = keys.demo(demo.id);
  if (await ctx.store.get(pk, "SUMMARY")) return;
  const cursor = await exportLog(ctx, demo);
  const cancels = new Set((await ctx.store.query(pk, { prefix: "CANCEL#" })).map((c) => c.participantId));
  const all = await ctx.store.query(pk, { prefix: "CHECKIN#" });
  const checkins = all.filter((c) => !cancels.has(c.participantId));
  const first = checkins.filter((c) => !c.reRegistered);
  const rejected = await ctx.store.get(pk, "REJECTED");
  const summary = {
    demoId: demo.id,
    total: first.length,
    duringEventHours: first.filter((c) => c.duringEvent).length,
    reRegistered: checkins.length - first.length,
    cancelled: all.length - checkins.length,
    rejected: Object.fromEntries(Object.entries(rejected ?? {}).filter(([k]) => k !== "pk" && k !== "sk")),
    lastLogHash: cursor.lastHash,
  };
  const body = JSON.stringify(summary) + "\n";
  await ctx.logs.create(`logs/${demo.id}/summary.json`, body);
  const stored = (await ctx.logs.get(`logs/${demo.id}/summary.json`))!;

  const frames = [];
  for (const key of await ctx.heatmap.list(`snapshots/${demo.id}/`)) {
    const frame = JSON.parse((await ctx.heatmap.get(key))!);
    // 会場を離れた人の移動が追えないように、公開するのは範囲内だけ
    frame.cells = frame.cells.filter(
      (c: { center: Point }) => distanceMeters(c.center, demo.startPoint) <= demo.radiusMeters,
    );
    frames.push(frame);
  }
  await ctx.heatmap.put(`timelines/${demo.id}.json`, JSON.stringify({ frames }));

  // 最後に書く。これがあれば確定済み
  const { total, duringEventHours, reRegistered } = JSON.parse(stored);
  await ctx.store.put({ pk, sk: "SUMMARY", total, duringEventHours, reRegistered, logHash: sha256(stored) });
}

export async function aggregate(ctx: Context): Promise<void> {
  const now = ctx.now();
  const today = jstDate(now);
  const from = jstDate(now - (MAX_DEMO_DAYS + FINALIZE_DAYS) * DAY_MS);
  for (const demo of await demosBetween(ctx.store, from, today)) {
    const endDate = jstDate(Date.parse(demo.endAt));
    try {
      if (endDate >= today) {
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
