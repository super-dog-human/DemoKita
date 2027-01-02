import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { ApiError } from "../errors.ts";
import { type Call, newId, ok } from "../http.ts";
import { id, type Json, parseJson, str } from "../input.ts";
import { keys, type Profile } from "../model.ts";
import { signToken } from "../token.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd } from "../time.ts";

const CHALLENGE_MS = 5 * 60 * 1000;
/** 共有シートは端末の確認ができないので、掲載の依頼だけに使える長めのトークンをアプリに渡す。アプリを開くたび（日ごと）に新しくなる */
export const SUBMIT_TOKEN_MS = 365 * DAY_MS;
export const submitSecret = (tokenSecret: string) => `${tokenSecret}:submit`;
const sha256 = (value: string) => createHash("sha256").update(value).digest();

export async function createChallenge({ ctx }: Call) {
  const challenge = randomBytes(32).toString("base64url");
  const expiresAt = ctx.now() + CHALLENGE_MS;
  await ctx.store.put({ pk: `CHALLENGE#${challenge}`, sk: "-", expiresAt: epochSeconds(expiresAt) });
  return ok({ challenge, expiresAt: new Date(expiresAt).toISOString() });
}

/** challenge は 1 回しか使えない */
export async function consumeChallenge({ ctx }: Call, challenge: unknown): Promise<string> {
  const value = str(challenge, "challenge");
  if (!(await ctx.store.take(`CHALLENGE#${value}`, "-"))) {
    throw new ApiError("invalid_proof", "unknown or used challenge");
  }
  return value;
}

export async function profileOf({ ctx }: Call, accountId: string): Promise<Profile> {
  const profile = await ctx.store.get<Profile>(keys.device(accountId), "PROFILE");
  if (!profile) throw new ApiError("invalid_proof", "unknown account");
  return profile;
}

/** 本文の署名を確かめ、カウンターを進める */
export async function verifyProof(call: Call, accountId: string, body: Json): Promise<Profile> {
  const profile = await profileOf(call, accountId);
  await consumeChallenge(call, body.challenge);
  const verifier = call.ctx.verifiers.find((v) => v.provider === profile.provider);
  if (!verifier) throw new ApiError("invalid_proof", "unsupported provider");
  const assertion = Buffer.from(str(call.headers["x-integrity-proof"], "proof", 4000), "base64");
  const { counter } = await verifier.verifyAssertion({ assertion, body: call.body, publicKey: profile.publicKey });
  const updated = { ...profile, counter, appVersion: call.headers["x-app-version"] ?? profile.appVersion };
  if (!(await call.ctx.store.put(updated, { lessThan: { field: "counter", value: counter } }))) {
    throw new ApiError("invalid_proof", "replayed counter");
  }
  return updated;
}

export async function registerDevice(call: Call) {
  const { ctx } = call;
  const body = parseJson(call.body);
  const verifier = ctx.verifiers.find((v) => v.provider === body.provider);
  if (!verifier) throw new ApiError("invalid_proof", "unsupported provider");
  const challenge = await consumeChallenge(call, body.challenge);
  const keyId = str(body.keyId, "keyId", 100);
  const { publicKey } = await verifier.verifyAttestation({
    keyId,
    attestation: Buffer.from(str(body.attestation, "attestation", 20_000), "base64"),
    clientDataHash: sha256(challenge),
  });

  const recovery = body.recovery as Json | undefined;
  let previous: Profile | undefined;
  if (recovery) {
    previous = await ctx.store.get<Profile>(keys.device(id(recovery.accountId, "accountId")), "PROFILE");
    const given = sha256(str(recovery.secret, "secret"));
    if (!previous || !timingSafeEqual(given, Buffer.from(previous.secretHash, "hex"))) {
      // 退会などでアカウントがない。アプリはこれを見て新しく登録する
      throw new ApiError("recovery_failed");
    }
  }

  // 同じアカウントに鍵を足すだけのときは、再登録とは扱わない
  let reRegisteredOn = previous?.reRegisteredOn ?? null;
  // staging のシミュレータは DeviceCheck のトークンを作れないので、開発用の認証でトークンがなければ確かめない
  const unsupported = verifier.provider === "dev" && ctx.allowSimulatedLocation && body.deviceToken === undefined;
  if (ctx.devices && !unsupported) {
    const token = str(body.deviceToken, "deviceToken", 8000);
    const { wasRegistered } = await ctx.devices.markRegistered(token);
    if (!previous && wasRegistered) reRegisteredOn = jstDate(ctx.now());
  }

  const accountId = previous ? (recovery!.accountId as string) : newId();
  // 引き継ぎの値は変えない。端末間の同期が遅れても、どの端末からも同じ値で戻れるようにする
  const recoverySecret = previous ? (recovery!.secret as string) : randomBytes(32).toString("base64url");
  if (!(await ctx.store.put({ pk: `KEY#${keyId}`, sk: "-", accountId }, { notExists: true }))) {
    throw new ApiError("invalid_proof", "key already registered");
  }
  const profile: Profile = {
    pk: keys.device(accountId),
    sk: "PROFILE",
    provider: verifier.provider,
    platform: verifier.platform,
    publicKey,
    keyId,
    counter: 0,
    secretHash: sha256(recoverySecret).toString("hex"),
    displayName: previous?.displayName ?? null,
    restricted: previous?.restricted ?? false,
    reRegisteredOn,
    appVersion: call.headers["x-app-version"] ?? "",
  };
  await ctx.store.put(profile);
  if (previous) await ctx.store.delete(`KEY#${previous.keyId}`, "-");
  return ok({ accountId, recoverySecret });
}

export async function createSession(call: Call) {
  const body = parseJson(call.body);
  const accountId = id(body.accountId, "accountId");
  await verifyProof(call, accountId, body);
  const expiresAt = jstDayEnd(jstDate(call.ctx.now()));
  return ok({
    token: signToken(accountId, expiresAt, call.ctx.tokenSecret),
    expiresAt: new Date(expiresAt).toISOString(),
    submitToken: signToken(accountId, call.ctx.now() + SUBMIT_TOKEN_MS, submitSecret(call.ctx.tokenSecret)),
  });
}
