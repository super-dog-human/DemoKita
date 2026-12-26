import assert from "node:assert/strict";
import { createServer } from "node:http";
import { test } from "node:test";
import type { Context } from "../src/context.ts";
import { security } from "../src/environment.ts";
import { apiHandler } from "../src/gcp.ts";
import { MemoryObjects } from "../src/objects.ts";
import { MemoryStore } from "../src/store.ts";

const KEY = "0123456789abcdefghijklmnop";
const staging = { APP_ENV: "staging", DEV_ACCESS_KEY: KEY, SESSION_TOKEN_KEY: "secret" };
const request = (key?: string) => ({ method: "GET", path: "/", query: {}, headers: { "x-dev-access-key": key }, body: Buffer.alloc(0) });

test("staging は合言葉を知る人だけが使え、dev 方式を受け付ける", () => {
  const { settings, gate } = security(staging);
  assert.deepEqual(settings.verifiers.map((v) => v.provider), ["dev"]);
  assert.equal(settings.allowSimulatedLocation, true);
  gate(request(KEY));
  for (const wrong of [undefined, "", `${KEY}x`]) assert.throws(() => gate(request(wrong)));
});

test("staging は合言葉がないか短いと起動しない", () => {
  assert.throws(() => security({ ...staging, DEV_ACCESS_KEY: undefined }));
  assert.throws(() => security({ ...staging, DEV_ACCESS_KEY: "short" }));
});

test("production には開発用の仕組みが入らない", () => {
  const production = { APP_ENV: "production", SESSION_TOKEN_KEY: "secret" };
  assert.throws(() => security({ ...production, DEV_ACCESS_KEY: KEY }), /production/);
  assert.throws(() => security(production), /APPLE_TEAM_ID/);
  assert.throws(() => security({ ...production, APP_ENV: "prod" }), /APP_ENV/);
});

test("関数の入口は、合言葉を確かめてから本体に渡す", async () => {
  const { settings, gate } = security(staging);
  const ctx: Context = {
    ...settings, store: new MemoryStore(), logs: new MemoryObjects(), heatmap: new MemoryObjects(),
    now: Date.now, notify: async () => {},
  };
  const server = createServer(apiHandler(() => ({ ctx, gate }))).listen(0, "127.0.0.1");
  await new Promise((resolve) => server.once("listening", resolve));
  const url = `http://127.0.0.1:${(server.address() as { port: number }).port}/v1/challenge`;
  try {
    assert.equal((await fetch(url, { method: "POST" })).status, 404);
    const response = await fetch(url, { method: "POST", headers: { "x-dev-access-key": KEY } });
    assert.equal(response.status, 200);
    assert.ok((await response.json() as { challenge: string }).challenge);
  } finally {
    server.close();
  }
});
