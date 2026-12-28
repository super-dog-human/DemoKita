import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { assertAllowed } from "../filter.ts";
import { distanceMeters } from "../geo.ts";
import { accountId, type Call, newId, noContent, ok } from "../http.ts";
import { id, invalid, location, parseJson, str } from "../input.ts";
import { like, likeStates, type LikeState, unlike } from "../likes.ts";
import { findDemo, type History, isEventDay, keys, participations, type Profile } from "../model.ts";
import type { Item } from "../store.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "../time.ts";
import { profileOf } from "./auth.ts";
import { active, joined } from "./demos.ts";

export type Category = "urgent" | "info";
const MAX_TEXT = 100;
const POST_INTERVAL_SECONDS = 30;
const REPORT_DAYS = 30;

export interface Message extends Item {
  id: string;
  text: string;
  category: Category;
  /** 管理者による制限と、そのときに使う投稿者。どちらも応答には含めない */
  restricted: boolean;
  accountId: string;
  displayName: string | null;
  participantId: string;
  postedAt: string;
  position: { latitude: number; longitude: number };
}

const view = (m: Message, mine: boolean, state: LikeState) => ({
  ...state,
  id: m.id,
  text: m.text,
  category: m.category,
  displayName: m.displayName,
  postedAt: m.postedAt,
  position: m.position,
  mine,
});

/** メッセージ ID は「時刻 + 乱数」。sk はそのまま ID を使うので、新しい順に取れる */
const messageKey = (messageId: string) => `MSG#${messageId}`;

async function findMessage(call: Call, demoId: string, messageId: string): Promise<Message> {
  const message = await call.ctx.store.get<Message>(keys.demo(demoId), messageKey(messageId));
  if (!message) throw new ApiError("not_found", "message not found");
  return message;
}

/** このデモで自分が使った参加 ID */
const ownIds = async (call: Call, account: string, demoId: string) =>
  new Set((await participations(call.ctx.store, account)).filter((p) => p.demoId === demoId).map((p) => p.participantId));

/** 自分がブロックした投稿者 */
const blockedAccounts = async (call: Call, account: string) =>
  new Set((await call.ctx.store.query(keys.device(account), { prefix: "BLOCK#" })).map((i) => i.sk.slice("BLOCK#".length)));

/** 読むと通報とブロックは、そのデモに参加した人だけ。参加を終えた後も、開催日の後も使える */
async function reader(call: Call, account: string, demoId: string) {
  const demo = await findDemo(call.ctx.store, demoId);
  await joined(call, account, demo.id);
  return { demoId: demo.id, own: await ownIds(call, account, demo.id) };
}

export async function listMessages(call: Call) {
  const account = accountId(call);
  const { demoId, own } = await reader(call, account, call.params.demoId);
  const messages = await call.ctx.store.query<Message>(keys.demo(demoId), { prefix: "MSG#", reverse: true, limit: 50 });
  // 管理者が制限した人の投稿は、本人にだけ見せる（本人には制限が分からない）
  const blocked = await blockedAccounts(call, account);
  const visible = messages.filter((m) => (!m.restricted || own.has(m.participantId)) && !blocked.has(m.accountId));
  const likes = await likeStates(call.ctx.store, account, demoId, visible.map((m) => m.id));
  return ok({ messages: visible.map((m) => view(m, own.has(m.participantId), likes(m.id))) });
}

const TIMELINE_PAGE = 50;

/** 参加者の一覧の項目。制限した人は匿名にする */
interface Member extends Item {
  displayName: string | null;
  restricted: boolean;
  joinedAt: string;
}

/** どこまで読んだか。メッセージと参加のそれぞれで、最後に返した項目の sk */
interface Cursor {
  m?: string;
  j?: string;
}

function parseCursor(value: string | undefined): Cursor {
  if (value === undefined) return {};
  try {
    const { m, j } = JSON.parse(Buffer.from(value, "base64url").toString()) as Cursor;
    if ([m, j].every((k) => k === undefined || typeof k === "string")) return { m, j };
  } catch {}
  return invalid("invalid cursor");
}

/**
 * 参加中のデモの、自分が参加した時刻より後のメッセージと参加を、新しい順に少しずつ返す。
 * 2 種類を混ぜて 1 回に 50 件まで。only で片方に絞れる
 */
export async function timeline(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const history = await active(call, account, demo.id);
  const cursor = parseCursor(call.query.before);
  const { only } = call.query;
  if (only !== undefined && only !== "messages" && only !== "joins") invalid("unknown only");
  const own = await ownIds(call, account, demo.id);

  const older = async <T extends Item>(from: string, before: string | undefined, end: string) => {
    const found = await call.ctx.store.query<T>(keys.demo(demo.id), {
      between: [from, before ?? end],
      reverse: true,
      limit: TIMELINE_PAGE + 1,
    });
    return { items: found.filter((i) => i.sk !== before), more: found.length > TIMELINE_PAGE };
  };
  // 表示の時刻は 5 分刻みでも、範囲はキーに含まれるミリ秒で区切るので、参加する前のものは入らない
  // 絞り込むときは、もう片方は読まない
  const messages = only === "joins" ? { items: [], more: false }
    : await older<Message & Item>(messageKey(String(history.joinedMs)), cursor.m, messageKey("~"));
  const members = only === "messages" ? { items: [], more: false }
    : await older<Member>(history.memberKey, cursor.j, "MEMBER#~");

  // 表示の時刻は 5 分刻みなので、並びはキーの末尾にあるミリ秒で決める
  const order = (item: Item) => Number(item.sk.slice(item.sk.lastIndexOf("#") + 1).split("-")[0]);
  const page = [
    ...messages.items.map((item) => ({ order: order(item), message: item, member: undefined })),
    ...members.items.map((item) => ({ order: order(item), message: undefined, member: item })),
  ]
    .sort((a, b) => b.order - a.order)
    .slice(0, TIMELINE_PAGE);
  const takenMessages = page.flatMap((e) => (e.message ? [e.message] : []));
  const takenMembers = page.flatMap((e) => (e.member ? [e.member] : []));
  const more = messages.more || members.more
    || takenMessages.length < messages.items.length || takenMembers.length < members.items.length;
  const next: Cursor = { m: takenMessages.at(-1)?.sk ?? cursor.m, j: takenMembers.at(-1)?.sk ?? cursor.j };

  const blocked = await blockedAccounts(call, account);
  const visible = takenMessages.filter((m) => (!m.restricted || own.has(m.participantId)) && !blocked.has(m.accountId));
  // ブロックした人の参加は、名前を出さない（項目を消すと、匿名の投稿者がいつ参加したか分かってしまう）
  const blockedMembers = new Set((await Promise.all([...blocked].map((b) => participations(call.ctx.store, b))))
    .flat().filter((p) => p.demoId === demo.id).map((p) => p.memberKey));
  const likes = await likeStates(call.ctx.store, account, demo.id, visible.map((m) => m.id));
  return ok({
    messages: visible.map((m) => view(m, own.has(m.participantId), likes(m.id))),
    joins: takenMembers.map((m) => ({
      id: m.sk,
      displayName: m.restricted || blockedMembers.has(m.sk) ? null : m.displayName,
      joinedAt: m.joinedAt,
    })),
    next: more ? Buffer.from(JSON.stringify(next)).toString("base64url") : null,
  });
}

export async function postMessage(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const history: History = await active(call, account, demo.id);
  const body = parseJson(call.body);
  const at = location(body.location);
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) throw new ApiError("not_event_day");
  // 投稿の位置はそのまま地図に出るので、会場を離れた後（帰宅後など）の投稿は受け付けない
  if (distanceMeters(at, demo.startPoint) > demo.radiusMeters) throw new ApiError("outside_area");
  if (body.category !== undefined && body.category !== "urgent" && body.category !== "info") invalid("unknown category");
  const category = (body.category as Category | undefined) ?? "info";
  // 改行は使えるが、空行の連続は 1 つにまとめる
  const text = str(body.text, "text", 1000).replace(/\r\n?/g, "\n").replace(/\n(?:[^\S\n]*\n){2,}/g, "\n\n").trim();
  if (text.length === 0 || [...text].length > MAX_TEXT) invalid("invalid text");
  await assertAllowed(call.ctx.store, text);

  const cooldown = {
    pk: keys.device(account),
    sk: "COOLDOWN",
    expiresAt: epochSeconds(now) + POST_INTERVAL_SECONDS,
  };
  if (!(await call.ctx.store.put(cooldown, { notExists: true }))) throw new ApiError("rate_limited");

  const profile: Profile = await profileOf(call, account);
  const messageId = `${now}-${newId()}`;
  const message: Message = {
    pk: keys.demo(demo.id),
    sk: messageKey(messageId),
    id: messageId,
    text,
    category,
    restricted: profile.restricted,
    accountId: account,
    displayName: profile.displayName,
    participantId: history.participantId,
    postedAt: slotOf(now),
    position: { latitude: at.latitude, longitude: at.longitude },
    expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS),
  };
  await call.ctx.store.put(message);
  return ok(view(message, true, { likes: 0, liked: false }), 201);
}

export async function deleteMessage(call: Call) {
  const account = accountId(call);
  const demoId = call.params.demoId;
  const own = await ownIds(call, account, demoId);
  if (own.size === 0) throw new ApiError("not_joined");
  const message = await findMessage(call, demoId, id(call.params.messageId, "messageId"));
  if (!own.has(message.participantId)) throw new ApiError("not_found", "message not found");
  await call.ctx.store.delete(message.pk, message.sk);
  return noContent();
}

/** いいねできるのは、開催日に参加中の人だけ。1 人 1 回 */
async function likeable(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  await active(call, account, demo.id);
  if (!isEventDay(demo, call.ctx.now())) throw new ApiError("not_event_day");
  const message = await findMessage(call, demo.id, id(call.params.messageId, "messageId"));
  if (message.restricted && !(await ownIds(call, account, demo.id)).has(message.participantId)) {
    throw new ApiError("not_found", "message not found");
  }
  return { account, demoId: demo.id, message };
}

const likeState = async (call: Call, account: string, demoId: string, messageId: string) =>
  ok((await likeStates(call.ctx.store, account, demoId, [messageId]))(messageId));

export async function likeMessage(call: Call) {
  const { account, demoId, message } = await likeable(call);
  const { restricted } = await profileOf(call, account);
  await like(call.ctx.store, account, { demoId, messageId: message.id, counted: !restricted, expiresAt: message.expiresAt });
  return likeState(call, account, demoId, message.id);
}

export async function unlikeMessage(call: Call) {
  const { account, demoId, message } = await likeable(call);
  await unlike(call.ctx.store, account, demoId, message.id);
  return likeState(call, account, demoId, message.id);
}

export async function reportMessage(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const { demoId } = await reader(call, account, id(body.demoId, "demoId"));
  const message = await findMessage(call, demoId, id(body.messageId, "messageId"));
  const reason = str(body.reason, "reason");
  if (!["spam", "personal_info", "other"].includes(reason)) invalid("unknown reason");
  const detail = body.detail === undefined ? undefined : str(body.detail, "detail", 500);
  // 同じ人の同じ通報は 1 件にまとめる。アカウント ID はそのまま残さない
  const reportId = `${message.id}#${createHash("sha256").update(account).digest("hex").slice(0, 16)}`;
  const isNew = await call.ctx.store.put(
    {
      pk: `REPORT#${demoId}`,
      sk: reportId,
      reason,
      detail,
      // 投稿が消えた後でも制限できるように残す
      authorAccountId: message.accountId,
      message: { id: message.id, text: message.text },
      expiresAt: epochSeconds(call.ctx.now() + REPORT_DAYS * DAY_MS),
    },
    { notExists: true },
  );
  if (isNew) {
    await call.ctx.notify(
      "DemoLog: メッセージの通報",
      JSON.stringify({ demoId, messageId: message.id, reason, detail, text: message.text }, null, 2),
    );
  }
  return noContent(202);
}


/** この投稿者のメッセージを、自分には出さない。相手には知らせない */
export async function blockAuthor(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const { demoId } = await reader(call, account, id(body.demoId, "demoId"));
  const message = await findMessage(call, demoId, id(body.messageId, "messageId"));
  if (message.accountId === account) invalid("cannot block yourself");
  await call.ctx.store.put({ pk: keys.device(account), sk: `BLOCK#${message.accountId}` });
  return noContent();
}

/** ブロックしている人数。設定の「元に戻す」を押せるかどうかに使う。誰かは返さない */
export async function countBlocks(call: Call) {
  return ok({ count: (await blockedAccounts(call, accountId(call))).size });
}

export async function unblockAll(call: Call) {
  const account = accountId(call);
  for (const item of await call.ctx.store.query(keys.device(account), { prefix: "BLOCK#" })) {
    await call.ctx.store.delete(item.pk, item.sk);
  }
  return noContent();
}
