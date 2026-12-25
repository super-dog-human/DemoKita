// Apple の手順に沿った App Attest の検証
// https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server
import { createHash, createPublicKey, verify, X509Certificate } from "node:crypto";
import { decode, decodeMultiple } from "cbor-x";
import { ApiError } from "../errors.ts";
import type { Verifier } from "./types.ts";

export const APPLE_APP_ATTEST_ROOT = `-----BEGIN CERTIFICATE-----
MIICITCCAaegAwIBAgIQC/O+DvHN0uD7jG5yH2IXmDAKBggqhkjOPQQDAzBSMSYw
JAYDVQQDDB1BcHBsZSBBcHAgQXR0ZXN0YXRpb24gUm9vdCBDQTETMBEGA1UECgwK
QXBwbGUgSW5jLjETMBEGA1UECAwKQ2FsaWZvcm5pYTAeFw0yMDAzMTgxODMyNTNa
Fw00NTAzMTUwMDAwMDBaMFIxJjAkBgNVBAMMHUFwcGxlIEFwcCBBdHRlc3RhdGlv
biBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJbmMuMRMwEQYDVQQIDApDYWxpZm9y
bmlhMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAERTHhmLW07ATaFQIEVwTtT4dyctdh
NbJhFs/Ii2FdCgAHGbpphY3+d8qjuDngIN3WVhQUBHAoMeQ/cLiP1sOUtgjqK9au
Yen1mMEvRq9Sk3Jm5X8U62H+xTD3FE9TgS41o0IwQDAPBgNVHRMBAf8EBTADAQH/
MB0GA1UdDgQWBBSskRBTM72+aEH/pwyp5frq5eWKoTAOBgNVHQ8BAf8EBAMCAQYw
CgYIKoZIzj0EAwMDaAAwZQIwQgFGnByvsiVbpTKwSga0kP0e8EeDS4+sQmTvb7vn
53O5+FRXgeLhpJ06ysC5PrOyAjEAp5U4xDgEgllF7En3VcE3iexZZtKeYnpqtijV
oyFraWVIyd/dganmrduC1bmTBGwD
-----END CERTIFICATE-----`;

const sha256 = (...parts: (Buffer | string)[]) => {
  const hash = createHash("sha256");
  for (const p of parts) hash.update(p);
  return hash.digest();
};

// OID 1.2.840.113635.100.8.2 の DER 表現
const NONCE_OID = Buffer.from("06092a864886f763640802", "hex");

/** 証明書の拡張から 32 バイトの nonce を取り出す */
function certificateNonce(der: Buffer): Buffer | undefined {
  const at = der.indexOf(NONCE_OID);
  if (at < 0) return undefined;
  // 拡張の中身は SEQUENCE { [1] { OCTET STRING (32) } }
  const marker = der.indexOf(Buffer.from([0x04, 0x20]), at + NONCE_OID.length);
  if (marker < 0 || marker - at > NONCE_OID.length + 10) return undefined;
  return der.subarray(marker + 2, marker + 34);
}

/** P-256 の公開鍵を X9.62 の非圧縮形式（65 バイト）にする */
function uncompressedPoint(cert: X509Certificate): Buffer {
  const jwk = cert.publicKey.export({ format: "jwk" });
  return Buffer.concat([Buffer.from([4]), Buffer.from(jwk.x!, "base64url"), Buffer.from(jwk.y!, "base64url")]);
}

export interface AppAttestOptions {
  /** 「チーム ID.バンドル ID」 */
  appId: string;
  environment: "development" | "production";
  rootPem?: string;
  now?: () => number;
}

const fail = (reason: string): never => {
  throw new ApiError("invalid_proof", reason);
};

export function appAttestVerifier(options: AppAttestOptions): Verifier {
  const { appId, environment, rootPem = APPLE_APP_ATTEST_ROOT, now = Date.now } = options;
  const rpIdHash = sha256(appId);
  const aaguid = Buffer.alloc(16);
  aaguid.write(environment === "production" ? "appattest" : "appattestdevelop");
  // 開発ビルドは 3、TestFlight は 2、App Store は 4
  const categories = environment === "production" ? [2, 4] : [3];

  return {
    provider: "appattest",
    platform: "ios",

    async verifyAttestation({ keyId, attestation, clientDataHash }) {
      let object: { fmt: string; attStmt: { x5c: Buffer[] }; authData: Buffer };
      try {
        object = decode(attestation);
      } catch {
        return fail("malformed attestation");
      }
      if (object.fmt !== "apple-appattest" || object.attStmt?.x5c?.length !== 2) fail("unexpected format");

      const root = new X509Certificate(rootPem);
      const [leaf, intermediate] = object.attStmt.x5c.map((der) => new X509Certificate(der));
      const time = now();
      for (const [cert, issuer] of [[leaf, intermediate], [intermediate, root]]) {
        if (!cert.checkIssued(issuer) || !cert.verify(issuer.publicKey)) fail("untrusted certificate chain");
        if (time < Date.parse(cert.validFrom) || time > Date.parse(cert.validTo)) fail("certificate expired");
      }
      if (!intermediate.ca) fail("intermediate is not a CA");

      const authData = Buffer.from(object.authData);
      const nonce = sha256(authData, clientDataHash);
      if (!certificateNonce(leaf.raw)?.equals(nonce)) fail("nonce mismatch");

      const key = Buffer.from(keyId, "base64");
      if (!sha256(uncompressedPoint(leaf)).equals(key)) fail("key id mismatch");
      if (!authData.subarray(0, 32).equals(rpIdHash)) fail("app id mismatch");
      if (authData.readUInt32BE(33) !== 0) fail("counter must be zero");
      if (!authData.subarray(37, 53).equals(aaguid)) fail("environment mismatch");
      const idLength = authData.readUInt16BE(53);
      if (!authData.subarray(55, 55 + idLength).equals(key)) fail("credential id mismatch");

      // 公開鍵（COSE）の後ろに拡張が続く。古い OS にはない
      const rest: unknown[] = [];
      decodeMultiple(authData.subarray(55 + idLength), (value) => void rest.push(value));
      const extensions = rest[1] as Record<string, unknown> | undefined;
      const raw = extensions?.apple_validation_category_01;
      if (raw !== undefined) {
        const category = typeof raw === "number" ? raw : Buffer.from(raw as Uint8Array).readUInt32LE(0);
        if (!categories.includes(category)) fail("distribution category not allowed");
      }

      return { publicKey: leaf.publicKey.export({ type: "spki", format: "pem" }).toString() };
    },

    async verifyAssertion({ assertion, body, publicKey }) {
      let object: { signature: Buffer; authenticatorData: Buffer };
      try {
        object = decode(assertion);
      } catch {
        return fail("malformed assertion");
      }
      if (!object.signature || !object.authenticatorData) fail("malformed assertion");
      const authData = Buffer.from(object.authenticatorData);
      const nonce = sha256(authData, sha256(body));
      if (!verify("sha256", nonce, createPublicKey(publicKey), object.signature)) fail("bad signature");
      if (!authData.subarray(0, 32).equals(rpIdHash)) fail("app id mismatch");
      return { counter: authData.readUInt32BE(33) };
    },
  };
}
