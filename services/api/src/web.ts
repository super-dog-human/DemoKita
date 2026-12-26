// Web 版（apps/web/public）を API と同じ場所から配信する。決まったファイルだけを返す
import { readFile } from "node:fs/promises";

const files: Record<string, [string, string]> = {
  "/": ["index.html", "text/html; charset=utf-8"],
  "/app.js": ["app.js", "text/javascript; charset=utf-8"],
  "/heat.js": ["heat.js", "text/javascript; charset=utf-8"],
  "/style.css": ["style.css", "text/css; charset=utf-8"],
};

/** ビルドした後は dist/web、ソースから動かすときは apps/web/public */
const roots = ["./web/", "../../../apps/web/public/"].map((path) => new URL(path, import.meta.url));

export async function staticFile(request: { method: string; path: string }, env: NodeJS.ProcessEnv) {
  if (request.method !== "GET") return undefined;
  const headers = (type: string) => ({
    "content-type": type,
    "cache-control": "public, max-age=300",
    "x-content-type-options": "nosniff",
    "referrer-policy": "strict-origin-when-cross-origin",
  });
  if (request.path === "/config.json") {
    const config = { mapsKey: env.MAPS_WEB_KEY ?? "", needsKey: env.APP_ENV === "staging" };
    return { headers: headers("application/json"), body: JSON.stringify(config) };
  }
  const file = Object.hasOwn(files, request.path) ? files[request.path] : undefined;
  if (!file) return undefined;
  for (const root of roots) {
    try {
      return { headers: headers(file[1]), body: await readFile(new URL(file[0], root)) };
    } catch (e) {
      if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e;
    }
  }
  return undefined;
}
