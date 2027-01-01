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

test("デモの一覧、情報、集計結果は、期限まで読み直さない", async () => {
  let now = 0;
  const inner = new MemoryStore();
  let reads = 0;
  const query = inner.query.bind(inner);
  const get = inner.get.bind(inner);
  inner.query = ((...args: Parameters<typeof query>) => (reads++, query(...args))) as typeof inner.query;
  inner.get = ((...args: Parameters<typeof get>) => (reads++, get(...args))) as typeof inner.get;
  const store = new CachedStore(inner, { now: () => now });
  const list = async () => (await store.query("DEMOS", { between: ["a", "z"] })).length;
  const title = async () => (await store.get("DEMO#a", "META"))?.title;

  assert.equal(await title(), undefined);
  await inner.put({ pk: "DEMO#a", sk: "META", title: "1" });
  await inner.put({ pk: "DEMOS", sk: "b" });
  assert.deepEqual([await title(), await list()], ["1", 1], "無かった結果は覚えない");

  // ほかのインスタンスの書き込み
  await inner.put({ pk: "DEMO#a", sk: "META", title: "2" });
  await inner.put({ pk: "DEMOS", sk: "c" });
  reads = 0;
  assert.deepEqual([await title(), await list(), reads], ["1", 1, 0]);
  now = 60_000;
  assert.deepEqual([await title(), await list()], ["2", 1]);
  now = 5 * 60_000;
  assert.equal(await list(), 2);

  // 自分の書き込みは、すぐに反映する
  await store.put({ pk: "DEMO#a", sk: "META", title: "3" });
  await store.put({ pk: "DEMOS", sk: "d" });
  assert.deepEqual([await title(), await list()], ["3", 3]);
});
