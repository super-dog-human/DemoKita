// 通報をメールで知らせる。送信は、お問い合わせの受け取りと同じ Apps Script（apps/contact）に任せる
import type { Context } from "./context.ts";
import type { Env } from "./environment.ts";

export function reportNotifier(env: Env, send: typeof fetch = fetch): Context["notify"] {
  const url = env.REPORT_URL;
  const token = env.REPORT_TOKEN;
  // 送り先を設定していない環境は、ログに出してアラートで知らせる
  if (!url || !token) {
    return async (subject, message) => {
      console.log(JSON.stringify({ severity: "WARNING", event: "report", message: `${subject}\n${message}` }));
    };
  }
  return async (subject, message) => {
    const response = await send(url, {
      method: "POST",
      body: new URLSearchParams({ kind: "report-message", token, subject: `${subject}（${env.APP_ENV}）`, message }),
      signal: AbortSignal.timeout(8000),
    });
    // 送れなかったら通報を失敗にして、利用者がやり直せるようにする。本文はログに残さない
    const result = response.ok ? ((await response.json().catch(() => ({}))) as { ok?: boolean }) : {};
    if (!result.ok) throw new Error(`通報のメールを送れません（${response.status}）`);
  };
}
