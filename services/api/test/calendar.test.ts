import assert from "node:assert/strict";
import { test } from "node:test";
import { importCalendar, parseCalendar } from "../src/calendar.ts";
import { demosBetween, findDemo, saveDemo } from "../src/model.ts";
import { MemoryStore } from "../src/store.ts";

const now = Date.parse("2027-03-07T08:15:00+09:00");
// 実際の掲載は使わず、同じ形の架空の行を作る
const row = (number: number, more: object = {}) => ({
  id: `demo-${number}`, n: `デモ${number}`, pl: "駅前", stn: "", org: "", s: "2027-03-07", e: null, pos: "2027-03-07",
  st: "10:00", et: "11:00", x: "approved", gh: 0, t: "アクション", la: 35.6, ln: 139.7, ...more,
});
const page = (items: object[], today = "2027-03-07") =>
  `<html><script id="dc-data" type="application/json">${JSON.stringify({ today, items })}</script></html>`;

test("当日の、会場のあるデモを取り込む形にする", () => {
  const { demos, skipped } = parseCalendar(page([
    row(1),
    row(2, { et: "" }),
    row(3, { s: "2027-03-06", e: "2027-03-08" }),
    row(4, { s: "2026-12-01", e: "2027-12-01" }),
    row(5, { la: null, ln: null }),
    row(6, { t: "オンライン" }),
    row(7, { pos: "2027-03-08" }),
  ]), now);
  assert.deepEqual(demos.map((d) => d.id), ["1", "2", "3", "4-20270307"]);
  assert.equal(skipped, 1);
  assert.equal(demos[0]!.sourceUrl, "https://democalendar.jp/demo-1");
  assert.equal(demos[1]!.endAt, "2027-03-07T14:59:00.000Z");
  assert.equal(demos[2]!.startAt, "2027-03-06T01:00:00.000Z");
  assert.equal(demos[3]!.startAt, "2027-03-07T01:00:00.000Z");
});

test("ページがおかしければ失敗にする", () => {
  assert.throws(() => parseCalendar("<html></html>", now), /埋め込み/);
  assert.throws(() => parseCalendar(page([row(1)], "2027-03-06"), now), /日付/);
  assert.throws(() => parseCalendar(page([row(1, { pos: undefined })]), now), /取り込めるデモがありません/);
  assert.throws(() => parseCalendar(page([row(1), row(2, { la: null }), row(3, { la: null })]), now), /半分/);
});

test("保存し、変わらなければ書かず、中止は一覧から外す", async () => {
  const store = new MemoryStore();
  const serve = (items: object[], status = 200) => async () => new Response(page(items), { status });
  assert.deepEqual(await importCalendar(store, now, serve([row(1), row(2)])), { found: 2, saved: 2, removed: 0, skipped: 0 });
  await saveDemo(store, { ...(await findDemo(store, "1")), radiusMeters: 800, total: 5 });
  assert.equal((await importCalendar(store, now, serve([row(1), row(2)]))).saved, 0);
  await importCalendar(store, now, serve([row(1, { n: "改名" }), row(2, { x: "cancelled" })]));
  const first = await findDemo(store, "1");
  assert.deepEqual([first.title, first.radiusMeters, first.total], ["改名", 800, 5]);
  assert.deepEqual((await demosBetween(store, "2027-03-07", "2027-03-07")).map((d) => d.id), ["1"]);
  assert.equal((await findDemo(store, "2")).title, "デモ2");
  await assert.rejects(importCalendar(store, now, serve([row(1)], 500)), /500/);
});
