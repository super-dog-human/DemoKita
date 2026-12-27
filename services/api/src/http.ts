import { randomUUID } from "node:crypto";
import type { Context } from "./context.ts";
import { ApiError } from "./errors.ts";
import { readToken } from "./token.ts";

export interface Request {
  method: string;
  path: string;
  query: Record<string, string | undefined>;
  /** 名前は小文字 */
  headers: Record<string, string | undefined>;
  body: Buffer;
}

export interface Response {
  status: number;
  body?: unknown;
  headers?: Record<string, string>;
}

export interface Call extends Request {
  ctx: Context;
  params: Record<string, string>;
}

export const ok = (body: unknown, status = 200): Response => ({ status, body });
export const noContent = (status = 204): Response => ({ status });
export const newId = (): string => randomUUID().replaceAll("-", "");

export function accountId({ ctx, headers }: Call): string {
  const token = headers.authorization?.replace(/^Bearer /, "");
  const id = token && readToken(token, ctx.tokenSecret, ctx.now());
  if (!id) throw new ApiError("invalid_proof", "missing or expired token");
  return id;
}
