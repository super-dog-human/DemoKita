// democalendar.jp のトップページに埋め込まれている当日のデモを、DB に取り込む。
// ページの作りが変わると読めなくなるので、おかしいと分かったら、何も書かずに失敗にする
import { parseDemos } from "./demo-file.ts";
import { type Demo, keys, MAX_DEMO_DAYS, saveDemo } from "./model.ts";
import type { Store } from "./store.ts";
import { DAY_MS, jstDate } from "./time.ts";

const SITE = "https://democalendar.jp/";

interface Row {
  id: string;
  n: string;
  pl: string;
  stn: string;
  org: string;
  /** 開始日と終了日。1 日だけなら終了日はない */
  s: string;
  e: string | null;
  /** 一覧で表示する日。何日も続くデモは今日になる */
  pos: string;
  st: string;
  et: string;
  x: string;
  gh: number;
  t: string;
  la: number | null;
  ln: number | null;
}

export interface Calendar {
  demos: Demo[];
  /** 中止などで、掲載をやめる ID */
  cancelled: string[];
  /** 位置がないなどで、取り込めなかった件数 */
  skipped: number;
}

export function parseCalendar(html: string, now: number): Calendar {
  const json = /<script id="dc-data" type="application\/json">(.*?)<\/script>/s.exec(html)?.[1];
  if (!json) throw new Error("データの埋め込みが見つかりません");
  const data = JSON.parse(json) as { today: string; items: Row[] };
  if (!Array.isArray(data.items)) throw new Error("一覧がありません");
  const today = jstDate(now);
  if (data.today !== today) throw new Error(`ページの日付が今日ではありません（${data.today}）`);

  const todays = data.items.filter((e) => e.pos === today && e.gh === 0 && e.t !== "オンライン");
  const demos: Demo[] = [];
  let skipped = 0;
  for (const row of todays.filter((e) => e.x === "approved")) {
    try {
      demos.push(toDemo(row, today));
    } catch {
      skipped++;
    }
  }
  // 当日のデモが 1 件もないのは、条件の項目が変わったと考える
  if (demos.length === 0) throw new Error(`取り込めるデモがありません（当日 ${todays.length} 件）`);
  if (skipped > demos.length) throw new Error(`半分を超えるデモを読めません（${skipped} 件）`);
  return { demos, cancelled: todays.filter((e) => e.x !== "approved").flatMap((e) => demoId(e, today) ?? []), skipped };
}

/** 参加の履歴はデモの ID ごとなので、長く続くデモは 1 日ごとに別のデモにする */
function period(row: Row, today: string): { first: string; last: string; daily: boolean } {
  const last = row.e || row.s;
  const days = (Date.parse(last) - Date.parse(row.s)) / DAY_MS + 1;
  return days > MAX_DEMO_DAYS ? { first: today, last: today, daily: true } : { first: row.s, last, daily: false };
}

function demoId(row: Row, today: string): string | undefined {
  const number = /^demo-(\d+)$/.exec(row.id)?.[1];
  if (!number) return;
  return period(row, today).daily ? `${number}-${today.replaceAll("-", "")}` : number;
}

function toDemo(row: Row, today: string): Demo {
  const { first, last } = period(row, today);
  const start = `${first}T${row.st || "00:00"}:00+09:00`;
  let end = `${last}T${row.et || "23:59"}:00+09:00`;
  if (Date.parse(end) <= Date.parse(start)) end = `${last}T23:59:00+09:00`;
  if (row.la === null || row.ln === null || (row.la === 0 && row.ln === 0)) throw new Error("位置がありません");
  return parseDemos(JSON.stringify([{
    id: demoId(row, today),
    title: row.n,
    organizer: row.org || undefined,
    venue: row.pl || row.stn || undefined,
    startAt: start,
    endAt: end,
    startPoint: { latitude: row.la, longitude: row.ln },
    sourceUrl: SITE + row.id,
  }]))[0]!;
}

export async function importCalendar(store: Store, now: number, send: typeof fetch = fetch) {
  const response = await send(SITE, { signal: AbortSignal.timeout(30_000) });
  if (!response.ok) throw new Error(`ページを取得できません（${response.status}）`);
  const { demos, cancelled, skipped } = parseCalendar(await response.text(), now);

  let saved = 0;
  for (const demo of demos) {
    const previous = (await store.get(keys.demo(demo.id), "META"))?.demo as Demo | undefined;
    // 手で調整した範囲は残す
    const next = { ...demo, radiusMeters: previous?.radiusMeters ?? demo.radiusMeters };
    const same = previous && (Object.keys(next) as (keyof Demo)[])
      .every((k) => JSON.stringify(previous[k]) === JSON.stringify(next[k]));
    if (same) continue;
    await saveDemo(store, next);
    saved++;
  }
  // 中止になったデモは一覧から外す。参加した人の履歴から開けるように、デモ自体は残す
  let removed = 0;
  for (const id of cancelled) {
    const previous = (await store.get(keys.demo(id), "META"))?.demo as Demo | undefined;
    if (!previous || !(await store.get("DEMOS", `${previous.startAt}#${id}`))) continue;
    await store.delete("DEMOS", `${previous.startAt}#${id}`);
    removed++;
  }
  return { found: demos.length, saved, removed, skipped };
}
