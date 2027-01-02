// 読み取ったが掲載していない告知。運営の画面の一覧に出す。依頼した人の情報は残さない
import type { Demo } from "./model.ts";
import type { Store } from "./store.ts";
import { DAY_MS, epochSeconds } from "./time.ts";

const KEEP_DAYS = 100;

/** 日時や位置が分からないことがある下書き */
export type Draft = Omit<Demo, "startPoint"> & { startPoint?: Demo["startPoint"] };

export interface Pending {
  id: string;
  url: string;
  /** 共有シートからの依頼か、運営の画面での読み取りか */
  source: "share" | "local";
  verdict: "review" | "reject";
  reason: string;
  problems: string[];
  drafts: Draft[];
  at: number;
}

export async function savePending(store: Store, pending: Pending): Promise<void> {
  await store.put({ pk: "PENDING", sk: pending.id, pending, expiresAt: epochSeconds(pending.at + KEEP_DAYS * DAY_MS) });
}

export const removePending = (store: Store, id: string) => store.delete("PENDING", id);

/** 新しい順。登録済みか取り下げた分の下書きは除き、残りがなくなったものは出さない */
export async function listPending(store: Store, now: number, registered: Demo[]): Promise<Pending[]> {
  const ids = new Set(registered.map((d) => d.id));
  const urls = new Set(registered.map((d) => d.sourceUrl));
  const items = await store.query("PENDING");
  return items
    .filter((i) => (i.expiresAt as number) * 1000 > now)
    .map((i) => i.pending as Pending)
    .flatMap((p) => {
      const drafts = p.drafts.filter((d) => !ids.has(d.id));
      const done = p.drafts.length > 0 ? drafts.length === 0 : urls.has(p.url);
      return done ? [] : [{ ...p, drafts }];
    })
    .sort((a, b) => b.at - a.at);
}
