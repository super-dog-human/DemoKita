// 環境（staging、production）ごとの認証の組み立て。クラウドには触れないので、テストできる
import { createHash, timingSafeEqual } from "node:crypto";
import { appAttestVerifier } from "./attest/appattest.ts";
import { devVerifier } from "./attest/dev.ts";
import { deviceCheckRegistry } from "./attest/devicecheck.ts";
import type { Context } from "./context.ts";
import { ApiError } from "./errors.ts";
import type { Request } from "./http.ts";

export type Env = Record<string, string | undefined>;

export function required(env: Env, name: string): string {
  const value = env[name];
  if (!value) throw new Error(`環境変数 ${name} がありません`);
  return value;
}

/**
 * staging は、開発用の合言葉を知っている人だけが使える。App Attest が使えないシミュレータや無料アカウントの
 * 実機のために、本物かを確かめない dev 方式と、シミュレートされた位置を受け付ける。
 * production には、設定を誤ってもこれらが入らないようにする
 */
export function security(env: Env): {
  settings: Pick<Context, "verifiers" | "devices" | "allowSimulatedLocation" | "tokenSecret">;
  /** 合言葉が違えば例外にする。production では何もしない */
  gate: (request: Request) => void;
} {
  const appEnv = required(env, "APP_ENV");
  if (appEnv !== "staging" && appEnv !== "production") throw new Error(`APP_ENV が不明です: ${appEnv}`);
  const staging = appEnv === "staging";
  if (!staging && env.DEV_ACCESS_KEY) throw new Error("production に DEV_ACCESS_KEY は設定できません");
  const key = staging ? required(env, "DEV_ACCESS_KEY") : undefined;
  if (key !== undefined && key.length < 24) throw new Error("DEV_ACCESS_KEY は 24 文字以上にしてください");

  const environment = staging ? "development" : "production";
  const verifiers = staging ? [devVerifier()] : [];
  // staging の App Attest と DeviceCheck は、チーム ID と鍵があるときだけ使う
  if (!staging || env.APPLE_TEAM_ID) {
    verifiers.push(appAttestVerifier({ appId: `${required(env, "APPLE_TEAM_ID")}.${required(env, "APPLE_BUNDLE_ID")}`, environment }));
  }
  const devices = !staging || env.DEVICECHECK_KEY
    ? deviceCheckRegistry({
        privateKey: required(env, "DEVICECHECK_KEY"),
        keyId: required(env, "DEVICECHECK_KEY_ID"),
        teamId: required(env, "APPLE_TEAM_ID"),
        environment,
      })
    : undefined;

  const digest = (value: string) => createHash("sha256").update(value).digest();
  return {
    settings: { verifiers, devices, allowSimulatedLocation: staging, tokenSecret: required(env, "SESSION_TOKEN_KEY") },
    gate: (request) => {
      if (key === undefined) return;
      if (!timingSafeEqual(digest(request.headers["x-dev-access-key"] ?? ""), digest(key))) {
        throw new ApiError("not_found", "no such endpoint");
      }
    },
  };
}
