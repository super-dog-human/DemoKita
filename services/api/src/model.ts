import { ApiError } from "./errors.ts";
import type { Point } from "./geo.ts";
import type { Item, Store } from "./store.ts";
import { DAY_MS, jstDate } from "./time.ts";

export interface Demo {
  id: string;
  title: string;
  startAt: string;
  endAt: string;
  startPoint: Point;
  radiusMeters: number;
  sourceUrl?: string;
}

export interface Profile extends Item {
  provider: string;
  platform: string;
  publicKey: string;
  keyId: string;
  counter: number;
  secretHash: string;
  displayName: string | null;
  hideDemoCount: boolean;
  /** 管理者による制限 */
  restricted: boolean;
  reRegistered: boolean;
  appVersion: string;
}

export interface History extends Item {
  participantId: string;
  demoId: string;
  title: string;
  joinedAt: string;
}

/** 参加したことのあるデモと、そのときの参加 ID。取り消した分も含む */
export async function participations(store: Store, accountId: string): Promise<{ demoId: string; participantId: string }[]> {
  const pk = keys.device(accountId);
  const [joined, cancelled] = await Promise.all(["HISTORY#", "CANCELLED#"].map((prefix) => store.query(pk, { prefix })));
  return [...joined, ...cancelled].map((i) => ({ demoId: i.demoId as string, participantId: i.participantId as string }));
}

export const keys = {
  device: (accountId: string) => `DEVICE#${accountId}`,
  demo: (demoId: string) => `DEMO#${demoId}`,
};

/** 開催日をまたぐデモの最大日数 */
export const MAX_DEMO_DAYS = 14;

export async function saveDemo(store: Store, demo: Demo): Promise<void> {
  await store.put({ pk: keys.demo(demo.id), sk: "META", demo });
  await store.put({ pk: "DEMOS", sk: `${demo.startAt}#${demo.id}`, demo });
}

export async function findDemo(store: Store, demoId: string): Promise<Demo> {
  const item = await store.get(keys.demo(demoId), "META");
  if (!item) throw new ApiError("not_found", "demo not found");
  return item.demo as Demo;
}

/** 開始日（日本時間）が from〜to のデモ */
export async function demosBetween(store: Store, from: string, to: string): Promise<Demo[]> {
  const start = new Date(Date.parse(`${from}T00:00:00+09:00`)).toISOString();
  const end = new Date(Date.parse(`${to}T00:00:00+09:00`) + DAY_MS).toISOString();
  const items = await store.query("DEMOS", { between: [start, end] });
  return items.map((i) => i.demo as Demo).filter((d) => {
    const date = jstDate(Date.parse(d.startAt));
    return date >= from && date <= to;
  });
}

export const isEventDay = (demo: Demo, nowMs: number): boolean => {
  const today = jstDate(nowMs);
  return today >= jstDate(Date.parse(demo.startAt)) && today <= jstDate(Date.parse(demo.endAt));
};
