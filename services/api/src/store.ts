// DynamoDB の単一テーブルと同じ形の保存先。テストとローカル開発ではメモリ実装を使う
export interface Item {
  pk: string;
  sk: string;
  /** TTL（UNIX 秒） */
  expiresAt?: number;
  [key: string]: unknown;
}

export type Condition = { notExists: true } | { lessThan: { field: string; value: number } };

export interface Write {
  item: Item;
  condition?: Condition;
}

export interface QueryOptions {
  prefix?: string;
  /** sk の範囲（両端を含む）。prefix とは併用しない */
  between?: [string, string];
  reverse?: boolean;
  limit?: number;
}

export interface Store {
  get<T extends Item = Item>(pk: string, sk: string): Promise<T | undefined>;
  /** 条件を満たさなければ何も書かず false */
  put(item: Item, condition?: Condition): Promise<boolean>;
  /** すべての条件を満たすときだけ、まとめて書く */
  transact(writes: Write[]): Promise<boolean>;
  delete(pk: string, sk: string): Promise<void>;
  /** 削除して、削除前の値を返す */
  take<T extends Item = Item>(pk: string, sk: string): Promise<T | undefined>;
  query<T extends Item = Item>(pk: string, options?: QueryOptions): Promise<T[]>;
  /** 数を足す。by を負にすると引く。expiresAt を渡すと期限も付ける */
  increment(pk: string, sk: string, field: string, by?: number, expiresAt?: number): Promise<void>;
}

export class MemoryStore implements Store {
  private items = new Map<string, Item>();
  private now: () => number;

  constructor(now: () => number = Date.now) {
    this.now = now;
  }

  private key = (pk: string, sk: string) => `${pk}\u0000${sk}`;

  private live(item: Item | undefined): Item | undefined {
    return item && (item.expiresAt === undefined || item.expiresAt * 1000 > this.now()) ? item : undefined;
  }

  private allows(item: Item, condition?: Condition): boolean {
    if (!condition) return true;
    const current = this.live(this.items.get(this.key(item.pk, item.sk)));
    if ("notExists" in condition) return !current;
    const { field, value } = condition.lessThan;
    return !!current && (current[field] as number) < value;
  }

  async get<T extends Item>(pk: string, sk: string) {
    return structuredClone(this.live(this.items.get(this.key(pk, sk)))) as T | undefined;
  }

  async put(item: Item, condition?: Condition) {
    if (!this.allows(item, condition)) return false;
    this.items.set(this.key(item.pk, item.sk), structuredClone(item));
    return true;
  }

  async transact(writes: Write[]) {
    if (!writes.every((w) => this.allows(w.item, w.condition))) return false;
    for (const w of writes) this.items.set(this.key(w.item.pk, w.item.sk), structuredClone(w.item));
    return true;
  }

  async delete(pk: string, sk: string) {
    this.items.delete(this.key(pk, sk));
  }

  async take<T extends Item>(pk: string, sk: string) {
    const item = await this.get<T>(pk, sk);
    await this.delete(pk, sk);
    return item;
  }

  async query<T extends Item>(pk: string, options: QueryOptions = {}) {
    const { prefix = "", between, reverse, limit } = options;
    const found = [...this.items.values()]
      .filter((i) => i.pk === pk && this.live(i))
      .filter((i) => (between ? i.sk >= between[0] && i.sk <= between[1] : i.sk.startsWith(prefix)))
      .sort((a, b) => (a.sk < b.sk ? -1 : a.sk > b.sk ? 1 : 0));
    if (reverse) found.reverse();
    return structuredClone(found.slice(0, limit ?? found.length)) as T[];
  }

  async increment(pk: string, sk: string, field: string, by = 1, expiresAt?: number) {
    const item: Item = this.items.get(this.key(pk, sk)) ?? { pk, sk };
    item[field] = ((item[field] as number) ?? 0) + by;
    if (expiresAt !== undefined) item.expiresAt = expiresAt;
    this.items.set(this.key(pk, sk), item);
  }
}
