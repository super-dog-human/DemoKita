// 開催日は日本時間で判定する。日本には夏時間がないので固定の時差でよい
const JST_OFFSET_MS = 9 * 60 * 60 * 1000;
export const SLOT_MS = 5 * 60 * 1000;
export const DAY_MS = 24 * 60 * 60 * 1000;

export const jstDate = (ms: number): string => new Date(ms + JST_OFFSET_MS).toISOString().slice(0, 10);

/** その日（日本時間）の終わり（翌日 0:00）の時刻 */
export const jstDayEnd = (date: string): number => Date.parse(`${date}T00:00:00+09:00`) + DAY_MS;

/** 5 分刻みに切り捨てた RFC 3339 の時刻 */
export const slotOf = (ms: number): string =>
  new Date(Math.floor(ms / SLOT_MS) * SLOT_MS).toISOString().replace(".000Z", "Z");

export const epochSeconds = (ms: number): number => Math.floor(ms / 1000);
