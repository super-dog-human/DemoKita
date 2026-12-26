import assert from "node:assert/strict";
import { test } from "node:test";
import { CachedStore } from "../src/store-cached.ts";
import { MemoryStore } from "../src/store.ts";

test("同じ問い合わせは数秒使い回し、自分の書き込みと時間の経過で読み直す", async () => {
  let now = 0;
  const inner = new MemoryStore();
  let reads = 0;
  const query = inner.query.bind(inner);
  inner.query = ((...args: Parameters<typeof query>) => (reads++, query(...args))) as typeof inner.query;
  const store = new CachedStore(inner, { now: () => now });
  const read = async () => (await store.query("DEMO#a", { prefix: "MSG#" })).map((i) => i.sk);

  await store.put({ pk: "DEMO#a", sk: "MSG#1" });
  assert.deepEqual(await Promise.all([read(), read()]), [["MSG#1"], ["MSG#1"]]);
  assert.equal(reads, 1);

  await store.put({ pk: "DEMO#a", sk: "MSG#2" });
  assert.deepEqual(await read(), ["MSG#1", "MSG#2"]);

  // ほかのインスタンスの書き込みは、期限が切れてから見える
  await inner.put({ pk: "DEMO#a", sk: "MSG#3" });
  assert.equal((await read()).length, 2);
  now = 5000;
  assert.equal((await read()).length, 3);

  // 参加者の一覧など、ほかの問い合わせは使い回さない
  reads = 0;
  await store.query("DEMO#a", { prefix: "PRESENCE#" });
  await store.query("DEMO#a", { prefix: "PRESENCE#" });
  assert.equal(reads, 2);
});
