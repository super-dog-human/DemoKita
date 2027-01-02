// 掲載中のデモの報告。自動では何も変えず、メールで知らせて運営者が判断する
import { ApiError } from "../errors.ts";
import { accountId, type Call, noContent } from "../http.ts";
import { invalid, parseJson, str } from "../input.ts";
import { findDemo } from "../model.ts";
import { DAY_MS, epochSeconds, jstDate } from "../time.ts";
import { profileOf } from "./auth.ts";

const REASONS: Record<string, string> = {
  ended: "中止または終了している",
  changed: "予定が変更されている",
  abusive: "暴力的・差別的なデモである",
  other: "その他",
};
/** 1 アカウントが 1 日に送れる件数 */
const PER_DAY = 10;

export async function reportDemo(call: Call) {
  const { ctx } = call;
  const account = accountId(call);
  const demo = await findDemo(ctx.store, call.params.demoId!);
  if (demo.reviewVersion) throw new ApiError("not_found", "demo not found");
  const body = parseJson(call.body);
  const reason = str(body.reason, "reason", 20);
  if (!Object.hasOwn(REASONS, reason)) invalid("unknown reason");
  const detail = body.detail === undefined ? undefined : str(body.detail, "detail", 500);
  if (reason === "other" && !detail?.trim()) invalid("detail is required");
  // 制限した利用者には、受け付けたように見せて何もしない
  if ((await profileOf(call, account)).restricted) return noContent(202);

  const now = ctx.now();
  const day = `DEMOREPORTED#${jstDate(now)}`;
  if ((((await ctx.store.get(day, account))?.count as number | undefined) ?? 0) >= PER_DAY) throw new ApiError("rate_limited");
  // 同じデモへの同じ理由は、1 日 1 回だけ知らせる
  const key = `DEMOREPORT#${demo.id}#${account}#${reason}`;
  const expiresAt = epochSeconds(now + DAY_MS);
  if (!(await ctx.store.put({ pk: key, sk: "-", expiresAt }, { notExists: true }))) return noContent(202);
  try {
    await ctx.notify(
      "【デモきた】デモの報告",
      [
        `デモ: ${demo.title}（${demo.id}）`,
        `開始: ${demo.startAt}`,
        ...(demo.sourceUrl ? [`URL: ${demo.sourceUrl}`] : []),
        `報告した人のアカウントID: ${account}`,
        `理由: ${REASONS[reason]}`,
        ...(detail ? [`詳細: ${detail}`] : []),
      ].join("\n"),
    );
  } catch (e) {
    await ctx.store.delete(key, "-");
    throw e;
  }
  await ctx.store.increment(day, account, "count", 1, expiresAt);
  return noContent(202);
}
