import { createHash } from "node:crypto";
import { ApiError } from "../errors.ts";
import { cellCenter } from "../geo.ts";
import { accountId, type Call, newId, noContent, ok } from "../http.ts";
import { id, invalid, location, parseJson, str } from "../input.ts";
import { findDemo, type History, isEventDay, keys, type Profile } from "../model.ts";
import type { Item } from "../store.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "../time.ts";
import { profileOf } from "./auth.ts";
import { joined } from "./demos.ts";

export type Category = "urgent" | "info";
/** 定型文の種類はサーバーで決める */
export const TEMPLATES: Record<string, Category> = {
  kairo: "info",
  water: "info",
  toilet: "info",
  need_help: "urgent",
  sick: "urgent",
};
const MAX_TEXT = 100;
const POST_INTERVAL_SECONDS = 30;
const REPORT_DAYS = 30;

export interface Message extends Item {
  id: string;
  templateId?: string;
  text?: string;
  category: Category;
  /** 投稿した時点で参加認証したことのあるデモの数 */
  authorDemoCount: number;
  /** 投稿者が参加回数を隠している */
  hideDemoCount: boolean;
  displayName: string | null;
  participantId: string;
  postedAt: string;
  position: { latitude: number; longitude: number };
}

const view = (m: Message, mine: boolean) => ({
  id: m.id,
  templateId: m.templateId,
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

/**
 * 読む、通報する、ブロックするは、参加していなくてもできる（開催日のうちだけ）。
 * 参加していれば、開催日の後も使える
 */
async function reader(call: Call, account: string, demoId: string) {
  const demo = await findDemo(call.ctx.store, demoId);
  const history = await call.ctx.store.get<History>(keys.device(account), `HISTORY#${demo.id}`);
  if (!history && !isEventDay(demo, call.ctx.now())) throw new ApiError("not_joined");
  return { demoId: demo.id, participantId: history?.participantId };
}

async function blockedBy(call: Call, account: string): Promise<Set<string>> {
  const items = await call.ctx.store.query(keys.device(account), { prefix: "BLOCK#" });
  return new Set(items.map((i) => i.sk.slice("BLOCK#".length)));
}

export async function listMessages(call: Call) {
  const account = accountId(call);
  const { demoId, participantId } = await reader(call, account, call.params.demoId);
  const [messages, blocked] = await Promise.all([
    call.ctx.store.query<Message>(keys.demo(demoId), { prefix: "MSG#", reverse: true, limit: 50 }),
    blockedBy(call, account),
  ]);
  return ok({
    messages: messages
      .filter((m) => !blocked.has(m.participantId))
      .map((m) => view(m, m.participantId === participantId)),
  });
}

export async function postMessage(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const history: History = await joined(call, account, demo.id);
  const body = parseJson(call.body);
  const at = location(body.location);
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) throw new ApiError("not_event_day");
  if ((body.templateId === undefined) === (body.text === undefined)) invalid("specify templateId or text");
  const templateId = body.templateId === undefined ? undefined : str(body.templateId, "templateId");
  if (templateId && !Object.hasOwn(TEMPLATES, templateId)) invalid("unknown templateId");
  if (body.category !== undefined && body.category !== "urgent" && body.category !== "info") invalid("unknown category");
  const category = templateId ? TEMPLATES[templateId] : ((body.category as Category | undefined) ?? "info");
  const text = body.text === undefined ? undefined : str(body.text, "text", 1000).trim();
  if (text !== undefined && (text.length === 0 || [...text].length > MAX_TEXT)) invalid("invalid text");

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
    templateId,
    text,
    category,
    authorDemoCount: joinedDemos.length,
    hideDemoCount: profile.hideDemoCount,
    displayName: profile.displayName,
    participantId: history.participantId,
    postedAt: slotOf(now),
    position: cellCenter(at),
    expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS),
  };
  await call.ctx.store.put(message);
  return ok(view(message, true), 201);
}

export async function deleteMessage(call: Call) {
  const account = accountId(call);
  const history = await joined(call, account, call.params.demoId);
  const message = await findMessage(call, history.demoId, id(call.params.messageId, "messageId"));
  if (message.participantId !== history.participantId) throw new ApiError("not_found", "message not found");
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
      message: { id: message.id, text: message.text, templateId: message.templateId },
      expiresAt: epochSeconds(call.ctx.now() + REPORT_DAYS * DAY_MS),
    },
    { notExists: true },
  );
  if (isNew) {
    await call.ctx.notify(
      "DemoCounter: メッセージの通報",
      JSON.stringify({ demoId, messageId: message.id, reason, detail, text: message.text, templateId: message.templateId }, null, 2),
    );
  }
  return noContent(202);
}

export async function blockAuthor(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const { demoId, participantId } = await reader(call, account, id(body.demoId, "demoId"));
  const message = await findMessage(call, demoId, id(body.messageId, "messageId"));
  if (message.participantId === participantId) invalid("cannot block yourself");
  await call.ctx.store.put({ pk: keys.device(account), sk: `BLOCK#${message.participantId}` });
  return noContent();
}
