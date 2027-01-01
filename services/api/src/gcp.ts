// Cloud Run functions の入口。api は公開し、aggregator は Cloud Scheduler だけが呼ぶ
import type { IncomingMessage, ServerResponse } from "node:http";
import { aggregate } from "./aggregator.ts";
import { importCalendar } from "./calendar.ts";
import type { Context } from "./context.ts";
import { security } from "./environment.ts";
import { ApiError } from "./errors.ts";
import { baseContext } from "./gcp-common.ts";
import type { Request } from "./http.ts";
import { handle } from "./router.ts";
import { FirestoreStore } from "./store-firestore.ts";
import { compress, staticFile } from "./web.ts";

/** functions-framework は、読み終えた本文を rawBody に入れる */
type Incoming = IncomingMessage & { rawBody?: Buffer };

async function readRequest(req: Incoming): Promise<Request> {
  const url = new URL(req.url ?? "/", "http://localhost");
  let body = req.rawBody;
  if (!body) {
    const chunks: Buffer[] = [];
    for await (const chunk of req) chunks.push(chunk);
    body = Buffer.concat(chunks);
  }
  return {
    method: req.method ?? "GET",
    path: url.pathname,
    query: Object.fromEntries(url.searchParams),
    headers: req.headers as Record<string, string | undefined>,
    body,
  };
}

function send(res: ServerResponse, status: number, body?: unknown, acceptEncoding?: string) {
  const out = compress(body === undefined ? "" : JSON.stringify(body), acceptEncoding);
  res.writeHead(status, { "content-type": "application/json", ...out.headers });
  res.end(out.body);
}

export function apiHandler(create: () => { ctx: Context; gate: (request: Request) => void }) {
  let instance: ReturnType<typeof create> | undefined;
  return async (req: Incoming, res: ServerResponse) => {
    instance ??= create();
    const request = await readRequest(req);
    // Web 版のページ。秘密を含まないので、staging の合言葉がなくても返す
    const file = await staticFile(request, process.env);
    if (file) {
      const out = compress(file.body, request.headers["accept-encoding"]);
      res.writeHead(200, { ...file.headers, ...out.headers });
      return res.end(out.body);
    }
    try {
      instance.gate(request);
    } catch (e) {
      if (!(e instanceof ApiError)) throw e;
      return send(res, e.status, { code: e.code, message: e.message });
    }
    const response = await handle(instance.ctx, request);
    send(res, response.status, response.body, request.headers["accept-encoding"]);
  };
}

export const api = apiHandler(() => {
  const { settings, gate } = security(process.env);
  return { ctx: { ...baseContext(process.env), ...settings }, gate };
});

export const aggregator = async (_req: Incoming, res: ServerResponse) => {
  await aggregate({ ...baseContext(process.env), verifiers: [], tokenSecret: "" });
  send(res, 204);
};

/** 失敗は ERROR のログにして、アラートのメールで知らせる */
export const importer = async (_req: Incoming, res: ServerResponse) => {
  try {
    const result = await importCalendar(new FirestoreStore(), Date.now());
    console.log(JSON.stringify({ severity: "INFO", event: "import", ...result }));
    send(res, 204);
  } catch (e) {
    console.error(JSON.stringify({ severity: "ERROR", event: "import_failed", message: `デモを取り込めません: ${(e as Error).message}` }));
    send(res, 500);
  }
};
