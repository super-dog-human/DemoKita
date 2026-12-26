import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { distanceMeters } from "../geo.ts";
import { accountId, type Call, newId, noContent, ok } from "../http.ts";
import { id, invalid, location, parseJson, str } from "../input.ts";
import { findDemo, type History, isEventDay, keys, participations, type Profile } from "../model.ts";
import type { Item } from "../store.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "../time.ts";
import { profileOf } from "./auth.ts";
import { active } from "./demos.ts";

export type Category = "urgent" | "info";
const MAX_TEXT = 100;
const POST_INTERVAL_SECONDS = 30;
const REPORT_DAYS = 30;

export interface Message extends Item {
  id: string;
  text: string;
  category: Category;
  /** 投稿した時点で参加認証したことのあるデモの数 */
  authorDemoCount: number;
  /** 投稿者が参加回数を隠している */
  hideDemoCount: boolean;
  /** 管理者による制限と、そのときに使う投稿者。どちらも応答には含めない */
  restricted: boolean;
  accountId: string;
  displayName: string | null;
  participantId: string;
  postedAt: string;
  position: { latitude: number; longitude: number };
}

const view = (m: Message, mine: boolean) => ({
  id: m.id,
  text: m.text,
  category: m.category,
  authorDemoCount: m.hideDemoCount ? undefined : m.authorDemoCount,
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

/**
 * 読むと通報は、参加していなくてもできる（開催日のうちだけ）。
 * 参加していれば、開催日の後も使える
 */
async function reader(call: Call, account: string, demoId: string) {
  const demo = await findDemo(call.ctx.store, demoId);
  const history = await call.ctx.store.get<History>(keys.device(account), `HISTORY#${demo.id}`);
  if (!history && !isEventDay(demo, call.ctx.now())) throw new ApiError("not_joined");
  return { demoId: demo.id, own: await ownIds(call, account, demo.id) };
}

export async function listMessages(call: Call) {
  const account = accountId(call);
  const { demoId, own } = await reader(call, account, call.params.demoId);
  const messages = await call.ctx.store.query<Message>(keys.demo(demoId), { prefix: "MSG#", reverse: true, limit: 50 });
  return ok({
    messages: messages
      // 管理者が制限した人の投稿は、本人にだけ見せる（本人には制限が分からない）
      .filter((m) => !m.restricted || own.has(m.participantId))
      .map((m) => view(m, own.has(m.participantId))),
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
  const text = str(body.text, "text", 1000).replace(/\r\n?/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  if (text.length === 0 || [...text].length > MAX_TEXT) invalid("invalid text");

  const cooldown = {
    pk: keys.device(account),
    sk: "COOLDOWN",
    expiresAt: epochSeconds(now) + POST_INTERVAL_SECONDS,
  };
  if (!(await call.ctx.store.put(cooldown, { notExists: true }))) throw new ApiError("rate_limited");

  const profile: Profile = await profileOf(call, account);
  const joinedDemos = await call.ctx.store.query(keys.device(account), { prefix: "HISTORY#" });
  const messageId = `${now}-${newId()}`;
  const message: Message = {
    pk: keys.demo(demo.id),
    sk: messageKey(messageId),
    id: messageId,
    text,
    category,
    authorDemoCount: joinedDemos.length,
    hideDemoCount: profile.hideDemoCount,
    restricted: profile.restricted,
    accountId: account,
    displayName: profile.displayName,
    participantId: history.participantId,
    postedAt: slotOf(now),
    position: { latitude: at.latitude, longitude: at.longitude },
    expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS),
  };
  await call.ctx.store.put(message);
  return ok(view(message, true), 201);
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

export async function reportMessage(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const { demoId } = await reader(call, account, id(body.demoId, "demoId"));
  const message = await findMessage(call, demoId, id(body.messageId, "messageId"));
  const reason = str(body.reason, "reason");
  if (!["spam", "harassment", "personal_info", "other"].includes(reason)) invalid("unknown reason");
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
      "DemoCounter: メッセージの通報",
      JSON.stringify({ demoId, messageId: message.id, reason, detail, text: message.text }, null, 2),
    );
  }
  return noContent(202);
}

