import assert from "node:assert/strict";
import { test } from "node:test";
import { reportNotifier } from "../src/notify.ts";

const env = { APP_ENV: "staging", REPORT_URL: "https://example.test/exec", REPORT_TOKEN: "secret" };

test("通報は Apps Script に送る", async () => {
  let sent: URLSearchParams | undefined;
  await reportNotifier(env, async (_, init) => {
    sent = init!.body as URLSearchParams;
    return Response.json({ ok: true });
  })("件名", "本文");
  assert.deepEqual(Object.fromEntries(sent!), { kind: "report-message", token: "secret", subject: "件名（staging）", message: "本文" });
});

test("送れなければ失敗にする", async () => {
  for (const response of [new Response("error", { status: 500 }), new Response("<html>"), Response.json({ ok: false })]) {
    await assert.rejects(reportNotifier(env, async () => response)("件名", "本文"));
  }
});
