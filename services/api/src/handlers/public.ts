// Web 版に公開するのは、開催日が終わったデモだけ。内容はもう変わらないので、ブラウザに使い回してもらう
import { ApiError } from "../errors.ts";
import { type Call, ok } from "../http.ts";
import { jstDate } from "../time.ts";
import { listDemos } from "./demos.ts";
import { type Demo, keys } from "../model.ts";

const cached = (body: unknown, seconds: number) => ({ ...ok(body), headers: { "cache-control": `public, max-age=${seconds}` } });

export async function publicDemos(call: Call) {
  const { demos } = (await listDemos(call)).body as { demos: Demo[] };
  const today = jstDate(call.ctx.now());
  return cached({ demos: demos.filter((d) => jstDate(Date.parse(d.endAt)) < today) }, 300);
}

export async function publicCount({ ctx, params }: Call) {
  const summary = await ctx.store.get(keys.demo(params.demoId), "SUMMARY");
  if (!summary) throw new ApiError("not_found", "not finalized yet");
  const { total, duringEventHours, reRegistered, logHash } = summary;
  return cached({ total, duringEventHours, reRegistered, logHash }, 3600);
}

export async function publicHeatmap({ ctx, params }: Call) {
  // 確定版は開催日が終わってから作られるので、開催中の分は返らない（Firestore も読まない）
  const timeline = await ctx.heatmap.get(`timelines/${params.demoId}.json`);
  if (!timeline) throw new ApiError("not_found", "no data yet");
  return cached(JSON.parse(timeline), 3600);
}
