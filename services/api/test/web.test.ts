import assert from "node:assert/strict";
import { test } from "node:test";
import { MemoryStore } from "../src/store.ts";
import { DAILY_MAP_LOADS, staticFile, takeMapLoad } from "../src/web.ts";

test("決まったファイルだけを配信し、開発環境では合言葉が要ると伝える", async () => {
  const get = (path: string, env: NodeJS.ProcessEnv = {}) => staticFile({ method: "GET", path }, env, async () => true);
  assert.match(String((await get("/"))!.body), /<title>デモろぐ<\/title>/);
  assert.ok(await get("/app.js"));
  for (const path of ["/v1/demos", "/../package.json", "/constructor", "/web/index.html"]) assert.equal(await get(path), undefined);
  assert.equal(await staticFile({ method: "POST", path: "/" }, {}, async () => true), undefined);
  assert.deepEqual(JSON.parse(String((await get("/config.json", { APP_ENV: "staging", MAPS_WEB_KEY: "k" }))!.body)), { mapsKey: "k", limited: false, needsKey: true });
});

test("地図は1日の上限まで。超えたらキーを渡さず、翌日にまた数え直す", async () => {
  const now = Date.parse("2027-03-07T12:00:00+09:00");
  const store = new MemoryStore(() => now);
  for (let i = 0; i < DAILY_MAP_LOADS; i++) assert.equal(await takeMapLoad(store, now), true);
  const config = await staticFile({ method: "GET", path: "/config.json" }, { MAPS_WEB_KEY: "k" }, () => takeMapLoad(store, now));
  assert.deepEqual(JSON.parse(String(config!.body)), { mapsKey: "", limited: true, needsKey: false });
  assert.equal(await takeMapLoad(store, now + 86_400_000), true);
});
