import assert from "node:assert/strict";
import { test } from "node:test";
import { staticFile } from "../src/web.ts";

test("決まったファイルだけを配信し、開発環境では合言葉が要ると伝える", async () => {
  const get = (path: string, env: NodeJS.ProcessEnv = {}) => staticFile({ method: "GET", path }, env);
  assert.match(String((await get("/"))!.body), /<title>デモろぐ<\/title>/);
  assert.ok(await get("/app.js"));
  for (const path of ["/v1/demos", "/../package.json", "/constructor", "/web/index.html"]) assert.equal(await get(path), undefined);
  assert.equal(await staticFile({ method: "POST", path: "/" }, {}), undefined);
  assert.deepEqual(JSON.parse(String((await get("/config.json", { APP_ENV: "staging", MAPS_WEB_KEY: "k" }))!.body)), { mapsKey: "k", needsKey: true });
});
