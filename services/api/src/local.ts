// ローカル開発用のサーバー。データはメモリに置き、終了すると消える。
// 端末の本物確認をしないので、インターネットに公開しないこと。
//   npm run dev                      このMacだけから接続する
//   HOST=0.0.0.0 npm run dev         同じ LAN の実機から接続する
import { randomUUID } from "node:crypto";
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { aggregate } from "./aggregator.ts";
import { devVerifier } from "./attest/dev.ts";
import type { Context } from "./context.ts";
import { parseDemos } from "./demo-file.ts";
import { geminiJudge } from "./gemini.ts";
import { gsiGeocode } from "./geocode.ts";
import { saveDemo } from "./model.ts";
import { MemoryObjects } from "./objects.ts";
import { handle } from "./router.ts";
import { MemoryStore } from "./store.ts";
import { staticFile } from "./web.ts";

const ctx: Context = {
  store: new MemoryStore(),
  logs: new MemoryObjects(),
  heatmap: new MemoryObjects(),
  verifiers: [devVerifier()],
  // 再起動するとアカウントも消えるので、古いトークンは通さない
  tokenSecret: randomUUID(),
  now: Date.now,
  allowSimulatedLocation: process.env.ALLOW_SIMULATED === "1",
  notify: async (subject, message) => console.log(subject, message),
  judge: process.env.GEMINI_API_KEY ? geminiJudge(process.env.GEMINI_API_KEY, process.env.GEMINI_MODEL) : undefined,
  geocode: gsiGeocode(),
  autoPublish: true,
};

if (process.env.DEMOS) {
  for (const demo of parseDemos(readFileSync(process.env.DEMOS, "utf8"))) await saveDemo(ctx.store, demo);
}
setInterval(() => void aggregate(ctx), Number(process.env.AGGREGATE_SECONDS ?? 300) * 1000);

const host = process.env.HOST ?? "127.0.0.1";
const port = Number(process.env.PORT ?? 8787);

createServer(async (req, res) => {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 65_536) return void req.destroy();
    chunks.push(chunk);
  }
  const url = new URL(req.url ?? "/", "http://localhost");
  const file = await staticFile({ method: req.method ?? "GET", path: url.pathname }, process.env);
  if (file) {
    res.writeHead(200, file.headers);
    return res.end(file.body);
  }
  const response = await handle(ctx, {
    method: req.method ?? "GET",
    path: url.pathname,
    query: Object.fromEntries(url.searchParams),
    headers: req.headers as Record<string, string | undefined>,
    body: Buffer.concat(chunks),
  });
  // 本文や位置は出さず、結果だけを表示する
  const code = (response.body as { code?: string } | undefined)?.code ?? "";
  console.log(req.method, url.pathname, response.status, code);
  res.writeHead(response.status, { "content-type": "application/json" });
  res.end(response.body === undefined ? "" : JSON.stringify(response.body));
}).listen(port, host, () => console.log(`http://${host}:${port}/v1`));
