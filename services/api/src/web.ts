// Web 版（apps/web/public）を API と同じ場所から配信する。決まったファイルだけを返す
import { readFile } from "node:fs/promises";
import type { Store } from "./store.ts";
import { DAY_MS, epochSeconds } from "./time.ts";

const files: Record<string, [string, string]> = {
  "/": ["index.html", "text/html; charset=utf-8"],
  "/app.js": ["app.js", "text/javascript; charset=utf-8"],
  "/heat.js": ["heat.js", "text/javascript; charset=utf-8"],
  "/style.css": ["style.css", "text/css; charset=utf-8"],
};

/** ビルドした後は dist/web、ソースから動かすときは apps/web/public */
const roots = ["./web/", "../../../apps/web/public/"].map((path) => new URL(path, import.meta.url));

/**
 * 1日に地図を読み込める回数。無料枠（月1万回）にほぼ収める。
 * Google 側の上限（300回）より少し手前で止めて、こちらの言葉で謝れるようにする
 */
export const DAILY_MAP_LOADS = 290;

/** 今日の読み込みを1回分使う。上限を超えていれば false。日付は Google の上限と同じく太平洋時間で区切る */
export async function takeMapLoad(store: Store, now: number) {
  const day = new Intl.DateTimeFormat("sv-SE", { timeZone: "America/Los_Angeles" }).format(now);
  await store.increment("WEBMAPS", day, "loads", 1, epochSeconds(now + 3 * DAY_MS));
  return ((await store.get("WEBMAPS", day))?.loads as number) <= DAILY_MAP_LOADS;
}

export async function staticFile(request: { method: string; path: string }, env: NodeJS.ProcessEnv, takeLoad: () => Promise<boolean>) {
  if (request.method !== "GET") return undefined;
  const headers = (type: string) => ({
    "content-type": type,
    "cache-control": "public, max-age=300",
    "x-content-type-options": "nosniff",
    "referrer-policy": "strict-origin-when-cross-origin",
  });
  if (request.path === "/config.json") {
    const limited = !!env.MAPS_WEB_KEY && !(await takeLoad());
    const config = { mapsKey: limited ? "" : (env.MAPS_WEB_KEY ?? ""), limited, needsKey: env.APP_ENV === "staging" };
    // 開くたびに数えるので、使い回させない
    return { headers: { ...headers("application/json"), "cache-control": "no-store" }, body: JSON.stringify(config) };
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
