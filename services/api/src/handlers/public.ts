import type { Context } from "../context.ts";
import { ApiError } from "../errors.ts";
import { type Call, noContent, ok, type Response } from "../http.ts";
import { id, invalid, parseJson, str } from "../input.ts";
import { type Demo, findDemo, isEventDay, keys } from "../model.ts";
import type { Store } from "../store.ts";
import { fileReport, findMessage, type Message, reportReason } from "./messages.ts";

/** 認証のない読み出しは誰でも繰り返せるので、同じ内容はしばらく使い回して読み取りを抑える */
const REPLAY_CACHE_MS = 30_000;
const PAST_REPLAY_CACHE_MS = 10 * 60_000;
const replays = new WeakMap<Store, Map<string, { until: number; response: Promise<Response> }>>();
const MAX_PUBLIC_MESSAGES = 500;

export async function publicCount({ ctx, params }: Call) {
  const summary = await ctx.store.get(keys.demo(params.demoId), "SUMMARY");
  if (!summary) throw new ApiError("not_found", "not finalized yet");
  const { total, duringEventHours, reRegistered, logHash } = summary;
  return ok({ total, duringEventHours, reRegistered, logHash });
}

export async function publicHeatmap({ ctx, params }: Call) {
  const timeline = await ctx.heatmap.get(`timelines/${params.demoId}.json`);
  if (!timeline) throw new ApiError("not_found", "not finalized yet");
  return ok(JSON.parse(timeline));
}

/** Web 版の再生に使う、分布の移り変わりとメッセージ。参加者の一覧は出さない */
export async function publicReplay({ ctx, params }: Call) {
  const cache = replays.get(ctx.store) ?? new Map();
  replays.set(ctx.store, cache);
  let entry = cache.get(params.demoId);
  if (!entry || entry.until <= ctx.now()) {
    const response = findDemo(ctx.store, params.demoId).then(async (demo) => {
      // 開催日でなければ中身はほとんど変わらないので、長く使い回して読み取りを抑える
      entry!.until = ctx.now() + (isEventDay(demo, ctx.now()) ? REPLAY_CACHE_MS : PAST_REPLAY_CACHE_MS);
      return replay(ctx, demo);
    });
    entry = { until: ctx.now() + REPLAY_CACHE_MS, response };
    cache.set(params.demoId, entry);
    entry.response.catch(() => cache.delete(params.demoId));
  }
  return entry.response;
}

async function replay(ctx: Context, demo: Demo): Promise<Response> {
  const pk = keys.demo(demo.id);
  // 確定した後は確定版、開催中は集計のたびに書き足している分
  const timeline = (await ctx.heatmap.get(`timelines/${demo.id}.json`)) ?? (await ctx.heatmap.get(`live/${demo.id}.json`));
  const summary = (await ctx.store.get(pk, "SUMMARY")) ?? (await ctx.store.get(pk, "SNAPSHOT"));
  const found = await ctx.store.query<Message>(pk, { prefix: "MSG#", reverse: true, limit: MAX_PUBLIC_MESSAGES });
  const messages = found.filter((m) => !m.restricted);
  const ids = messages.map((m) => m.id).sort();
  const counts = ids.length === 0 ? [] : await ctx.store.query(pk, { between: [`LIKES#${ids[0]}`, `LIKES#${ids.at(-1)}`] });
  const likes = new Map(counts.map((c) => [c.sk, c.likes as number]));
  return ok({
    total: summary?.total as number | undefined,
    frames: timeline ? JSON.parse(timeline).frames : [],
    messages: messages.map((m) => ({
      id: m.id,
      text: m.text,
      category: m.category,
      displayName: m.displayName,
      authorDemoCount: m.hideDemoCount ? undefined : m.authorDemoCount,
      postedAt: m.postedAt,
      position: m.position,
      likes: likes.get(`LIKES#${m.id}`) ?? 0,
    })),
  });
}

/** 認証のない通報。通知が繰り返し届かないように、メッセージと理由の組ごとに 1 件だけ受け付ける */
export async function publicReport({ ctx, body }: Call) {
  const input = parseJson(body);
  const demoId = id(input.demoId, "demoId");
  const message = await findMessage(ctx.store, demoId, id(input.messageId, "messageId"));
  const reason = reportReason(str(input.reason, "reason")) ?? invalid("unknown reason");
  const detail = input.detail === undefined ? undefined : str(input.detail, "detail", 500);
  await fileReport(ctx, demoId, message, `${message.id}#web-${reason}`, reason, detail);
  return noContent(202);
}
