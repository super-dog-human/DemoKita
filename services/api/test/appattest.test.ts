import assert from "node:assert/strict";
import { test } from "node:test";
import { readFileSync } from "node:fs";
import { appAttestVerifier } from "../src/attest/appattest.ts";

// Apple が公開している検証用サンプル
// https://developer.apple.com/documentation/devicecheck/attestation-object-validation-guide
const sample = JSON.parse(readFileSync(new URL("./fixtures/apple-sample.json", import.meta.url), "utf8"));
const input = {
  keyId: sample.keyId,
  // このサンプルは challenge をハッシュせずに渡して作られている
  clientDataHash: Buffer.from(sample.challenge),
  attestation: Buffer.from(sample.attestation, "base64"),
};
const options = {
  appId: `${sample.teamId}.${sample.bundleId}`,
  environment: "production" as const,
  now: () => Date.parse("2026-04-21T00:00:00Z"),
};

// サンプルは OS の実行ファイル（カテゴリ 1）なので、配布カテゴリの確認で弾かれるのが正しい
test("Apple のサンプルは配布カテゴリ以外の検証をすべて通る", async () => {
  await assert.rejects(appAttestVerifier(options).verifyAttestation(input), /distribution category/);
});

for (const [name, patch, reason] of [
  ["別のアプリ ID", { options: { appId: "1234567890.com.example.other" } }, /app id/],
  ["別の challenge", { input: { clientDataHash: Buffer.from("other") } }, /nonce/],
  ["別の鍵 ID", { input: { keyId: Buffer.alloc(32).toString("base64") } }, /key id/],
  ["期限切れ", { options: { now: () => Date.parse("2027-01-01T00:00:00Z") } }, /expired/],
  ["開発環境の設定", { options: { environment: "development" as const } }, /environment/],
] as const) {
  test(`拒否する: ${name}`, async () => {
    const verifier = appAttestVerifier({ ...options, ...("options" in patch ? patch.options : {}) });
    await assert.rejects(
      verifier.verifyAttestation({ ...input, ...("input" in patch ? patch.input : {}) }),
      reason,
    );
  });
}
