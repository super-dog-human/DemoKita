import assert from "node:assert/strict";
import { test } from "node:test";
import { collector, list, read, register, update } from "../src/collect.ts";
import type { Context } from "../src/context.ts";
import type { Judgement } from "../src/gemini.ts";
import { findDemo, saveDemo, withdrawDemo } from "../src/model.ts";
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

test("取り下げると一覧から消え、送り直しでは戻らず、掲載に戻せる。内容も直せる", async () => {
  const ctx = context(async () => GOOD);
  const { drafts } = await read(ctx, "https://example.org/a");
  await register(ctx, JSON.stringify(drafts));
  const id = drafts[0]!.id;

  await withdrawDemo(ctx.store, id);
  assert.deepEqual([(await list(ctx)).demos.length, (await list(ctx)).withdrawn.length], [0, 1]);
  await assert.rejects(findDemo(ctx.store, id), /demo not found/);
  assert.match((await read(ctx, "https://example.org/a")).problems.join(), /取り下げたデモと同じ内容/);
  await assert.rejects(update(ctx, JSON.stringify(drafts)), /demo not found/);

  await saveDemo(ctx.store, await findDemo(ctx.store, id, true));
  assert.deepEqual([(await list(ctx)).demos.length, (await list(ctx)).withdrawn.length], [1, 0]);

  await update(ctx, JSON.stringify([{ ...drafts[0], title: "直した名称", startAt: "2027-03-07T15:00:00+09:00" }]));
  const after = await list(ctx);
  assert.deepEqual(after.demos.map((d) => [d.title, d.startAt]), [["直した名称", new Date("2027-03-07T15:00:00+09:00").toISOString()]]);
});

test("掲載していないものは一覧に残り、登録すると消える。読み取れなかったものも残る", async () => {
  const ctx = context(async () => GOOD);
  const { drafts } = await read(ctx, "https://example.org/a");
  assert.deepEqual((await list(ctx)).pending.map((p) => [p.url, p.source, p.drafts.length]), [["https://example.org/a", "local", 1]]);
  await register(ctx, JSON.stringify(drafts));
  assert.equal((await list(ctx)).pending.length, 0);
  // 登録済みのものを読み直しても、未掲載には出ない
  await read(ctx, "https://example.org/a");
  assert.equal((await list(ctx)).pending.length, 0);

  ctx.judge = async () => { throw new Error("Gemini 500"); };
  await assert.rejects(read(ctx, "https://example.org/c"), /500/);
  assert.match((await list(ctx)).pending[0]!.reason, /読み取れませんでした/);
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
