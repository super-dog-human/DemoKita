import { assertAllowed } from "../filter.ts";
import { countLikes } from "../likes.ts";
import { accountId, type Call, noContent, ok } from "../http.ts";
import { invalid, parseJson, str } from "../input.ts";
import { type History, keys, participations } from "../model.ts";
import { profileOf } from "./auth.ts";

const histories = (call: Call, account: string) =>
  call.ctx.store.query<History>(keys.device(account), { prefix: "HISTORY#" });

export async function getProfile(call: Call) {
  const account = accountId(call);
  const { displayName } = await profileOf(call, account);
  // 設定の「元に戻す」を出すかを決める。別の端末でブロックした分もあるので、サーバーから返す
  const blocks = await call.ctx.store.query(keys.device(account), { prefix: "BLOCK#", limit: 1 });
  return ok({ displayName, hasBlocks: blocks.length > 0 });
}

/** 指定した項目だけを変える */
export async function updateProfile(call: Call) {
  const account = accountId(call);
  const body = parseJson(call.body);
  const profile = await profileOf(call, account);
  let { displayName } = profile;
  if (body.displayName !== undefined) {
    displayName = body.displayName === null ? null : str(body.displayName, "displayName", 100).trim();
    if (displayName !== null && (displayName.length === 0 || [...displayName].length > 30)) invalid("invalid displayName");
    if (displayName !== null) await assertAllowed(call.ctx.store, displayName);
  }
  const { store } = call.ctx;
  await store.put({ ...profile, displayName });
  // 参加中のデモの一覧と、投稿済みのメッセージにも反映する
  for (const h of await participations(store, account)) {
    const pk = keys.demo(h.demoId);
    const member = await store.get(pk, h.memberKey);
    if (member) await store.put({ ...member, displayName });
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === h.participantId) await store.put({ ...message, displayName });
    }
  }
  return noContent();
}

export async function listHistory(call: Call) {
  const items = await histories(call, accountId(call));
  // 参加人数は、開催日が終わって確定したデモにだけ付ける。
  // 確定した人数は変わらないので、履歴に書き写して、次からはデモごとの読み取りをなくす
  const withTotal = await Promise.all(items.map(async (h) => {
    let { total } = h;
    if (total === undefined) {
      total = (await call.ctx.store.get(keys.demo(h.demoId), "SUMMARY"))?.total as number | undefined;
      if (total !== undefined) await call.ctx.store.put({ ...h, total });
    }
    return {
      demoId: h.demoId, title: h.title, joinedAt: h.joinedAt,
      ...(h.leftAt && { leftAt: h.leftAt }),
      ...(total !== undefined && { total }),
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
    // 開催中の参加人数はこの一覧から数えるので、消さずに名前だけ落とす
    const member = await store.get(pk, h.memberKey);
    if (member) await store.put({ ...member, displayName: null });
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
