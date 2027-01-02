// 告知の URL の投稿。Gemini の判定と、ここでの確認の両方を通ったものだけを自動で掲載する
import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { assertAllowed, normalize } from "../filter.ts";
import type { Judgement } from "../gemini.ts";
import type { Point } from "../geo.ts";
import { accountId, type Call, ok } from "../http.ts";
import { parseJson, str } from "../input.ts";
import { type Demo, saveDemo } from "../model.ts";
import { DAY_MS, epochSeconds, jstDate } from "../time.ts";
import { profileOf } from "./auth.ts";

const PER_ACCOUNT = 5;
/** 全体の上限。Gemini の費用とメールの量を抑える */
const PER_DAY = 100;
const MAX_DAYS_AHEAD = 90;
const DEFAULT_HOURS = 2;
/** 掲載の許可を得られなかったサイト */
const REFUSED_HOSTS = ["democalendar.jp"];

export type Result = "published" | "review" | "rejected";

/** 公開されたページの https の URL だけを受け付け、追跡用の値を落とす */
export function announcementUrl(value: string): URL {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new ApiError("invalid_request", "invalid url");
  }
  const named = /^[^:[\]]+\.[a-z][a-z0-9-]+$/i.test(url.hostname) && !/\.(local|localhost|internal|test)$/i.test(url.hostname);
  if (url.protocol !== "https:" || url.username || url.password || url.port || !named) {
    throw new ApiError("invalid_request", "invalid url");
  }
  url.hash = "";
  for (const name of [...url.searchParams.keys()]) {
    if (/^(utm_|fbclid$|gclid$|igsh$)/.test(name)) url.searchParams.delete(name);
  }
  return url;
}

const refused = (url: URL) => REFUSED_HOSTS.some((h) => url.hostname === h || url.hostname.endsWith(`.${h}`));

function period(j: Judgement): { startAt: string; endAt: string } | undefined {
  const at = (time: string) => (/^\d{4}-\d{2}-\d{2}$/.test(j.date) && /^\d{1,2}:\d{2}$/.test(time)
    ? Date.parse(`${j.date}T${time.padStart(5, "0")}:00+09:00`) : NaN);
  const start = at(j.startTime);
  if (Number.isNaN(start)) return undefined;
  const given = at(j.endTime);
  const end = given > start ? given : start + DEFAULT_HOURS * 3_600_000;
  return { startAt: new Date(start).toISOString(), endAt: new Date(end).toISOString() };
}

/** 掲載中のデモ。同じ会場の位置を使い回し、重複を見つける */
const published = async (call: Call): Promise<Demo[]> =>
  (await call.ctx.store.query("DEMOS")).map((i) => i.demo as Demo).filter((d) => !d.reviewVersion);

/** 自動で掲載できないときは、人が確認する理由を返す */
async function prepare(call: Call, url: URL, id: string, j: Judgement): Promise<{ demo?: Demo; problems: string[]; point?: Point }> {
  const { ctx } = call;
  const problems: string[] = [];
  if (j.verdict !== "publish") problems.push("AI が人の確認を求めた");
  if (!j.fetched) problems.push("ページを読めたことを確かめられない");
  if (!j.title || !j.organizer || !j.venue) problems.push("名称、主催者、会場のどれかがない");
  try {
    for (const value of [j.title, j.organizer, j.venue]) assertAllowed(value);
  } catch {
    problems.push("禁止語か連絡先が含まれる");
  }
  const when = period(j);
  if (!when) problems.push("開催日か開始時刻がわからない");
  else if (Date.parse(when.endAt) <= ctx.now()) problems.push("終了した日時");
  else if (Date.parse(when.startAt) > ctx.now() + MAX_DAYS_AHEAD * DAY_MS) problems.push(`${MAX_DAYS_AHEAD} 日より先`);

  const demos = await published(call);
  const sameVenue = demos.filter((d) => d.venue && normalize(d.venue) === normalize(j.venue));
  const point = sameVenue.at(-1)?.startPoint ?? (j.address ? await ctx.geocode?.(j.address).catch(() => undefined) : undefined);
  if (!point) problems.push("会場の位置が確定できない");
  if (when && sameVenue.some((d) => d.startAt === when.startAt)) problems.push("同じ会場と開始時刻のデモがある");
  if (ctx.autoPublish === false) problems.push("自動掲載を止めている");

  const demo = when && {
    id, title: j.title, ...when, startPoint: point ?? { latitude: 0, longitude: 0 },
    radiusMeters: 500, sourceUrl: url.href, organizer: j.organizer, venue: j.venue,
  };
  return { demo, problems, point };
}

/** remember が false の結果は覚えず、あとで出し直せば判定し直す */
async function decide(call: Call, url: URL, id: string): Promise<{ result: Result; remember: boolean }> {
  const { ctx } = call;
  const mail = (subject: string, lines: string[]) => ctx.notify(subject, [`URL: ${url.href}`, ...lines].join("\n"));
  if (refused(url)) {
    await mail("掲載の依頼を断りました", ["理由: 掲載の許可を得られなかったサイト"]);
    return { result: "rejected", remember: true };
  }
  let judgement: Judgement | undefined;
  try {
    judgement = await ctx.judge?.(url.href, jstDate(ctx.now()));
  } catch (e) {
    console.error(JSON.stringify({ severity: "ERROR", event: "judge_failed", message: (e as Error).message }));
  }
  if (!judgement) {
    await mail("掲載の依頼を確認してください", ["理由: AI の判定ができなかった"]);
    return { result: "review", remember: false };
  }
  // ページを読めずに下した reject は信用しない
  if (judgement.verdict === "reject" && judgement.fetched) {
    await mail("掲載の依頼を断りました", [`理由: ${judgement.reason}`, `名称: ${judgement.title}`]);
    return { result: "rejected", remember: true };
  }
  const { demo, problems, point } = await prepare(call, url, id, judgement);
  if (demo && problems.length === 0) {
    await saveDemo(ctx.store, demo);
    console.log(JSON.stringify({ event: "demo_published", demoId: id }));
    return { result: "published", remember: true };
  }
  const draft = {
    id, title: judgement.title, startAt: demo?.startAt ?? "", endAt: demo?.endAt ?? "",
    startPoint: point ?? { latitude: "要入力", longitude: "要入力" }, sourceUrl: url.href,
    organizer: judgement.organizer, venue: judgement.venue,
  };
  await mail("掲載の依頼を確認してください", [
    `人の確認が必要な理由: ${problems.join("、")}`,
    `AI の所見: ${judgement.reason}`,
    `住所: ${judgement.address || "記載なし"}`,
    "",
    "掲載するときは、内容と位置を直して、次の JSON をファイルに保存し、import-demos で登録してください。",
    JSON.stringify([draft], null, 2),
  ]);
  return { result: "review", remember: true };
}

export async function submitDemo(call: Call) {
  const { ctx } = call;
  const account = accountId(call);
  const { restricted } = await profileOf(call, account);
  const url = announcementUrl(str(parseJson(call.body).url, "url", 500));
  // 制限した利用者には、受け付けたように見せて何もしない（投稿の制限と同じ扱い）
  if (restricted) return ok({ result: "review" satisfies Result });
  const id = `s-${createHash("sha256").update(url.href).digest("hex").slice(0, 24)}`;
  const key = `SUBMISSION#${id}`;

  // 同じ URL は 1 回だけ判定する
  const previous = await ctx.store.get(key, "-");
  if (previous?.result) return ok({ result: previous.result });
  const now = ctx.now();
  const day = `SUBMITTED#${jstDate(now)}`;
  const count = async (sk: string) => ((await ctx.store.get(day, sk))?.count as number | undefined) ?? 0;
  if ((await count(account)) >= PER_ACCOUNT || (await count("all")) >= PER_DAY) throw new ApiError("rate_limited");
  // 処理の途中の印。失敗したまま残っても、すぐ出し直せるようにする
  if (!(await ctx.store.put({ pk: key, sk: "-", expiresAt: epochSeconds(now + 120_000) }, { notExists: true }))) {
    return ok({ result: "review" satisfies Result }, 202);
  }
  const expiresAt = epochSeconds(now + 2 * DAY_MS);
  await ctx.store.increment(day, account, "count", 1, expiresAt);
  await ctx.store.increment(day, "all", "count", 1, expiresAt);
  try {
    const { result, remember } = await decide(call, url, id);
    if (remember) await ctx.store.put({ pk: key, sk: "-", result, expiresAt: epochSeconds(now + 100 * DAY_MS) });
    else await ctx.store.delete(key, "-");
    return ok({ result });
  } catch (e) {
    await ctx.store.delete(key, "-");
    throw e;
  }
}
