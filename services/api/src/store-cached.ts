// 全員が同じ内容を読むメッセージといいねの件数を、インスタンス内で数秒だけ使い回す。
// Firestore は読んだ件数で課金されるので、これがないと参加者が多い日の費用が膨らむ。
// 自分のインスタンスで書き換えたら捨てる。ほかのインスタンスの書き込みは、最大で TTL だけ遅れて見える
import type { Condition, Item, QueryOptions, Store, Write } from "./store.ts";

const shared = (pk: string, sk: string) => pk.startsWith("DEMO#") && (sk.startsWith("MSG#") || sk.startsWith("LIKES#"));
/** 全員に共通の問い合わせだけを対象にする。参加した時刻で範囲が変わるタイムラインは含まない */
const cacheable = (pk: string, { prefix, between }: QueryOptions) =>
  shared(pk, prefix ?? "") || (between !== undefined && between.every((sk) => sk.startsWith("LIKES#")));

export class CachedStore implements Store {
  private cache = new Map<string, Map<string, { until: number; items: Promise<Item[]> }>>();
  private inner: Store;
  private ttl: number;
  private now: () => number;

  constructor(inner: Store, { ttl = 5000, now = Date.now }: { ttl?: number; now?: () => number } = {}) {
    this.inner = inner;
    this.ttl = ttl;
    this.now = now;
  }

  async query<T extends Item>(pk: string, options: QueryOptions = {}) {
    if (!cacheable(pk, options)) return this.inner.query<T>(pk, options);
    const entries = this.cache.get(pk) ?? new Map();
    this.cache.set(pk, entries);
    const key = JSON.stringify(options);
    let entry = entries.get(key);
    if (!entry || entry.until <= this.now()) {
      // 問い合わせ中の結果も共有して、同時に来た分をまとめる
      entry = { until: this.now() + this.ttl, items: this.inner.query(pk, options) };
      entries.set(key, entry);
      entry.items.catch(() => entries.delete(key));
    }
    return structuredClone(await entry.items) as T[];
  }

  private forget(pk: string, sk: string) {
    if (shared(pk, sk)) this.cache.delete(pk);
  }

  get<T extends Item>(pk: string, sk: string) {
    return this.inner.get<T>(pk, sk);
  }

  async put(item: Item, condition?: Condition) {
    const written = await this.inner.put(item, condition);
    this.forget(item.pk, item.sk);
    return written;
  }

  async transact(writes: Write[]) {
    const written = await this.inner.transact(writes);
    for (const { item } of writes) this.forget(item.pk, item.sk);
    return written;
  }

  async delete(pk: string, sk: string) {
    await this.inner.delete(pk, sk);
    this.forget(pk, sk);
  }

  async take<T extends Item>(pk: string, sk: string) {
    const item = await this.inner.take<T>(pk, sk);
    this.forget(pk, sk);
    return item;
  }

  async increment(pk: string, sk: string, field: string, by?: number, expiresAt?: number) {
    await this.inner.increment(pk, sk, field, by, expiresAt);
    this.forget(pk, sk);
  }
}
