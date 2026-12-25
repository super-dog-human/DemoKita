import { accountId, type Call, noContent, ok } from "../http.ts";
import { invalid, parseJson, str } from "../input.ts";
import { type History, keys } from "../model.ts";
import { profileOf } from "./auth.ts";

const histories = (call: Call, account: string) =>
  call.ctx.store.query<History>(keys.device(account), { prefix: "HISTORY#" });

export async function updateProfile(call: Call) {
  const account = accountId(call);
  const { displayName } = parseJson(call.body);
  const name = displayName === null ? null : str(displayName, "displayName", 100).trim();
  if (name !== null && (name.length === 0 || [...name].length > 30)) invalid("invalid displayName");
  const profile = await profileOf(call, account);
  await call.ctx.store.put({ ...profile, displayName: name });
  // 参加中のデモの一覧にも反映する
  for (const h of await histories(call, account)) {
    const pk = keys.demo(h.demoId);
    const member = await call.ctx.store.get(pk, `MEMBER#${h.participantId}`);
    if (member) await call.ctx.store.put({ ...member, displayName: name });
  }
  return noContent();
}

export async function listHistory(call: Call) {
  const items = await histories(call, accountId(call));
  return ok({
    items: items
      .map((h) => ({ demoId: h.demoId, title: h.title, joinedAt: h.joinedAt }))
      .sort((a, b) => b.joinedAt.localeCompare(a.joinedAt)),
  });
}

/** 認証ログには本人と結び付かない参加 ID だけが残る */
export async function deleteAccount(call: Call) {
  const account = accountId(call);
  const { store } = call.ctx;
  const profile = await profileOf(call, account);
  for (const h of await histories(call, account)) {
    const pk = keys.demo(h.demoId);
    await store.delete(pk, `MEMBER#${h.participantId}`);
    await store.delete(pk, `PRESENCE#${h.participantId}`);
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === h.participantId) await store.delete(pk, message.sk);
    }
  }
  for (const item of await store.query(keys.device(account))) await store.delete(item.pk, item.sk);
  await store.delete(`KEY#${profile.keyId}`, "-");
  return noContent();
}
