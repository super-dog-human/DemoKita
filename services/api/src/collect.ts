// 運営者が、告知の URL をまとめて読み取って登録し、登録済みのデモを直したり取り下げたりする、手元だけで使う画面。
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run collect
// Firestore への接続には、gcloud のアプリケーションのデフォルト認証を使う。
// Gemini の鍵は、GEMINI_API_KEY がなければ Secret Manager から読む（画面にもログにも出さない）。
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import type { Context } from "./context.ts";
import { parseDemos } from "./demo-file.ts";
import { normalize } from "./filter.ts";
import { geminiJudge } from "./gemini.ts";
import { gsiGeocode } from "./geocode.ts";
import { announcementUrl, digest, prepare, published, refused } from "./handlers/submissions.ts";
import { type Demo, findDemo, saveDemo, withdrawDemo } from "./model.ts";
import { FirestoreStore } from "./store-firestore.ts";
import { jstDate } from "./time.ts";

/** 無料枠の回数の上限に当たったときに、待ってやり直す時間 */
const RETRY_AFTER_MS = [20_000, 40_000];

/** 1 件の URL を読んで、登録の下書きを作る。保存はしない */
export async function read(ctx: Context, value: string, wait = (ms: number) => new Promise((r) => setTimeout(r, ms))) {
  const url = announcementUrl(value.trim());
  const empty = { url: url.href, drafts: [], locations: [] };
  if (refused(url)) return { ...empty, verdict: "reject", reason: "掲載の許可を得られなかったサイトです", problems: [] };
  if (!ctx.judge) throw new Error("Gemini の鍵がありません");
  for (let attempt = 0; ; attempt++) {
    try {
      const judgement = await ctx.judge(url.href, jstDate(ctx.now()));
      const { verdict, reason, fetched } = judgement;
      if (verdict === "reject" && fetched) return { ...empty, verdict, reason, problems: [] };
      return { url: url.href, verdict, reason, ...(await prepare(ctx, url, `s-${digest(url.href)}`, judgement)) };
    } catch (e) {
      const delay = RETRY_AFTER_MS[attempt];
      if (delay === undefined || !(e as Error).message.includes("429")) throw e;
      await wait(delay);
    }
  }
}

/** 選んだ下書きを登録する。同じ会場と開始時刻のデモが別にあるものは、登録しない */
export async function register(ctx: Context, json: string): Promise<{ saved: string[]; skipped: { id: string; title: string }[] }> {
  const listed = await published(ctx);
  const saved: string[] = [];
  const skipped: { id: string; title: string }[] = [];
  for (const demo of parseDemos(json)) {
    const same = (other: Demo) => other.id !== demo.id && other.startAt === demo.startAt
      && normalize(other.venue ?? "") === normalize(demo.venue ?? "");
    if (listed.some(same)) {
      skipped.push({ id: demo.id, title: demo.title });
      continue;
    }
    await saveDemo(ctx.store, demo);
    listed.push(demo);
    saved.push(demo.id);
  }
  return { saved, skipped };
}

/** 掲載中と、取り下げたデモ */
export async function list(ctx: Context) {
  const of = async (pk: string) => (await ctx.store.query(pk)).map((i) => i.demo as Demo);
  return { demos: await of("DEMOS"), withdrawn: await of("WITHDRAWN") };
}

/** 登録済みのデモの内容を直す。id は変えられない */
export async function update(ctx: Context, json: string) {
  const [demo] = parseDemos(json);
  if (!demo) throw new Error("デモがありません");
  await findDemo(ctx.store, demo.id);
  await saveDemo(ctx.store, demo);
  return {};
}

export function collector(ctx: Context, port: number, label: string) {
  const page = () => readFileSync(new URL("./collect.html", import.meta.url), "utf8").replaceAll("__PROJECT__", label);
  // ほかのサイトのページから操作されないように、宛先と送り元を確かめる
  const hosts = [`127.0.0.1:${port}`, `localhost:${port}`];
  return createServer(async (req, res) => {
    const reply = (status: number, body: string, type = "application/json") => {
      res.writeHead(status, { "content-type": `${type}; charset=utf-8`, "cache-control": "no-store" });
      res.end(body);
    };
    if (!hosts.includes(req.headers.host ?? "")) return reply(403, "{}");
    if (req.method === "GET" && req.url === "/") return reply(200, page(), "text/html");
    const ours = req.headers.origin === `http://${req.headers.host}` && req.headers["content-type"] === "application/json";
    if (req.method !== "POST" || !ours) return reply(404, "{}");
    try {
      const chunks: Buffer[] = [];
      for await (const chunk of req) chunks.push(chunk);
      const body = Buffer.concat(chunks).toString("utf8");
      if (req.url === "/read") return reply(200, JSON.stringify(await read(ctx, String(JSON.parse(body).url))));
      if (req.url === "/register") return reply(200, JSON.stringify(await register(ctx, body)));
      if (req.url === "/list") return reply(200, JSON.stringify(await list(ctx)));
      if (req.url === "/update") return reply(200, JSON.stringify(await update(ctx, body)));
      if (req.url === "/withdraw" || req.url === "/restore") {
        const id = String(JSON.parse(body).id);
        if (req.url === "/withdraw") await withdrawDemo(ctx.store, id);
        else await saveDemo(ctx.store, await findDemo(ctx.store, id, true));
        return reply(200, "{}");
      }
      return reply(404, "{}");
    } catch (e) {
      return reply(400, JSON.stringify({ error: (e as Error).message }));
    }
  }).listen(port, "127.0.0.1");
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const project = process.env.GOOGLE_CLOUD_PROJECT;
  if (!project) {
    console.error("GOOGLE_CLOUD_PROJECT=<プロジェクトID> を指定してください");
    process.exit(1);
  }
  const secret = process.env.GEMINI_SECRET ?? "Demokita-staging-gemini";
  const key = process.env.GEMINI_API_KEY ?? execFileSync(
    "gcloud", ["secrets", "versions", "access", "latest", `--secret=${secret}`, `--project=${project}`], { encoding: "utf8" },
  ).trim();
  // 掲載の依頼と同じ判定と位置の決め方を使う。メールやログイン関係は使わない
  const ctx = {
    store: new FirestoreStore(), now: Date.now, geocode: gsiGeocode(),
    judge: geminiJudge(key, process.env.GEMINI_MODEL), autoPublish: true,
  } as unknown as Context;
  const port = Number(process.env.PORT ?? 8790);
  collector(ctx, port, project).on("listening", () => console.log(`http://127.0.0.1:${port}/ （${project}）  終了は Ctrl+C`));
}
