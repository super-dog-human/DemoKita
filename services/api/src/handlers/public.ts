import { ApiError } from "../errors.ts";
import { type Call, ok } from "../http.ts";
import { keys } from "../model.ts";

export async function publicCount({ ctx, params }: Call) {
  const summary = await ctx.store.get(keys.demo(params.demoId), "SUMMARY");
  if (!summary) throw new ApiError("not_found", "not finalized yet");
  const { total, duringEventHours, reRegistered, logHash } = summary;
  return ok({ total, duringEventHours, reRegistered, logHash });
}

export async function publicHeatmap({ ctx, params }: Call) {
  // 確定した後は確定版、開催中は集計のたびに書き足している分（どちらも半径内のマスだけ）
  const timeline =
    (await ctx.heatmap.get(`timelines/${params.demoId}.json`)) ?? (await ctx.heatmap.get(`live/${params.demoId}.json`));
  if (!timeline) throw new ApiError("not_found", "no data yet");
  return ok(JSON.parse(timeline));
}
