// 管理者による制限。本人には知らせない
import { keys, type History, type Profile } from "./model.ts";
import type { Store } from "./store.ts";

/** 通報されたメッセージの投稿者を調べる。投稿が消えていれば、通報の控えから調べる */
export async function authorOf(store: Store, demoId: string, messageId: string): Promise<string> {
  const message = await store.get(keys.demo(demoId), `MSG#${messageId}`);
  if (message) return message.accountId as string;
  const [report] = await store.query(`REPORT#${demoId}`, { prefix: `${messageId}#`, limit: 1 });
  if (report) return report.authorAccountId as string;
  throw new Error("メッセージも通報も見つかりません");
}

/** 投稿済みのメッセージと参加者の一覧にも反映する */
export async function setRestricted(store: Store, accountId: string, restricted: boolean): Promise<void> {
  const profile = await store.get<Profile>(keys.device(accountId), "PROFILE");
  if (!profile) throw new Error("アカウントがありません（退会済みの可能性があります）");
  await store.put({ ...profile, restricted });
  for (const history of await store.query<History>(keys.device(accountId), { prefix: "HISTORY#" })) {
    const pk = keys.demo(history.demoId);
    const member = await store.get(pk, `MEMBER#${history.participantId}`);
    if (member) await store.put({ ...member, restricted });
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === history.participantId) await store.put({ ...message, restricted });
    }
  }
}
