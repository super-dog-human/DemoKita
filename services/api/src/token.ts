import { createHmac, timingSafeEqual } from "node:crypto";

export function signToken(accountId: string, expiresAtMs: number, secret: string): string {
  const payload = Buffer.from(JSON.stringify({ sub: accountId, exp: Math.floor(expiresAtMs / 1000) })).toString("base64url");
  return `${payload}.${createHmac("sha256", secret).update(payload).digest("base64url")}`;
}

export function readToken(token: string, secret: string, nowMs: number): string | undefined {
  const [payload, signature] = token.split(".");
  if (!payload || !signature) return undefined;
  const expected = createHmac("sha256", secret).update(payload).digest();
  const actual = Buffer.from(signature, "base64url");
  if (actual.length !== expected.length || !timingSafeEqual(actual, expected)) return undefined;
  const { sub, exp } = JSON.parse(Buffer.from(payload, "base64url").toString());
  return exp * 1000 > nowMs ? sub : undefined;
}
