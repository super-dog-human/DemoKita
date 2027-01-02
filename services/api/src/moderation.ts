// 管理者による制限。本人には知らせない
import { countLikes } from "./likes.ts";
import { keys, participations, type Profile } from "./model.ts";
import type { Store } from "./store.ts";

/** 投稿済みのメッセージと参加者の一覧にも反映する */
export async function setRestricted(store: Store, accountId: string, restricted: boolean): Promise<void> {
  const profile = await store.get<Profile>(keys.device(accountId), "PROFILE");
  // share- は、アプリを開かずに掲載を依頼した端末。プロフィールがないので、制限のためだけに作る
  const share = accountId.startsWith("share-");
  if (!profile && !share) throw new Error("アカウントがありません（退会済みの可能性があります）");
  await store.put({ ...(profile ?? { pk: keys.device(accountId), sk: "PROFILE" }), restricted });
  await countLikes(store, accountId, !restricted);
  for (const history of await participations(store, accountId)) {
    const pk = keys.demo(history.demoId);
    const member = await store.get(pk, history.memberKey);
    if (member) await store.put({ ...member, restricted });
    for (const message of await store.query(pk, { prefix: "MSG#" })) {
      if (message.participantId === history.participantId) await store.put({ ...message, restricted });
    }
  }
}
