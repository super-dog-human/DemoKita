// 通報と掲載の依頼をメールで知らせる。送信は、お問い合わせの受け取りと同じ Apps Script（apps/contact）に任せる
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
    // 送れなかったら操作を失敗にして、利用者がやり直せるようにする。管理者が気づけるようにログを残すが、本文や ID は入れない
    const failed = (reason: string) => {
      console.error(JSON.stringify({ severity: "ERROR", event: "report_failed", message: `通知のメールを送れません（${reason}）` }));
      return new Error(`通知のメールを送れません（${reason}）`);
    };
    const response = await send(url, {
      method: "POST",
      body: new URLSearchParams({ kind: "report-message", token, subject: `${subject}（${env.APP_ENV}）`, message }),
      signal: AbortSignal.timeout(8000),
    }).catch((e: Error) => {
      throw failed(e.name);
    });
    const result = response.ok ? ((await response.json().catch(() => ({}))) as { ok?: boolean }) : {};
    if (!result.ok) throw failed(String(response.status));
  };
}
