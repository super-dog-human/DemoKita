// 投稿と表示名の制限。単語のリストは公開リポジトリに置かず、Store に持つ（npm run moderate で変える）
import { ApiError } from "./errors.ts";
import type { Store } from "./store.ts";

export const NG_WORDS = { pk: "CONFIG", sk: "NGWORDS" };

/** 全角と半角、大文字と小文字をそろえ、間の空白を詰めて比べる */
export const normalize = (text: string): string =>
  text.normalize("NFKC").toLowerCase().replace(/[\s\u200B-\u200D\uFEFF]/g, "");

export async function ngWords(store: Store): Promise<string[]> {
  return ((await store.get(NG_WORDS.pk, NG_WORDS.sk))?.words as string[] | undefined) ?? [];
}

const EMAIL = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const URL_LIKE = /(https?:\/\/|www\.)\S/i;
const PHONE = /(?<!\d)(?:\+81|0)(?:[-‐−ー ().]{0,2}\d){9,10}(?!\d)/;

/** 禁止語か、連絡先（電話番号・メールアドレス・URL）を含むものは受け付けない */
export async function assertAllowed(store: Store, text: string): Promise<void> {
  const plain = text.normalize("NFKC");
  const joined = normalize(text);
  if ([EMAIL, URL_LIKE, PHONE].some((p) => p.test(plain)) || (await ngWords(store)).some((w) => joined.includes(normalize(w)))) {
    throw new ApiError("rejected_text");
  }
}
