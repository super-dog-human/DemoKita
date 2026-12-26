// Firestore の保存先。p/{pk}/items/{sk} に 1 件ずつ置き、sk の並びと範囲で読む
import { type DocumentData, type DocumentReference, FieldValue, Firestore, Timestamp } from "@google-cloud/firestore";
import type { Condition, Item, QueryOptions, Store, Write } from "./store.ts";

/** ドキュメント ID に「/」は使えないので、置き換える */
const safe = (value: string) => encodeURIComponent(value);

/** Firestore の TTL は日時の型が必要なので、保存するときだけ ttl を足す */
const stored = (item: Item): DocumentData =>
  item.expiresAt === undefined ? item : { ...item, ttl: Timestamp.fromMillis(item.expiresAt * 1000) };

export class FirestoreStore implements Store {
  private db: Firestore;
  private root: string;
  private now: () => number;

  constructor(options: { database?: string; root?: string; now?: () => number } = {}) {
    this.db = new Firestore({ databaseId: options.database, ignoreUndefinedProperties: true });
    this.root = options.root ?? "p";
    this.now = options.now ?? Date.now;
  }

  private items = (pk: string) => this.db.collection(this.root).doc(safe(pk)).collection("items");
  private ref = (pk: string, sk: string) => this.items(pk).doc(safe(sk));

  // TTL による削除は遅れる（通常 24 時間以内）ので、読み取り側でも期限を確かめる
  private live<T extends Item>(data: DocumentData | undefined): T | undefined {
    if (!data || (data.expiresAt !== undefined && data.expiresAt * 1000 <= this.now())) return undefined;
    const { ttl: _, ...item } = data;
    return item as T;
  }

  private allows(current: DocumentData | undefined, condition?: Condition): boolean {
    if (!condition) return true;
    const item = this.live(current);
    if ("notExists" in condition) return !item;
    const { field, value } = condition.lessThan;
    return !!item && (item[field] as number) < value;
  }

  async get<T extends Item>(pk: string, sk: string) {
    return this.live<T>((await this.ref(pk, sk).get()).data());
  }

  async put(item: Item, condition?: Condition) {
    if (!condition) {
      await this.ref(item.pk, item.sk).set(stored(item));
      return true;
    }
    return this.transact([{ item, condition }]);
  }

  async transact(writes: Write[]) {
    return this.db.runTransaction(async (tx) => {
      const refs = writes.map((w) => this.ref(w.item.pk, w.item.sk));
      const current = await tx.getAll(...(refs as [DocumentReference, ...DocumentReference[]]));
      if (!writes.every((w, i) => this.allows(current[i].data(), w.condition))) return false;
      writes.forEach((w, i) => tx.set(refs[i], stored(w.item)));
      return true;
    });
  }

  async delete(pk: string, sk: string) {
    await this.ref(pk, sk).delete();
  }

  async take<T extends Item>(pk: string, sk: string) {
    const ref = this.ref(pk, sk);
    return this.db.runTransaction(async (tx) => {
      const data = (await tx.get(ref)).data();
      if (data) tx.delete(ref);
      return this.live<T>(data);
    });
  }

  async query<T extends Item>(pk: string, options: QueryOptions = {}) {
    const { prefix, between, reverse, limit } = options;
    let query = this.items(pk).orderBy("sk", reverse ? "desc" : "asc");
    const range = between ?? (prefix ? [prefix, `${prefix}\uf8ff`] : undefined);
    if (range) query = query.where("sk", ">=", range[0]).where("sk", "<=", range[1]);
    // 期限切れが混ざると limit に足りなくなるので、足りるまで続きを読む
    const found: T[] = [];
    let page = limit ? query.limit(limit) : query;
    for (;;) {
      const { docs } = await page.get();
      for (const doc of docs) {
        const item = this.live<T>(doc.data());
        if (item) found.push(item);
      }
      if (!limit || found.length >= limit || docs.length < limit) break;
      page = query.startAfter(docs[docs.length - 1]).limit(limit);
    }
    return limit ? found.slice(0, limit) : found;
  }

  async increment(pk: string, sk: string, field: string, by = 1, expiresAt?: number) {
    const expiry = expiresAt === undefined ? {} : { expiresAt, ttl: Timestamp.fromMillis(expiresAt * 1000) };
    await this.ref(pk, sk).set({ pk, sk, [field]: FieldValue.increment(by), ...expiry }, { merge: true });
  }
}
