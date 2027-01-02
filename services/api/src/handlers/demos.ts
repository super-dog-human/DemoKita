import { ApiError, type ErrorCode } from "../errors.ts";
import { cellCenter, distanceMeters } from "../geo.ts";
import { accountId, type Call, newId, ok } from "../http.ts";
import { invalid, type Location, location, parseJson } from "../input.ts";
import { type Demo, demosBetween, findDemo, type History, isEventDay, keys, type Profile, visibleTo, MAX_DEMO_DAYS } from "../model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "../time.ts";
import { verifyProof } from "./auth.ts";

export const MAX_ACCURACY_M = 100;
const MAX_LOCATION_AGE_MS = 30_000;
/** 端末の時計が進んでいる場合の許容幅 */
const MAX_CLOCK_SKEW_MS = 30_000;
const PRESENCE_SECONDS = 10 * 60;
const CHECKIN_DAYS = 30;

const DATE = /^\d{4}-\d{2}-\d{2}$/;

export async function listDemos({ ctx, query, headers }: Call) {
  const { from, to } = query;
  if (!from || !to || !DATE.test(from) || !DATE.test(to)) invalid("from and to are required");
  if (Date.parse(to!) - Date.parse(from!) > 92 * DAY_MS) invalid("range too long");
  const demos = await demosBetween(ctx.store, from!, to!);
  return ok({ demos: demos.filter((d) => visibleTo(d, headers["x-app-version"])) });
}

/** 参加認証と投稿で、位置を受け付けない理由。受け付けるなら undefined */
export function rejection(call: Call, demo: Demo, at: Location): ErrorCode | undefined {
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) return "not_event_day";
  if (!call.ctx.allowSimulatedLocation && (at.simulated || at.externalAccessory)) return "simulated_location";
  const age = now - at.capturedAt;
  if (age > MAX_LOCATION_AGE_MS || age < -MAX_CLOCK_SKEW_MS) return "stale_location";
  if (at.horizontalAccuracy > MAX_ACCURACY_M) return "low_accuracy";
  if (distanceMeters(at, demo.startPoint) > demo.radiusMeters) return "outside_area";
  return undefined;
}

const participation = (h: History) => ({ demoId: h.demoId, title: h.title, joinedAt: h.joinedAt, ...(h.leftAt && { leftAt: h.leftAt }) });

/** 参加の応答。counted は、この操作で参加人数が増えるか（参加済み、参加し直し、当日の再登録は増えない） */
const checkedIn = (h: History, counted: boolean) => ok({ ...participation(h), counted });

/** 参加を終えた、または再び参加した記録。同じ 5 分枠で繰り返した場合は、最後の状態が残る */
function statusItem(demo: Demo, type: "leave" | "rejoin", participantId: string, at: string) {
  return {
    pk: keys.demo(demo.id),
    sk: `STATUS#${at}#${participantId}`,
    type,
    participantId,
    at,
    expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + CHECKIN_DAYS * DAY_MS),
  };
}

/** 証跡には「受け付けなかった件数と理由」を残す。座標は残さない */
const countRejection = (call: Call, demoId: string, reason: ErrorCode) =>
  call.ctx.store.increment(keys.demo(demoId), "REJECTED", reason);

export async function checkIn(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const body = parseJson(call.body);
  if (body.demoId !== demo.id) invalid("demoId mismatch");
  if (!visibleTo(demo, call.headers["x-app-version"])) throw new ApiError("not_found", "demo not found");
  const at = location(body.location);

  let profile: Profile;
  try {
    profile = await verifyProof(call, account, body);
  } catch (e) {
    if (e instanceof ApiError && e.code === "invalid_proof") await countRejection(call, demo.id, e.code);
    throw e;
  }

  const { store } = call.ctx;
  const existing = await store.get<History>(keys.device(account), `HISTORY#${demo.id}`);
  if (existing && !existing.leftAt) return checkedIn(existing, false);

  const reason = rejection(call, demo, at);
  if (reason) {
    await countRejection(call, demo.id, reason);
    throw new ApiError(reason);
  }

  const now = call.ctx.now();
  if (existing) {
    // 再び参加する。人数は増やさない
    const { leftAt: _, ...history } = existing;
    await store.transact([
      { item: history },
      { item: statusItem(demo, "rejoin", existing.participantId, slotOf(now)) },
    ]);
    await endOthers(call, account, demo.id, now);
    return checkedIn(history as History, false);
  }
  const joinedAt = slotOf(now);
  const reRegistered = profile.reRegisteredOn === jstDate(now);
  const participantId = newId();
  const endOfDemo = jstDayEnd(jstDate(Date.parse(demo.endAt)));
  // 同じ 5 分の枠の中でも参加した順に並ぶようにする
  const memberKey = `MEMBER#${joinedAt}#${now}-${newId()}`;
  const history: History = {
    pk: keys.device(account),
    sk: `HISTORY#${demo.id}`,
    participantId,
    memberKey,
    demoId: demo.id,
    title: demo.title,
    joinedAt,
    joinedMs: now,
  };
  const pk = keys.demo(demo.id);
  const written = await store.transact([
    { item: history, condition: { notExists: true } },
    {
      item: {
        pk,
        sk: memberKey,
        displayName: profile.displayName,
        restricted: profile.restricted,
        reRegistered,
        joinedAt,
        expiresAt: epochSeconds(endOfDemo + DAY_MS),
      },
    },
    {
      // 認証ログの元。アカウントと結び付く値は入れない
      item: {
        pk,
        sk: `CHECKIN#${joinedAt}#${participantId}`,
        participantId,
        joinedAt,
        cell: cellCenter(at),
        distanceBand: Math.ceil(distanceMeters(at, demo.startPoint) / 100) * 100,
        accuracyBand: Math.max(10, Math.ceil(at.horizontalAccuracy / 10) * 10),
        platform: profile.platform,
        provider: profile.provider,
        reRegistered,
        appVersion: profile.appVersion,
        duringEvent: now >= Date.parse(demo.startAt) && now <= Date.parse(demo.endAt),
        expiresAt: epochSeconds(endOfDemo + CHECKIN_DAYS * DAY_MS),
      },
    },
  ]);
  if (written) {
    await endOthers(call, account, demo.id, now);
    return checkedIn(history, !reRegistered);
  }
  const first = await store.get<History>(keys.device(account), `HISTORY#${demo.id}`);
  if (!first) throw new Error("check-in transaction failed");
  return checkedIn(first, false);
}

export async function joined(call: Call, account: string, demoId: string): Promise<History> {
  const history = await call.ctx.store.get<History>(keys.device(account), `HISTORY#${demoId}`);
  if (!history) throw new ApiError("not_joined");
  return history;
}

/** 参加中でなければ使えない操作向け */
export async function active(call: Call, account: string, demoId: string): Promise<History> {
  const history = await joined(call, account, demoId);
  if (history.leftAt) throw new ApiError("not_joined");
  return history;
}

/** 参加を終わる。参加の記録と人数は残る */
export async function leave(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId, true);
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) throw new ApiError("not_event_day");
  const history = await joined(call, account, demo.id);
  if (history.leftAt) return ok(participation(history));
  return ok(participation(await end(call, demo, history, now)));
}

async function end(call: Call, demo: Demo, history: History, now: number): Promise<History> {
  const left: History = { ...history, leftAt: slotOf(now) };
  await call.ctx.store.transact([
    { item: left },
    { item: statusItem(demo, "leave", history.participantId, left.leftAt!) },
  ]);
  await call.ctx.store.delete(keys.demo(demo.id), `PRESENCE#${history.participantId}`);
  return left;
}

/** 参加中にできるのは 1 つだけ。別のデモに参加したら、開催中のほかの参加は終える */
async function endOthers(call: Call, account: string, demoId: string, now: number) {
  for (const history of await call.ctx.store.query<History>(keys.device(account), { prefix: "HISTORY#" })) {
    // 開催期間の上限より前の参加は、もう終わったデモなので調べない
    if (history.demoId === demoId || history.leftAt || now - history.joinedMs > MAX_DEMO_DAYS * DAY_MS) continue;
    const other = await findDemo(call.ctx.store, history.demoId, true);
    if (isEventDay(other, now)) await end(call, other, history, now);
  }
}

/** 開催日のデモの人数の分布と参加人数。参加していなくても見られる */
export async function heatmap(call: Call) {
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const snapshot = isEventDay(demo, call.ctx.now()) ? await call.ctx.store.get(keys.demo(demo.id), "SNAPSHOT") : undefined;
  return ok({ cells: snapshot?.cells ?? [], total: snapshot?.total ?? 0 });
}

export async function ping(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const history = await active(call, account, demo.id);
  const at = location(parseJson(call.body).location);
  const now = call.ctx.now();

  const trusted = call.ctx.allowSimulatedLocation || (!at.simulated && !at.externalAccessory);
  if (isEventDay(demo, now) && trusted && at.horizontalAccuracy <= MAX_ACCURACY_M
      // 会場を離れた後の移動は記録しない
      && distanceMeters(at, demo.startPoint) <= demo.radiusMeters) {
    await call.ctx.store.put({
      pk: keys.demo(demo.id),
      sk: `PRESENCE#${history.participantId}`,
      cell: cellCenter(at),
      expiresAt: epochSeconds(now) + PRESENCE_SECONDS,
    });
  }
  const snapshot = await call.ctx.store.get(keys.demo(demo.id), "SNAPSHOT");
  return ok({
    generatedAt: snapshot?.generatedAt ?? new Date(now).toISOString(),
    total: snapshot?.total ?? 0,
    cells: snapshot?.cells ?? [],
  });
}
