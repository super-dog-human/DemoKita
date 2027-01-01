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
  /** 主催者と開催地の名前。表示するだけで、参加の判定には使わない */
  organizer?: string;
  venue?: string;
  /** App Store の審査用のデモ。この版のアプリにだけ見せる。終了日を過ぎれば出なくなる */
  reviewVersion?: string;
  /** 確定した参加人数。開催日が終わった後に、集計が書き込む */
  total?: number;
}

export interface Profile extends Item {
  provider: string;
  platform: string;
  publicKey: string;
  keyId: string;
  counter: number;
  secretHash: string;
  displayName: string | null;
  /** 管理者による制限 */
  restricted: boolean;
  /** 登録し直した端末の、登録した日（日本時間）。同じ端末で二重に数えないように、この日の参加は数えない */
  reRegisteredOn: string | null;
  appVersion: string;
}

export interface History extends Item {
  participantId: string;
  /** 参加者の一覧の項目の sk。参加した順に読めるように時刻で始め、後ろは参加 ID と無関係な乱数にする（参加 ID は公開する記録に出るため） */
  memberKey: string;
  /** 参加した時刻（ミリ秒）。タイムラインを本人が参加した後に限るためのもので、公開する記録には出さない */
  joinedMs: number;
  demoId: string;
  title: string;
  joinedAt: string;
  /** 「参加を終わる」を押した時刻。再び参加すると消える */
  leftAt?: string;
  /** 確定した参加人数の写し */
  total?: number;
}

/** 参加したことのあるデモと、そのときの参加 ID */
export async function participations(store: Store, accountId: string): Promise<{ demoId: string; participantId: string; memberKey: string }[]> {
  const joined = await store.query(keys.device(accountId), { prefix: "HISTORY#" });
  return joined.map((i) => ({ demoId: i.demoId as string, participantId: i.participantId as string, memberKey: i.memberKey as string }));
}

export const keys = {
  device: (accountId: string) => `DEVICE#${accountId}`,
  demo: (demoId: string) => `DEMO#${demoId}`,
};

/** 開催日をまたぐデモの最大日数 */
export const MAX_DEMO_DAYS = 14;

export async function saveDemo(store: Store, demo: Demo): Promise<void> {
  // 開始時刻を変えて登録し直したときは、一覧の古い行を消す
  const previous = (await store.get(keys.demo(demo.id), "META"))?.demo as Demo | undefined;
  if (previous && previous.startAt !== demo.startAt) await store.delete("DEMOS", `${previous.startAt}#${demo.id}`);
  // 登録し直しても、確定した人数は残す
  const saved = { ...demo, total: demo.total ?? previous?.total };
  await store.put({ pk: keys.demo(demo.id), sk: "META", demo: saved });
  await store.put({ pk: "DEMOS", sk: `${demo.startAt}#${demo.id}`, demo: saved });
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

/** 審査用のデモは、指定した版のアプリ以外には無いものとして扱う */
export const visibleTo = (demo: Demo, appVersion: string | undefined): boolean =>
  !demo.reviewVersion || demo.reviewVersion === appVersion;

export const isEventDay = (demo: Demo, nowMs: number): boolean => {
  const today = jstDate(nowMs);
  return today >= jstDate(Date.parse(demo.startAt)) && today <= jstDate(Date.parse(demo.endAt));
};
