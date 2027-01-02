// 掲載と訂正の依頼。Gemini の判定と、ここでの確認の両方を通ったものだけを自動で反映する
import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { assertAllowed, normalize } from "../filter.ts";
import type { Context } from "../context.ts";
import type { Judgement, Session } from "../gemini.ts";
import { distanceMeters, type Point } from "../geo.ts";
import { accountId, type Call, ok } from "../http.ts";
import { invalid, type Json, parseJson, str } from "../input.ts";
import { type Draft, type Pending, removePending, savePending } from "../pending.ts";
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

export const refused = (url: URL) => REFUSED_HOSTS.some((h) => url.hostname === h || url.hostname.endsWith(`.${h}`));

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

/** 開催の 1 回ずつ。夜通し続くものは 1 件にまとめる。期間が分からない回は startAt が空 */
function occurrences(j: Judgement): (Session & { startAt: string; endAt: string })[] {
  const at = (date: string, time: string) => (DATE_PATTERN.test(date) && /^\d{1,2}:\d{2}$/.test(time)
    ? Date.parse(`${date}T${time.padStart(5, "0")}:00+09:00`) : NaN);
  const span = (s: Session, lastDay = s.date) => {
    const start = at(s.date, s.startTime);
    const given = at(lastDay, s.endTime);
    // 終了時刻がなければ、開始時刻から 2 時間
    const end = given > start ? given : at(lastDay, s.startTime) + DEFAULT_HOURS * 3_600_000;
    return Number.isNaN(start) || Number.isNaN(end)
      ? { ...s, startAt: "", endAt: "" }
      : { ...s, startAt: new Date(start).toISOString(), endAt: new Date(end).toISOString() };
  };
  const whole: Session = { date: j.date, startTime: j.startTime, endTime: j.endTime, venue: j.venue, address: j.address, point: j.point };
  if (j.continuous) {
    const days = [j.date, ...j.sessions.map((s) => s.date)].filter((d) => DATE_PATTERN.test(d)).sort();
    return [span({ ...whole, date: days[0] ?? "" }, days.at(-1) ?? "")];
  }
  const sessions = j.sessions.length > 0 ? j.sessions.map((s) => ({ ...s, venue: s.venue || j.venue })) : [whole];
  const unique = new Map(sessions.map((s) => [`${s.date} ${s.startTime} ${s.venue}`, span(s)]));
  return [...unique.values()].sort((a, b) => a.startAt.localeCompare(b.startAt));
}

/** 掲載中のデモ。同じ会場の位置を使い回し、重複を見つける */
export const published = async (ctx: Context): Promise<Demo[]> =>
  (await ctx.store.query("DEMOS")).map((i) => i.demo as Demo).filter((d) => !d.reviewVersion);

const sameVenue = (a: string | undefined, b: string) => !!a && normalize(a) === normalize(b);

/** 会場の位置。掲載済みの同じ会場、番地まである住所、AI の推定の順で決める */
async function locate(ctx: Context, demos: Demo[], { venue, address, point }: Session): Promise<{ point?: Point; note: string; far?: boolean }> {
  const lookUp = async (rough: boolean) => (address ? await ctx.geocode?.(address, rough).catch(() => undefined) : undefined);
  const exact = demos.findLast((d) => sameVenue(d.venue, venue))?.startPoint ?? (await lookUp(false));
  if (exact) return { point: exact, note: "掲載済みの会場か、住所の検索" };
  if (!point) return { note: "不明" };
  const near = await lookUp(true);
  return {
    point, far: !!near && distanceMeters(near, point) > MAX_ESTIMATE_GAP_METERS,
    note: near ? "AI の推定（住所の周辺であることは確認）" : "AI の推定（照らす住所がなく、未確認）",
  };
}

/** 自動で掲載できないときは、人が確認する理由を返す */
export async function prepare(ctx: Context, url: URL, id: string, j: Judgement): Promise<{ drafts: Draft[]; problems: string[]; locations: string[] }> {
  const problems = new Set<string>();
  if (j.verdict !== "publish") problems.add("AI が人の確認を求めた");
  if (!j.fetched) problems.add("ページを読めたことを確かめられない");

  const all = occurrences(j);
  // 過ぎた回は除いて、これからの分だけを載せる。人が確認する下書きには、分からない回も残す
  const known = all.filter((o) => o.startAt);
  const upcoming = known.filter((o) => Date.parse(o.endAt) > ctx.now());
  if (known.length < all.length) problems.add("開催日か開始時刻がわからない");
  else if (upcoming.length === 0) problems.add("終了した日時");
  if (upcoming.some((o) => Date.parse(o.startAt) > ctx.now() + MAX_DAYS_AHEAD * DAY_MS)) problems.add(`${MAX_DAYS_AHEAD} 日より先`);
  if (upcoming.length > MAX_DEMO_DAYS) problems.add(`開催が ${MAX_DEMO_DAYS} 回を超える`);
  if (upcoming.some((o) => Date.parse(o.endAt) - Date.parse(o.startAt) > MAX_DEMO_DAYS * DAY_MS)) problems.add(`${MAX_DEMO_DAYS} 日を超えて続く`);

  const listed = await published(ctx);
  // 取り下げたデモが、同じ告知の送り直しで自動的に戻らないようにする
  const withdrawn = (await ctx.store.query("WITHDRAWN")).map((i) => i.demo as Demo);
  const locations = new Set<string>();
  const drafts: Draft[] = [];
  for (const o of upcoming.length > 0 && known.length === all.length ? upcoming : all) {
    if (!j.title || !j.organizer || !o.venue) problems.add("名称、主催者、会場のどれかがない");
    try {
      for (const value of [j.title, j.organizer, o.venue]) assertAllowed(value);
    } catch {
      problems.add("禁止語か連絡先が含まれる");
    }
    // 回ごとの住所の検索は、件数の多いページでは行わない（人が確認する）
    const found = drafts.length <= MAX_DEMO_DAYS ? await locate(ctx, listed, o) : { note: "不明" };
    if (!found.point) problems.add("会場の位置が確定できない");
    if ("far" in found && found.far) problems.add("AI の推定した位置が、住所と離れている");
    locations.add(found.point
      ? `位置（${o.venue}）: ${found.note} https://www.google.com/maps?q=${found.point.latitude},${found.point.longitude}`
      : `位置（${o.venue}）: 不明`);
    if (listed.some((d) => d.startAt === o.startAt && sameVenue(d.venue, o.venue))) problems.add("同じ会場と開始時刻のデモがある");
    const pageWithdrawn = withdrawn.some((d) => d.sourceUrl === url.href && d.startAt === o.startAt);
    if (pageWithdrawn || withdrawn.some((d) => d.startAt === o.startAt && sameVenue(d.venue, o.venue))) problems.add("取り下げたデモと同じ内容");
    // 複数回のデモは、日（同じ日に 2 回あれば時刻も）で区別する
    const sameDay = all.filter((other) => other.date === o.date).length > 1;
    const suffix = all.length > 1 ? `-${o.date.replaceAll("-", "")}${sameDay ? `-${drafts.length + 1}` : ""}` : "";
    drafts.push({
      id: `${id}${suffix}`, title: j.title, startAt: o.startAt, endAt: o.endAt, startPoint: found.point,
      radiusMeters: 500, sourceUrl: url.href, organizer: j.organizer, venue: o.venue,
    });
  }
  if (ctx.autoPublish === false) problems.add("自動掲載を止めている");
  return { drafts, problems: [...problems], locations: [...locations] };
}

/** remember が false の結果は覚えず、あとで出し直せば判定し直す */
async function decide(call: Call, account: string, url: URL, id: string): Promise<{ result: Result; remember: boolean }> {
  const { ctx } = call;
  // 件名が同じだと、メールの画面で前のものにまとまって見落とすので、依頼ごとに変える
  const mail = (subject: string, lines: string[]) => ctx.notify(`${subject} [${id.slice(-6)}]`, [`URL: ${url.href}`, `依頼した人のアカウントID: ${account}`, ...lines].join("\n"));
  // 掲載しなかったものは、運営の画面の一覧に出す
  const keep = (verdict: Pending["verdict"], reason: string, problems: string[] = [], drafts: Draft[] = []) =>
    savePending(ctx.store, { id, url: url.href, source: "share", verdict, reason, problems, drafts, at: ctx.now() });
  if (refused(url)) {
    await keep("reject", "掲載の許可を得られなかったサイト");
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
    await keep("review", "AI の判定ができなかった");
    await mail("掲載の依頼を確認してください", ["理由: AI の判定ができなかった"]);
    return { result: "review", remember: false };
  }
  // ページを読めずに下した reject は信用しない
  if (judgement.verdict === "reject" && judgement.fetched) {
    await keep("reject", judgement.reason);
    await mail("掲載の依頼を断りました", [`理由: ${judgement.reason}`, ...(judgement.title ? [`名称: ${judgement.title}`] : [])]);
    return { result: "rejected", remember: true };
  }
  const { drafts, problems, locations } = await prepare(ctx, url, id, judgement);
  if (problems.length === 0) {
    // 問題がなければ、どの回にも位置がある
    const demos = drafts as Demo[];
    for (const demo of demos) await saveDemo(ctx.store, demo);
    await removePending(ctx.store, id);
    console.log(JSON.stringify({ event: "demo_published", demoId: id, count: demos.length }));
    // 誤りに気づいて直せるように知らせる。送れなくても掲載は済んでいる
    await mail("デモを自動で掲載しました", [`AI の所見: ${judgement.reason}`, ...locations, "", JSON.stringify(demos, null, 2)]).catch(() => {});
    return { result: "published", remember: true };
  }
  await keep("review", judgement.reason, problems, drafts);
  const unknownPoint = { latitude: "要入力", longitude: "要入力" };
  await mail("掲載の依頼を確認してください", [
    `人の確認が必要な理由: ${problems.join("、")}`,
    `AI の所見: ${judgement.reason}`,
    `住所: ${judgement.address || "記載なし"}`,
    ...locations,
    "",
    "掲載するときは、内容と位置を直して、次の JSON をファイルに保存し、import-demos で登録してください。",
    JSON.stringify(drafts.map((d) => ({ ...d, startPoint: d.startPoint ?? unknownPoint })), null, 2),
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

export const digest = (value: string) => createHash("sha256").update(value).digest("hex").slice(0, 24);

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
    const known = (await published(ctx)).filter((d) => d.venue && normalize(d.venue) === normalize(changes.venue!));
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
