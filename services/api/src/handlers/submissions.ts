// 掲載と訂正の依頼。Gemini の判定と、ここでの確認の両方を通ったものだけを自動で反映する
import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { assertAllowed, normalize } from "../filter.ts";
import type { Judgement } from "../gemini.ts";
import { distanceMeters, type Point } from "../geo.ts";
import { accountId, type Call, ok } from "../http.ts";
import { invalid, type Json, parseJson, str } from "../input.ts";
import { type Demo, findDemo, keys, MAX_DEMO_DAYS, type Profile, saveDemo } from "../model.ts";
import { DAY_MS, epochSeconds, jstDate } from "../time.ts";
import { profileOf } from "./auth.ts";

const PER_ACCOUNT = 5;
/** 全体の上限。Gemini の費用とメールの量を抑える */
const PER_DAY = 100;
const MAX_DAYS_AHEAD = 366;
const DEFAULT_HOURS = 2;
/** AI の推定した位置が、住所の検索結果からこれ以上離れていれば、人が確認する */
const MAX_ESTIMATE_GAP_METERS = 2000;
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
    // X の s と t は、共有したアプリや利用者を表す
    const fromX = /(^|\.)(x|twitter)\.com$/.test(url.hostname) && (name === "s" || name === "t");
    if (fromX || /^(utm_|fbclid$|gclid$|igsh$)/.test(name)) url.searchParams.delete(name);
  }
  return url;
}

const refused = (url: URL) => REFUSED_HOSTS.some((h) => url.hostname === h || url.hostname.endsWith(`.${h}`));

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

/** 開催の期間。同じ時間帯で複数の日に開くものは、日ごとに分ける */
function periods(j: Judgement): { date: string; startAt: string; endAt: string }[] {
  const at = (date: string, time: string) => (DATE_PATTERN.test(date) && /^\d{1,2}:\d{2}$/.test(time)
    ? Date.parse(`${date}T${time.padStart(5, "0")}:00+09:00`) : NaN);
  const dates = [...new Set([j.date, ...j.dates].filter((d) => DATE_PATTERN.test(d)))].sort();
  const span = (date: string, lastDay: string) => {
    const start = at(date, j.startTime);
    const given = at(lastDay, j.endTime);
    // 終了時刻がなければ、開始時刻から 2 時間
    const end = given > start ? given : at(lastDay, j.startTime) + DEFAULT_HOURS * 3_600_000;
    return Number.isNaN(start) || Number.isNaN(end) ? [] : [{ date, startAt: new Date(start).toISOString(), endAt: new Date(end).toISOString() }];
  };
  if (dates.length === 0) return [];
  return j.continuous ? span(dates[0]!, dates.at(-1)!) : dates.flatMap((d) => span(d, d));
}

/** 掲載中のデモ。同じ会場の位置を使い回し、重複を見つける */
const published = async (call: Call): Promise<Demo[]> =>
  (await call.ctx.store.query("DEMOS")).map((i) => i.demo as Demo).filter((d) => !d.reviewVersion);

/** 自動で掲載できないときは、人が確認する理由を返す */
async function prepare(call: Call, url: URL, id: string, j: Judgement): Promise<{ demos: Demo[]; problems: string[]; point?: Point; location: string }> {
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
  const all = periods(j);
  // 過ぎた日は除いて、これからの分だけを載せる
  const upcoming = all.filter((p) => Date.parse(p.endAt) > ctx.now());
  if (all.length === 0) problems.push("開催日か開始時刻がわからない");
  else if (upcoming.length === 0) problems.push("終了した日時");
  else if (Date.parse(upcoming.at(-1)!.startAt) > ctx.now() + MAX_DAYS_AHEAD * DAY_MS) problems.push(`${MAX_DAYS_AHEAD} 日より先`);
  if (upcoming.length > MAX_DEMO_DAYS) problems.push(`開催日が ${MAX_DEMO_DAYS} 日を超える`);
  if (upcoming.some((p) => Date.parse(p.endAt) - Date.parse(p.startAt) > MAX_DEMO_DAYS * DAY_MS)) problems.push(`${MAX_DEMO_DAYS} 日を超えて続く`);

  const demos = await published(call);
  const sameVenue = demos.filter((d) => d.venue && normalize(d.venue) === normalize(j.venue));
  const lookUp = async (rough: boolean) => (j.address ? await ctx.geocode?.(j.address, rough).catch(() => undefined) : undefined);
  let point = sameVenue.at(-1)?.startPoint ?? (await lookUp(false));
  let location = "掲載済みの会場か、住所の検索";
  if (!point && j.point) {
    const near = await lookUp(true);
    if (near && distanceMeters(near, j.point) > MAX_ESTIMATE_GAP_METERS) problems.push("AI の推定した位置が、住所と離れている");
    point = j.point;
    location = near ? "AI の推定（住所の周辺であることは確認）" : "AI の推定（照らす住所がなく、未確認）";
  }
  if (!point) problems.push("会場の位置が確定できない");
  if (upcoming.some((p) => sameVenue.some((d) => d.startAt === p.startAt))) problems.push("同じ会場と開始時刻のデモがある");
  if (ctx.autoPublish === false) problems.push("自動掲載を止めている");

  // 人が確認する場合の下書きには、過ぎた日も残す
  const wanted = upcoming.length > 0 ? upcoming : all;
  const built = wanted.map((p) => ({
    id: all.length > 1 && !j.continuous ? `${id}-${p.date.replaceAll("-", "")}` : id,
    title: j.title, startAt: p.startAt, endAt: p.endAt, startPoint: point ?? { latitude: 0, longitude: 0 },
    radiusMeters: 500, sourceUrl: url.href, organizer: j.organizer, venue: j.venue,
  }));
  return { demos: built, problems, point, location };
}

/** remember が false の結果は覚えず、あとで出し直せば判定し直す */
async function decide(call: Call, account: string, url: URL, id: string): Promise<{ result: Result; remember: boolean }> {
  const { ctx } = call;
  // 件名が同じだと、メールの画面で前のものにまとまって見落とすので、依頼ごとに変える
  const mail = (subject: string, lines: string[]) => ctx.notify(`${subject} [${id.slice(-6)}]`, [`URL: ${url.href}`, `依頼した人のアカウントID: ${account}`, ...lines].join("\n"));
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
    await mail("掲載の依頼を断りました", [`理由: ${judgement.reason}`, ...(judgement.title ? [`名称: ${judgement.title}`] : [])]);
    return { result: "rejected", remember: true };
  }
  const { demos, problems, point, location } = await prepare(call, url, id, judgement);
  const map = point ? `位置: ${location} https://www.google.com/maps?q=${point.latitude},${point.longitude}` : "位置: 不明";
  if (demos.length > 0 && problems.length === 0) {
    for (const demo of demos) await saveDemo(ctx.store, demo);
    console.log(JSON.stringify({ event: "demo_published", demoId: id, count: demos.length }));
    // 誤りに気づいて直せるように知らせる。送れなくても掲載は済んでいる
    await mail("デモを自動で掲載しました", [`AI の所見: ${judgement.reason}`, map, "", JSON.stringify(demos, null, 2)]).catch(() => {});
    return { result: "published", remember: true };
  }
  const startPoint = point ?? { latitude: "要入力", longitude: "要入力" };
  const drafts = demos.length > 0 ? demos.map((d) => ({ ...d, startPoint })) : [{
    id, title: judgement.title, startAt: "", endAt: "", startPoint, sourceUrl: url.href,
    organizer: judgement.organizer, venue: judgement.venue,
  }];
  await mail("掲載の依頼を確認してください", [
    `人の確認が必要な理由: ${problems.join("、")}`,
    `AI の所見: ${judgement.reason}`,
    `住所: ${judgement.address || "記載なし"}`,
    map,
    "",
    "掲載するときは、内容と位置を直して、次の JSON をファイルに保存し、import-demos で登録してください。",
    JSON.stringify(drafts, null, 2),
  ]);
  return { result: "review", remember: true };
}

const SHARE_ID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const isShare = (account: string) => account.startsWith("share-");

/**
 * 掲載の依頼は共有シートから届く。拡張機能はアプリのアカウントを使わず、DeviceCheck のトークンで
 * 本物の端末からの依頼かを確かめる。長く使えるトークンは端末に置かない
 */
async function sharer({ ctx, headers }: Call): Promise<string> {
  const deviceToken = headers["x-device-token"];
  const shareId = headers["x-share-id"] ?? "";
  if (!ctx.devices || !deviceToken || !SHARE_ID.test(shareId)) throw new ApiError("invalid_proof", "missing device token");
  await ctx.devices.validate(str(deviceToken, "deviceToken", 8000));
  return `share-${shareId}`;
}

type Outcome = { result: Result; remember: boolean };

/** 同じ依頼は 1 回だけ判定し、1 日の件数を制限する */
async function once(call: Call, account: string, id: string, work: () => Promise<Outcome>) {
  const { ctx } = call;
  // 制限した利用者には、受け付けたように見せて何もしない（投稿の制限と同じ扱い）
  // 掲載の依頼の識別子には、制限されるまでプロフィールがない
  const profile = isShare(account) ? await ctx.store.get<Profile>(keys.device(account), "PROFILE") : await profileOf(call, account);
  if (profile?.restricted) return ok({ result: "review" satisfies Result });
  const key = `SUBMISSION#${id}`;
  const previous = await ctx.store.get(key, "-");
  if (previous?.result) {
    // 判定もメールもしないので、調べられるように残す
    console.log(JSON.stringify({ event: "submission_repeated", demoId: id, result: previous.result }));
    return ok({ result: previous.result });
  }
  const now = ctx.now();
  // データを削除して登録し直すと件数が戻るので、当日に登録し直した端末は受け付けない
  if (profile?.reRegisteredOn === jstDate(now)) throw new ApiError("rate_limited");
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
    const { result, remember } = await work();
    console.log(JSON.stringify({ event: "submission_judged", demoId: id, result }));
    if (remember) await ctx.store.put({ pk: key, sk: "-", result, expiresAt: epochSeconds(now + 100 * DAY_MS) });
    else await ctx.store.delete(key, "-");
    return ok({ result });
  } catch (e) {
    await ctx.store.delete(key, "-");
    throw e;
  }
}

const digest = (value: string) => createHash("sha256").update(value).digest("hex").slice(0, 24);

export async function submitDemo(call: Call) {
  // 個別のリクエストは記録しないので、端末の確認で断った理由だけを残す
  const account = await sharer(call).catch((e) => {
    console.warn(JSON.stringify({ severity: "WARNING", event: "submission_refused", message: (e as Error).message }));
    throw e;
  });
  const url = announcementUrl(str(parseJson(call.body).url, "url", 500));
  const id = `s-${digest(url.href)}`;
  return once(call, account, id, () => decide(call, account, url, id));
}

// MARK: 訂正

const TIME_PATTERN = /^([01]\d|2[0-3]):[0-5]\d$/;
const FIELDS = { title: "名称", date: "開催日", startTime: "開始時刻", endTime: "終了時刻", venue: "会場", organizer: "主催者" };
type Field = keyof typeof FIELDS;
export type Changes = Partial<Record<Field, string>>;

/** 決まった項目だけを、決まった形で受け付ける */
export function parseChanges(value: unknown): Changes {
  if (!value || typeof value !== "object" || Array.isArray(value)) return invalid("changes is required");
  const entries = Object.entries(value as Json).map(([name, raw]) => {
    if (!(name in FIELDS)) invalid(`unknown field: ${name}`);
    const text = str(raw, name, 100).trim();
    if (!text) invalid(`invalid ${name}`);
    if (name === "date" && (!DATE_PATTERN.test(text) || Number.isNaN(Date.parse(`${text}T00:00:00+09:00`)))) invalid("invalid date");
    if ((name === "startTime" || name === "endTime") && !TIME_PATTERN.test(text)) invalid(`invalid ${name}`);
    if (name === "title" || name === "venue" || name === "organizer") assertAllowed(text);
    return [name, text] as const;
  });
  if (entries.length === 0) invalid("no changes");
  return Object.fromEntries(entries);
}

const jstTime = (iso: string) => new Date(Date.parse(iso) + 9 * 3_600_000).toISOString().slice(11, 16);

/** 訂正を反映した内容。日時の指定がなければ、元の開催の長さを保つ */
function corrected(demo: Demo, c: Changes): Demo {
  const start = Date.parse(demo.startAt);
  const end = Date.parse(demo.endAt);
  const at = (date: string, time: string) => Date.parse(`${date}T${time}:00+09:00`);
  const newStart = at(c.date ?? jstDate(start), c.startTime ?? jstTime(demo.startAt));
  const shifted = end + newStart - start;
  const newEnd = c.endTime ? at(jstDate(shifted), c.endTime) : shifted;
  if (newEnd <= newStart || newEnd - newStart > MAX_DEMO_DAYS * DAY_MS) invalid("invalid period");
  return {
    ...demo,
    title: c.title ?? demo.title,
    venue: c.venue ?? demo.venue,
    organizer: c.organizer ?? demo.organizer,
    startAt: new Date(newStart).toISOString(),
    endAt: new Date(newEnd).toISOString(),
  };
}

/** 依頼された値が、ページから読み取った値と違う項目 */
const unconfirmed = (c: Changes, j: Judgement): string[] => (Object.keys(c) as Field[]).filter((name) => {
  const found = name === "startTime" || name === "endTime" ? j[name].padStart(5, "0") : j[name];
  return normalize(found) !== normalize(c[name]!);
}).map((name) => FIELDS[name]);

async function review(call: Call, account: string, demo: Demo, url: URL, changes: Changes): Promise<Outcome> {
  const { ctx } = call;
  const next = corrected(demo, changes);
  const requested = (Object.keys(changes) as Field[]).map((n) => `${FIELDS[n]}: ${changes[n]}`).join("\n");
  const mail = (subject: string, lines: string[]) =>
    ctx.notify(subject, [`デモ: ${demo.title}（${demo.id}）`, `根拠の URL: ${url.href}`, `依頼した人のアカウントID: ${account}`, "", requested, "", ...lines].join("\n"));
  const draft = (point: unknown) => JSON.stringify([{ ...next, startPoint: point, total: undefined }], null, 2);
  const ask = async (problems: string[], point: unknown, remember = true): Promise<Outcome> => {
    await mail("デモの修正依頼を確認してください", [
      `人の確認が必要な理由: ${problems.join("、")}`,
      "",
      "反映するときは、内容と位置を直して、次の JSON をファイルに保存し、import-demos で登録してください。",
      draft(point),
    ]);
    return { result: "review", remember };
  };
  const moved = !!changes.venue && normalize(changes.venue) !== normalize(demo.venue ?? "");
  const unknownPoint = { latitude: "要入力", longitude: "要入力" };
  const keptPoint = moved ? unknownPoint : demo.startPoint;

  // 自動の読み取りを許していないサイトは、AI に読ませず、人が確認する
  if (refused(url)) return ask(["自動で読み取らないサイト"], keptPoint);
  let j: Judgement | undefined;
  try {
    j = await ctx.judge?.(url.href, jstDate(ctx.now()), `「${demo.title}」 ${jstDate(Date.parse(demo.startAt))} ${demo.venue ?? ""}`);
  } catch (e) {
    console.error(JSON.stringify({ severity: "ERROR", event: "judge_failed", message: (e as Error).message }));
  }
  if (!j) return ask(["AI の判定ができなかった"], keptPoint, false);
  if (j.verdict === "reject" && j.fetched) {
    await mail("デモの修正依頼を断りました", [`理由: ${j.reason}`]);
    return { result: "rejected", remember: true };
  }

  const problems: string[] = [];
  if (j.verdict !== "publish") problems.push(`AI が人の確認を求めた（${j.reason}）`);
  if (!j.fetched) problems.push("ページを読めたことを確かめられない");
  const different = unconfirmed(changes, j);
  if (different.length > 0) problems.push(`ページの記載と一致しない（${different.join("・")}）`);
  if (Date.parse(next.endAt) <= ctx.now()) problems.push("終了した日時");
  else if (Date.parse(next.startAt) > ctx.now() + MAX_DAYS_AHEAD * DAY_MS) problems.push(`${MAX_DAYS_AHEAD} 日より先`);
  let point: Demo["startPoint"] | undefined = demo.startPoint;
  if (moved) {
    const known = (await published(call)).filter((d) => d.venue && normalize(d.venue) === normalize(changes.venue!));
    point = known.at(-1)?.startPoint ?? (j.address ? await ctx.geocode?.(j.address).catch(() => undefined) : undefined);
    if (!point) problems.push("新しい会場の位置が確定できない");
  }
  if (ctx.autoPublish === false) problems.push("自動掲載を止めている");
  if (problems.length > 0) return ask(problems, point ?? unknownPoint);

  await saveDemo(ctx.store, { ...next, startPoint: point! });
  console.log(JSON.stringify({ event: "demo_corrected", demoId: demo.id }));
  // 誤りに気づいて戻せるように、直す前の内容を知らせる。送れなくても反映は済んでいる
  await mail("デモを修正しました", ["直す前の内容:", JSON.stringify([{ ...demo, total: undefined }], null, 2)]).catch(() => {});
  return { result: "published", remember: true };
}

export async function correctDemo(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId!);
  if (demo.reviewVersion) throw new ApiError("not_found", "demo not found");
  const body = parseJson(call.body);
  const url = announcementUrl(str(body.url, "url", 500));
  const changes = parseChanges(body.changes);
  corrected(demo, changes); // 期間がおかしければ、数える前に断る
  const id = `c-${digest(JSON.stringify([demo, url.href, changes]))}`;
  return once(call, account, id, () => review(call, account, demo, url, changes));
}
