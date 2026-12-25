import { ApiError, type ErrorCode } from "../errors.ts";
import { cellCenter, distanceMeters } from "../geo.ts";
import { accountId, type Call, newId, noContent, ok } from "../http.ts";
import { id, invalid, type Location, location, parseJson } from "../input.ts";
import { type Demo, demosBetween, findDemo, type History, isEventDay, keys, type Profile } from "../model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "../time.ts";
import { verifyProof } from "./auth.ts";

export const MAX_ACCURACY_M = 100;
const MAX_LOCATION_AGE_MS = 30_000;
/** 端末の時計が進んでいる場合の許容幅 */
const MAX_CLOCK_SKEW_MS = 30_000;
const PRESENCE_SECONDS = 10 * 60;
const CHECKIN_DAYS = 30;

const DATE = /^\d{4}-\d{2}-\d{2}$/;

export async function listDemos({ ctx, query }: Call) {
  const { from, to } = query;
  if (!from || !to || !DATE.test(from) || !DATE.test(to)) invalid("from and to are required");
  if (Date.parse(to!) - Date.parse(from!) > 92 * DAY_MS) invalid("range too long");
  return ok({ demos: await demosBetween(ctx.store, from!, to!) });
}

/** 参加認証を受け付けない理由。受け付けるなら undefined */
function rejection(call: Call, demo: Demo, at: Location): ErrorCode | undefined {
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) return "not_event_day";
  if (!call.ctx.allowSimulatedLocation && (at.simulated || at.externalAccessory)) return "simulated_location";
  const age = now - at.capturedAt;
  if (age > MAX_LOCATION_AGE_MS || age < -MAX_CLOCK_SKEW_MS) return "stale_location";
  if (at.horizontalAccuracy > MAX_ACCURACY_M) return "low_accuracy";
  if (distanceMeters(at, demo.startPoint) > demo.radiusMeters) return "outside_area";
  return undefined;
}

const participation = (h: History) => ({ demoId: h.demoId, title: h.title, joinedAt: h.joinedAt });

/** 証跡には「受け付けなかった件数と理由」を残す。座標は残さない */
const countRejection = (call: Call, demoId: string, reason: ErrorCode) =>
  call.ctx.store.increment(keys.demo(demoId), "REJECTED", reason);

export async function checkIn(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const body = parseJson(call.body);
  if (body.demoId !== demo.id) invalid("demoId mismatch");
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
  if (existing) return ok(participation(existing));

  const reason = rejection(call, demo, at);
  if (reason) {
    await countRejection(call, demo.id, reason);
    throw new ApiError(reason);
  }

  const now = call.ctx.now();
  const joinedAt = slotOf(now);
  const participantId = newId();
  const endOfDemo = jstDayEnd(jstDate(Date.parse(demo.endAt)));
  // この参加を含めた、参加認証したデモの数
  const demoCount = (await store.query(keys.device(account), { prefix: "HISTORY#" })).length + 1;
  const history: History = {
    pk: keys.device(account),
    sk: `HISTORY#${demo.id}`,
    participantId,
    demoId: demo.id,
    title: demo.title,
    joinedAt,
  };
  const pk = keys.demo(demo.id);
  const written = await store.transact([
    { item: history, condition: { notExists: true } },
    {
      item: {
        pk,
        sk: `MEMBER#${participantId}`,
        displayName: profile.displayName,
        demoCount,
        hideDemoCount: profile.hideDemoCount,
        restricted: profile.restricted,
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
        reRegistered: profile.reRegistered,
        appVersion: profile.appVersion,
        duringEvent: now >= Date.parse(demo.startAt) && now <= Date.parse(demo.endAt),
        expiresAt: epochSeconds(endOfDemo + CHECKIN_DAYS * DAY_MS),
      },
    },
  ]);
  if (written) return ok(participation(history));
  const first = await store.get<History>(keys.device(account), `HISTORY#${demo.id}`);
  if (!first) throw new Error("check-in transaction failed");
  return ok(participation(first));
}

export async function joined(call: Call, account: string, demoId: string): Promise<History> {
  const history = await call.ctx.store.get<History>(keys.device(account), `HISTORY#${demoId}`);
  if (!history) throw new ApiError("not_joined");
  return history;
}

/** 開催日のうちは取り消せる。認証ログは消せないので、取り消したことを書き足す */
export async function cancelCheckIn(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const now = call.ctx.now();
  if (!isEventDay(demo, now)) throw new ApiError("not_event_day");
  const { participantId } = await joined(call, account, demo.id);
  const { store } = call.ctx;
  const cancelledAt = slotOf(now);
  const pk = keys.demo(demo.id);
  await store.transact([
    // 表示名の変更、制限、退会が、取り消した参加の投稿にも効くように残す
    { item: { pk: keys.device(account), sk: `CANCELLED#${demo.id}#${participantId}`, demoId: demo.id, participantId } },
    {
      item: {
        pk,
        sk: `CANCEL#${cancelledAt}#${participantId}`,
        participantId,
        cancelledAt,
        expiresAt: epochSeconds(jstDayEnd(jstDate(Date.parse(demo.endAt))) + CHECKIN_DAYS * DAY_MS),
      },
    },
  ]);
  await store.delete(pk, `MEMBER#${participantId}`);
  await store.delete(pk, `PRESENCE#${participantId}`);
  // 最後に消す。途中で失敗しても、やり直せる
  await store.delete(keys.device(account), `HISTORY#${demo.id}`);
  return noContent();
}

export async function ping(call: Call) {
  const account = accountId(call);
  const demo = await findDemo(call.ctx.store, call.params.demoId);
  const history = await joined(call, account, demo.id);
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
    cells: snapshot?.cells ?? [],
    participants: snapshot?.participants ?? [],
  });
}
