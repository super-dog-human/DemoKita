// https://developer.apple.com/documentation/devicecheck/accessing-and-modifying-per-device-data
import { createPrivateKey, randomUUID, sign } from "node:crypto";
import { ApiError } from "../errors.ts";
import type { DeviceRegistry } from "./types.ts";

export interface DeviceCheckOptions {
  /** .p8 の中身 */
  privateKey: string;
  keyId: string;
  teamId: string;
  environment: "development" | "production";
  fetch?: typeof fetch;
  now?: () => number;
}

export function deviceCheckRegistry(options: DeviceCheckOptions): DeviceRegistry {
  const { keyId, teamId, environment, fetch: request = fetch, now = Date.now } = options;
  const host = environment === "production" ? "api.devicecheck.apple.com" : "api.development.devicecheck.apple.com";
  const key = createPrivateKey(options.privateKey);
  const base64url = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");

  const call = async (path: string, body: object) => {
    const head = `${base64url({ alg: "ES256", kid: keyId })}.${base64url({ iss: teamId, iat: Math.floor(now() / 1000) })}`;
    const signature = sign("sha256", Buffer.from(head), { key, dsaEncoding: "ieee-p1363" }).toString("base64url");
    const response = await request(`https://${host}/v1/${path}`, {
      method: "POST",
      headers: { authorization: `Bearer ${head}.${signature}` },
      body: JSON.stringify({ ...body, transaction_id: randomUUID(), timestamp: now() }),
      signal: AbortSignal.timeout(5000),
    });
    const text = await response.text();
    if (response.status === 400) throw new ApiError("invalid_proof", `device token rejected: ${text.slice(0, 100)}`);
    if (!response.ok) throw new Error(`DeviceCheck ${path}: ${response.status} ${text}`);
    return text;
  };

  return {
    async validate(deviceToken) {
      await call("validate_device_token", { device_token: deviceToken });
    },

    async markRegistered(deviceToken) {
      const text = await call("query_two_bits", { device_token: deviceToken });
      // 一度も書いていない端末は、JSON ではなく "Failed to find bit state" などの文字列が返る
      const wasRegistered = text.startsWith("{") && JSON.parse(text).bit0 === true;
      if (!wasRegistered) await call("update_two_bits", { device_token: deviceToken, bit0: true, bit1: false });
      return { wasRegistered };
    },
  };
}
