import assert from "node:assert/strict";
import { test } from "node:test";
import { gunzipSync } from "node:zlib";
import { compress, staticFile } from "../src/web.ts";

test("決まったファイルだけを配信し、開発環境では合言葉が要ると伝える", async () => {
  const get = (path: string, env: NodeJS.ProcessEnv = {}) => staticFile({ method: "GET", path }, env);
  assert.match(String((await get("/"))!.body), /<title>デモきたWeb<\/title>/);
  assert.ok(await get("/app.js"));
  for (const path of ["/v1/demos", "/../package.json", "/constructor", "/web/index.html"]) assert.equal(await get(path), undefined);
  assert.equal(await staticFile({ method: "POST", path: "/" }, {}), undefined);
  assert.deepEqual(JSON.parse(String((await get("/config.json", { APP_ENV: "staging" }))!.body)), { needsKey: true });
});

test("大きい応答は、受け取れる相手には圧縮する", () => {
  const big = "a".repeat(5000);
  const out = compress(big, "br, gzip");
  assert.equal(gunzipSync(out.body).toString(), big);
  assert.equal(out.headers["content-encoding"], "gzip");
  assert.equal(compress(big, undefined).body, big);
  assert.equal(compress("{}", "gzip").body, "{}");
});
