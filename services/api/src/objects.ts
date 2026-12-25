/** S3 のバケット 1 つ分。テストとローカル開発ではメモリ実装を使う */
export interface ObjectStore {
  /** 同じキーがあれば書かずに false */
  create(key: string, body: string): Promise<boolean>;
  put(key: string, body: string): Promise<void>;
  get(key: string): Promise<string | undefined>;
  list(prefix: string): Promise<string[]>;
}

export class MemoryObjects implements ObjectStore {
  readonly objects = new Map<string, string>();

  async create(key: string, body: string) {
    if (this.objects.has(key)) return false;
    this.objects.set(key, body);
    return true;
  }

  async put(key: string, body: string) {
    this.objects.set(key, body);
  }

  async get(key: string) {
    return this.objects.get(key);
  }

  async list(prefix: string) {
    return [...this.objects.keys()].filter((k) => k.startsWith(prefix)).sort();
  }
}
