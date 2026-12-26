import type { Context } from "./context.ts";
import { type Env, required } from "./environment.ts";
import { GcsObjects } from "./objects-gcs.ts";
import { CachedStore } from "./store-cached.ts";
import { FirestoreStore } from "./store-firestore.ts";

export function baseContext(env: Env): Omit<Context, "verifiers" | "devices" | "tokenSecret"> {
  return {
    store: new CachedStore(new FirestoreStore()),
    logs: new GcsObjects(required(env, "LOG_BUCKET")),
    heatmap: new GcsObjects(required(env, "HEATMAP_BUCKET")),
    now: Date.now,
    minAppVersion: env.MIN_APP_VERSION,
    // 構造化ログに出し、ログに基づくアラートでメールを送る
    notify: async (subject, message) => {
      console.log(JSON.stringify({ severity: "WARNING", event: "report", message: `${subject}\n${message}` }));
    },
  };
}
