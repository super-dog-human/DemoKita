// Web 版が認証なしで読むもの
import { ApiError } from "../errors.ts";
import { type Call, ok } from "../http.ts";
import { keys } from "../model.ts";
import { listDemos } from "./demos.ts";

/** ブラウザと途中のキャッシュに使い回してもらう */
const cached = (body: unknown, seconds: number) => ({ ...ok(body), headers: { "cache-control": `public, max-age=${seconds}` } });

export async function publicDemos(call: Call) {
  // Web には、版を指定した審査用のデモを出さない
  return cached((await listDemos({ ...call, headers: {} })).body, 300);
}

export async function publicCount({ ctx, params }: Call) {
  const summary = await ctx.store.get(keys.demo(params.demoId), "SUMMARY");
  if (!summary) throw new ApiError("not_found", "not finalized yet");
  const { total, duringEventHours, reRegistered, logHash } = summary;
  return cached({ total, duringEventHours, reRegistered, logHash }, 3600);
}

export async function publicHeatmap({ ctx, params }: Call) {
  // 確定した後は確定版（もう変わらない）、開催中は集計のたびに書き足している分（どちらも半径内のマスだけ）
  const timeline = await ctx.heatmap.get(`timelines/${params.demoId}.json`);
  if (timeline) return cached(JSON.parse(timeline), 3600);
  const live = await ctx.heatmap.get(`live/${params.demoId}.json`);
  if (!live) throw new ApiError("not_found", "no data yet");
  // live は、1 人だけのマスを除いてあることを画面に伝える
  return cached({ ...JSON.parse(live), live: true }, 60);
}
