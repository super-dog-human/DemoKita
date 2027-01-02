import type { Context } from "./context.ts";
import { geminiJudge } from "./gemini.ts";
import { gsiGeocode } from "./geocode.ts";
import { type Env, required } from "./environment.ts";
import { reportNotifier } from "./notify.ts";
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
    notify: reportNotifier(env),
    judge: env.GEMINI_API_KEY ? geminiJudge(env.GEMINI_API_KEY, env.GEMINI_MODEL) : undefined,
    geocode: gsiGeocode(),
    autoPublish: env.AUTO_PUBLISH === "true",
  };
}
