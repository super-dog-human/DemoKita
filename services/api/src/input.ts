import { ApiError } from "./errors.ts";

export type Json = Record<string, unknown>;

export const invalid = (message: string): never => {
  throw new ApiError("invalid_request", message);
};

export function parseJson(body: Buffer): Json {
  try {
    const value = JSON.parse(body.toString("utf8"));
    if (value && typeof value === "object" && !Array.isArray(value)) return value;
  } catch {
    // 下でまとめて扱う
  }
  return invalid("body must be a JSON object");
}

export function str(value: unknown, name: string, max = 200): string {
  return typeof value === "string" && value.length > 0 && value.length <= max ? value : invalid(`invalid ${name}`);
}

export const id = (value: unknown, name: string): string =>
  /^[A-Za-z0-9_-]{1,64}$/.test(str(value, name, 64)) ? (value as string) : invalid(`invalid ${name}`);

export interface Location {
  latitude: number;
  longitude: number;
  horizontalAccuracy: number;
  capturedAt: number;
  simulated: boolean;
  externalAccessory: boolean;
}

export function location(value: unknown): Location {
  const v = (value ?? {}) as Json;
  const num = (x: unknown, min: number, max: number) =>
    typeof x === "number" && x >= min && x <= max ? x : invalid("invalid location");
  const bool = (x: unknown) => (typeof x === "boolean" ? x : invalid("invalid location"));
  const capturedAt = Date.parse(String(v.capturedAt));
  if (Number.isNaN(capturedAt)) invalid("invalid capturedAt");
  return {
    latitude: num(v.latitude, -90, 90),
    longitude: num(v.longitude, -180, 180),
    horizontalAccuracy: num(v.horizontalAccuracy, 0, 1e7),
    capturedAt,
    simulated: bool(v.simulated),
    externalAccessory: bool(v.externalAccessory),
  };
}
