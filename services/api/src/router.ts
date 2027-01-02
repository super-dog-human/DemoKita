import type { Context } from "./context.ts";
import { ApiError } from "./errors.ts";
import { createChallenge, createSession, registerDevice } from "./handlers/auth.ts";
import { reportDemo } from "./handlers/demo-reports.ts";
import { checkIn, heatmap, leave, listDemos, ping } from "./handlers/demos.ts";
import { deleteAccount, getProfile, listHistory, updateProfile } from "./handlers/me.ts";
import { blockAuthor, deleteMessage, likeMessage, listMessages, postMessage, reportMessage, timeline, unblockAll, unlikeMessage } from "./handlers/messages.ts";
import { publicCount, publicDemos, publicHeatmap } from "./handlers/public.ts";
import { correctDemo, submitDemo } from "./handlers/submissions.ts";
import { accountId, type Call, type Request, type Response } from "./http.ts";

type Handler = (call: Call) => Promise<Response>;

const authenticated = (handler: Handler): Handler => async (call) => {
  accountId(call);
  return handler(call);
};

const routes: [string, string, Handler][] = [
  ["POST", "/challenge", createChallenge],
  ["POST", "/devices", registerDevice],
  ["POST", "/sessions", createSession],
  ["GET", "/demos", authenticated(listDemos)],
  ["POST", "/demos/{demoId}/checkin", checkIn],
  ["POST", "/demos/{demoId}/leave", leave],
  ["POST", "/demos/{demoId}/ping", ping],
  ["GET", "/demos/{demoId}/heatmap", authenticated(heatmap)],
  ["GET", "/demos/{demoId}/messages", listMessages],
  ["GET", "/demos/{demoId}/timeline", timeline],
  ["POST", "/demos/{demoId}/messages", postMessage],
  ["DELETE", "/demos/{demoId}/messages/{messageId}", deleteMessage],
  ["PUT", "/demos/{demoId}/messages/{messageId}/like", likeMessage],
  ["DELETE", "/demos/{demoId}/messages/{messageId}/like", unlikeMessage],
  ["POST", "/reports", reportMessage],
  ["POST", "/submissions", submitDemo],
  ["POST", "/demos/{demoId}/corrections", correctDemo],
  ["POST", "/demos/{demoId}/reports", reportDemo],
  ["POST", "/blocks", blockAuthor],
  ["DELETE", "/blocks", unblockAll],
  ["GET", "/me", getProfile],
  ["PATCH", "/me", updateProfile],
  ["DELETE", "/me", deleteAccount],
  ["GET", "/me/history", listHistory],
  ["GET", "/public/demos", publicDemos],
  ["GET", "/public/demos/{demoId}/count", publicCount],
  ["GET", "/public/demos/{demoId}/heatmap", publicHeatmap],
];

const compiled = routes.map(([method, path, handler]) => ({
  method,
  pattern: new RegExp(`^/v1${path.replace(/\{(\w+)\}/g, "(?<$1>[A-Za-z0-9_-]{1,64})")}$`),
  handler,
}));

const older = (version: string, minimum: string) =>
  version.localeCompare(minimum, undefined, { numeric: true }) < 0;

export async function handle(ctx: Context, request: Request): Promise<Response> {
  try {
    const { minAppVersion } = ctx;
    if (minAppVersion && !request.path.startsWith("/v1/public/")) {
      if (older(request.headers["x-app-version"] ?? "0", minAppVersion)) throw new ApiError("upgrade_required");
    }
    if (request.body.length > 32_768) throw new ApiError("invalid_request", "body too large");
    for (const route of compiled) {
      const match = route.method === request.method && route.pattern.exec(request.path);
      if (match) return await route.handler({ ...request, ctx, params: { ...match.groups } });
    }
    throw new ApiError("not_found", "no such endpoint");
  } catch (e) {
    if (e instanceof ApiError) return { status: e.status, body: { code: e.code, message: e.message } };
    // 位置や本文は記録しない
    console.error("unhandled", request.method, request.path, e);
    return { status: 500, body: { code: "internal", message: "internal error" } };
  }
}
