// お問い合わせフォーム（apps/site/contact.html）の送り先。Google Apps Script のウェブアプリとして配置する。
// 通知先はスクリプトのプロパティ NOTIFY_TO。なければ、スクリプトの持ち主に送る。コードにはアドレスを書かない。

const KINDS = { bug: "不具合", report: "投稿の通報", delete: "データの削除", other: "その他" };
const MAX_LENGTH = 2000;
const MAX_PER_HOUR = 20;

function doPost(e) {
  return reply(receive((e && e.parameter) || {}));
}

function receive(params) {
  if (params.kind === "report-message") return forwardReport(params);
  // 人には見えない欄。ここが埋まっていれば自動の送信なので、受け付けたふりをして捨てる
  if (params.website) return { ok: true };
  const kind = KINDS[params.kind];
  const message = String(params.message || "").trim();
  const email = String(params.email || "").trim();
  if (!kind || !message || message.length > MAX_LENGTH) return { ok: false, error: "invalid" };
  if (email && !(email.length <= 254 && /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(email))) {
    return { ok: false, error: "email" };
  }
  // 送り元は分からないので、全体の件数で迷惑な大量送信を止める
  const cache = CacheService.getScriptCache();
  const hour = "count-" + Math.floor(Date.now() / 3600000);
  const count = Number(cache.get(hour) || 0);
  if (count >= MAX_PER_HOUR) return { ok: false, error: "busy" };
  cache.put(hour, String(count + 1), 3600);

  const to = PropertiesService.getScriptProperties().getProperty("NOTIFY_TO") || Session.getEffectiveUser().getEmail();
  const mail = {
    to: to,
    subject: "【デモきた】お問い合わせ（" + kind + "）",
    body: message + "\n\n返信先: " + (email || "なし"),
  };
  if (email) mail.replyTo = email;
  MailApp.sendEmail(mail);
  return { ok: true };
}

// API サーバーからの、投稿の通報。合言葉（スクリプトのプロパティ REPORT_TOKEN）が一致するものだけを送る
function forwardReport(params) {
  const properties = PropertiesService.getScriptProperties();
  const token = properties.getProperty("REPORT_TOKEN");
  if (!token || params.token !== token) return { ok: false, error: "invalid" };
  MailApp.sendEmail({
    to: properties.getProperty("NOTIFY_TO") || Session.getEffectiveUser().getEmail(),
    subject: String(params.subject || "").slice(0, 200),
    body: String(params.message || "").slice(0, 5000),
  });
  return { ok: true };
}

function reply(value) {
  return ContentService.createTextOutput(JSON.stringify(value)).setMimeType(ContentService.MimeType.JSON);
}
