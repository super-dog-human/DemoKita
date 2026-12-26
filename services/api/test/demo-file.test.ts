import assert from "node:assert/strict";
import { test } from "node:test";
import { parseDemos } from "../src/demo-file.ts";

const demo = (radiusMeters?: unknown) =>
  JSON.stringify([{
    id: "a", title: "テスト", startAt: "2027-03-07T14:00:00+09:00", endAt: "2027-03-07T16:00:00+09:00",
    startPoint: { latitude: 35, longitude: 135 }, radiusMeters,
  }]);

test("参加できる範囲は 100〜1000m で、省略すると 500m", () => {
  assert.equal(parseDemos(demo())[0].radiusMeters, 500);
  assert.equal(parseDemos(demo(100))[0].radiusMeters, 100);
  assert.equal(parseDemos(demo(1000))[0].radiusMeters, 1000);
  for (const bad of [99, 1001, 500.5, "500"]) assert.throws(() => parseDemos(demo(bad)), /radiusMeters/);
});
