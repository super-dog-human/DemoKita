import { MAX_DEMO_DAYS } from "./model.ts";
import type { Demo } from "./model.ts";

/** 参加できる範囲（開始地点からの距離）。広げすぎると、離れた場所からも参加できて人数の信頼性が落ちる */
const DEFAULT_RADIUS_M = 500;
const MIN_RADIUS_M = 100; // 位置の精度の許容値より狭くしない
const MAX_RADIUS_M = 1000;

/** 手動登録用の JSON を検査する */
export function parseDemos(json: string): Demo[] {
  const list = JSON.parse(json);
  if (!Array.isArray(list)) throw new Error("デモの配列を指定してください");
  return list.map((d, i) => {
    const bad = (what: string) => new Error(`${i + 1} 件目: ${what} が不正です`);
    if (!/^[A-Za-z0-9_-]{1,64}$/.test(d.id ?? "")) throw bad("id");
    if (!d.title) throw bad("title");
    const startAt = Date.parse(d.startAt);
    const endAt = Date.parse(d.endAt);
    if (Number.isNaN(startAt)) throw bad("startAt");
    if (Number.isNaN(endAt) || endAt <= startAt || endAt - startAt > MAX_DEMO_DAYS * 86_400_000) throw bad("endAt");
    const { latitude, longitude } = d.startPoint ?? {};
    if (!(Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180)) throw bad("startPoint");
    const radiusMeters = d.radiusMeters ?? DEFAULT_RADIUS_M;
    if (!Number.isInteger(radiusMeters) || radiusMeters < MIN_RADIUS_M || radiusMeters > MAX_RADIUS_M) throw bad("radiusMeters");
    return {
      id: d.id,
      title: d.title,
      startAt: new Date(startAt).toISOString(),
      endAt: new Date(endAt).toISOString(),
      startPoint: { latitude, longitude },
      radiusMeters,
      sourceUrl: d.sourceUrl,
      organizer: d.organizer,
      venue: d.venue,
      reviewVersion: d.reviewVersion,
    };
  });
}
