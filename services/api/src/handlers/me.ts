import { countLikes } from "../likes.ts";
import { accountId, type Call, noContent, ok } from "../http.ts";
import { invalid, parseJson, str } from "../input.ts";
import { type History, keys, participations } from "../model.ts";
import { profileOf } from "./auth.ts";

const histories = (call: Call, account: string) =>
  call.ctx.store.query<History>(keys.device(account), { prefix: "HISTORY#" });

export async function getProfile(call: Call) {
  const { displayName, hideDemoCount } = await profileOf(call, accountId(call));
  return ok({ displayName, hideDemoCount });
}

/** 指定した項目だけを変える */
export async function updateProfile(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const profile = await profileOf(call, account);
  let { displayName, hideDemoCount } = profile;
  if (body.displayName !== undefined) {
    displayName = body.displayName === null ? null : str(body.displayName, "displayName", 100).trim();
    if (displayName !== null && (displayName.length === 0 || [...displayName].length > 30)) invalid("invalid displayName");
  }
  if (body.hideDemoCount !== undefined) {
    if (typeof body.hideDemoCount !== "boolean") invalid("invalid hideDemoCount");
    hideDemoCount = body.hideDemoCount as boolean;
  }
  const { store } = call.ctx;
  await store.put({ ...profile, displayName, hideDemoCount });
  // 参加中のデモの一覧と、投稿済みのメッセージにも反映する
  for (const h of await participations(store, account)) {
    const pk = keys.demo(h.demoId);
    const member = await store.get(pk, h.memberKey);
    if (member) await store.put({ ...member, displayName, hideDemoCount });
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === h.participantId) await store.put({ ...message, displayName, hideDemoCount });
    }
  }
  return noContent();
}

export async function listHistory(call: Call) {
  const items = await histories(call, accountId(call));
  // 総参加人数は、開催日が終わって確定したデモにだけ付ける
  const withTotal = await Promise.all(items.map(async (h) => {
    const summary = await call.ctx.store.get(keys.demo(h.demoId), "SUMMARY");
    return {
      demoId: h.demoId, title: h.title, joinedAt: h.joinedAt,
      ...(h.leftAt && { leftAt: h.leftAt }),
      ...(summary && { total: summary.total as number }),
    };
  }));
  return ok({ items: withTotal.sort((a, b) => b.joinedAt.localeCompare(a.joinedAt)) });
}

/** 認証ログには本人と結び付かない参加 ID だけが残る */
export async function deleteAccount(call: Call) {
  const account = accountId(call);
  const { store } = call.ctx;
  const profile = await profileOf(call, account);
  for (const h of await participations(store, account)) {
    const pk = keys.demo(h.demoId);
    await store.delete(pk, h.memberKey);
    await store.delete(pk, `PRESENCE#${h.participantId}`);
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === h.participantId) await store.delete(pk, message.sk);
    }
  }
  // 退会して登録し直しても数が増えないように、件数から引く
  await countLikes(store, account, false);
  for (const item of await store.query(keys.device(account))) await store.delete(item.pk, item.sk);
  await store.delete(`KEY#${profile.keyId}`, "-");
  return noContent();
}
