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
  const timeline = await ctx.heatmap.get(`timelines/${params.demoId}.json`);
  if (!timeline) throw new ApiError("not_found", "not finalized yet");
  return ok(JSON.parse(timeline));
}
