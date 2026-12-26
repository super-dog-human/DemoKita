// メッセージのいいね。件数はデモ側に、誰が押したかは本人の側にだけ置く
import { keys } from "./model.ts";
import type { Item, Store } from "./store.ts";

export type Like = Item & LikeRecord;

interface LikeRecord {
  demoId: string;
  messageId: string;
  /** 件数に数えている。管理者が制限した人の分は数えない */
  counted: boolean;
}

export interface LikeState {
  likes: number;
  liked: boolean;
}

const countKey = (messageId: string) => `LIKES#${messageId}`;
const likeKey = (demoId: string, messageId: string) => `LIKE#${demoId}#${messageId}`;

const add = (store: Store, like: Like, by: number) =>
  store.increment(keys.demo(like.demoId), countKey(like.messageId), "likes", by, like.expiresAt);

export async function like(store: Store, accountId: string, value: LikeRecord & { expiresAt?: number }) {
  const item = { ...value, pk: keys.device(accountId), sk: likeKey(value.demoId, value.messageId) } as Like;
  if ((await store.put(item, { notExists: true })) && item.counted) await add(store, item, 1);
}

export async function unlike(store: Store, accountId: string, demoId: string, messageId: string) {
  const old = await store.take<Like>(keys.device(accountId), likeKey(demoId, messageId));
  if (old?.counted) await add(store, old, -1);
}

/** 並べたメッセージの分をまとめて読む。メッセージ ID は時刻順なので、範囲の問い合わせ 2 回で済む */
export async function likeStates(store: Store, accountId: string, demoId: string, messageIds: string[]) {
  const sorted = [...messageIds].sort();
  const [first, last] = [sorted[0], sorted.at(-1)!];
  const [counts, own] = sorted.length === 0 ? [[], []] : await Promise.all([
    store.query(keys.demo(demoId), { between: [countKey(first), countKey(last)] }),
    store.query<Like>(keys.device(accountId), { between: [likeKey(demoId, first), likeKey(demoId, last)] }),
  ]);
  const total = new Map(counts.map((c) => [c.sk, c.likes as number]));
  const mine = new Map((own as Like[]).map((l) => [l.messageId, l]));
  return (messageId: string): LikeState => {
    const like = mine.get(messageId);
    // 数えていない分も、本人の画面には足して見せる（本人には制限が分からない）
    return { likes: (total.get(countKey(messageId)) ?? 0) + (like && !like.counted ? 1 : 0), liked: !!like };
  };
}

/** 制限したら数えるのをやめ、解除したら数え直す */
export async function countLikes(store: Store, accountId: string, counted: boolean) {
  for (const item of await store.query<Like>(keys.device(accountId), { prefix: "LIKE#" })) {
    if (item.counted === counted) continue;
    await store.put({ ...item, counted });
    await add(store, item, counted ? 1 : -1);
  }
}
