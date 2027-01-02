import assert from "node:assert/strict";
import { test } from "node:test";
import { collector, read, register } from "../src/collect.ts";
import type { Context } from "../src/context.ts";
import type { Judgement } from "../src/gemini.ts";
import { MemoryStore } from "../src/store.ts";

const NOW = Date.parse("2027-03-01T12:00:00+09:00");
const GOOD: Judgement = {
  verdict: "publish", reason: "主催者の告知", title: "テストの行動", organizer: "テストの会", venue: "テスト公園",
  address: "東京都千代田区永田町1丁目7", date: "2027-03-07", sessions: [], continuous: false, startTime: "14:00", endTime: "", fetched: true,
};
const context = (judge: () => Promise<Judgement>) => ({
  store: new MemoryStore(() => NOW), now: () => NOW, judge, autoPublish: true,
  geocode: async () => ({ latitude: 35.6759, longitude: 139.7448 }),
}) as unknown as Context;

test("読み取るだけでは保存せず、登録すると保存し、重複は見送る", async () => {
  let calls = 0;
  const ctx = context(async () => {
    if (calls++ === 0) throw new Error("Gemini 429");
    return GOOD;
  });
  const result = await read(ctx, " https://example.org/a ", async () => {});
  assert.deepEqual(result.problems, []);
  assert.equal((await ctx.store.query("DEMOS")).length, 0);
  assert.equal((await register(ctx, JSON.stringify(result.drafts))).saved.length, 1);
  // 同じ下書きの登録し直しは上書き、別の URL からの同じ会場と時刻は見送る
  assert.equal((await register(ctx, JSON.stringify(result.drafts))).saved.length, 1);
  const other = await read(ctx, "https://example.org/b");
  assert.match(other.problems.join(), /同じ会場と開始時刻/);
  assert.equal((await register(ctx, JSON.stringify(other.drafts))).skipped.length, 1);
  assert.equal((await ctx.store.query("DEMOS")).length, 1);
});

test("掲載の許可を得られなかったサイトは読まない", async () => {
  const ctx = context(async () => assert.fail("読んではいけない"));
  assert.equal((await read(ctx, "https://democalendar.jp/x")).verdict, "reject");
});

test("ほかのサイトからの操作を受け付けない", async () => {
  const server = collector(context(async () => GOOD), 8791, "test");
  await new Promise((r) => server.on("listening", r));
  const send = (origin: string) => fetch("http://127.0.0.1:8791/register", {
    method: "POST", headers: { origin, "content-type": "application/json" }, body: "[]",
  });
  assert.equal((await send("https://example.org")).status, 404);
  assert.equal((await send("http://127.0.0.1:8791")).status, 200);
  server.closeAllConnections();
  server.close();
});
