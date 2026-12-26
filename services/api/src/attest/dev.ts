// 開発専用。App Attest が使えない環境（無料の開発者アカウント、シミュレータ）向けに、
// 端末内の P-256 鍵の署名だけを確かめる。端末やアプリが本物かは一切確かめない。
// 使うのは、ローカル開発サーバーと、合言葉で守った staging だけ（environment.ts）。
import { createHash, createPublicKey, verify } from "node:crypto";
import { ApiError } from "../errors.ts";
import type { Verifier } from "./types.ts";

export function devVerifier(): Verifier {
  return {
    provider: "dev",
    platform: "ios",

    // attestation は X9.63 形式（65 バイト）の公開鍵そのもの
    async verifyAttestation({ keyId, attestation }) {
      if (attestation.length !== 65 || attestation[0] !== 4) throw new ApiError("invalid_proof", "bad dev key");
      if (createHash("sha256").update(attestation).digest("base64") !== keyId) {
        throw new ApiError("invalid_proof", "key id mismatch");
      }
      const key = createPublicKey({
        format: "jwk",
        key: {
          kty: "EC",
          crv: "P-256",
          x: attestation.subarray(1, 33).toString("base64url"),
          y: attestation.subarray(33).toString("base64url"),
        },
      });
      return { publicKey: key.export({ type: "spki", format: "pem" }).toString() };
    },

    // assertion は 4 バイトのカウンター + DER の署名（カウンターと本文に対するもの）
    async verifyAssertion({ assertion, body, publicKey }) {
      const counter = assertion.subarray(0, 4);
      if (!verify("sha256", Buffer.concat([counter, body]), createPublicKey(publicKey), assertion.subarray(4))) {
        throw new ApiError("invalid_proof", "bad signature");
      }
      return { counter: counter.readUInt32BE(0) };
    },
  };
}
