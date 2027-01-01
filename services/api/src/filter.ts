// 投稿と表示名の制限。禁止語は ng-words.json に書き、変えたらデプロイし直す
import { ApiError } from "./errors.ts";
import NG_WORDS from "./ng-words.json" with { type: "json" };

/** 全角と半角、大文字と小文字をそろえ、間の空白を詰めて比べる */
export const normalize = (text: string): string =>
  text.normalize("NFKC").toLowerCase().replace(/[\s\u200B-\u200D\uFEFF]/g, "");

const EMAIL = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const URL_LIKE = /(https?:\/\/|www\.)\S/i;
const PHONE = /(?<!\d)(?:\+81|0)(?:[-‐−ー ().]{0,2}\d){9,10}(?!\d)/;

/** 禁止語か、連絡先（電話番号・メールアドレス・URL）を含むものは受け付けない */
export function assertAllowed(text: string): void {
  const plain = text.normalize("NFKC");
  const joined = normalize(text);
  if ([EMAIL, URL_LIKE, PHONE].some((p) => p.test(plain)) || NG_WORDS.some((w) => joined.includes(normalize(w)))) {
    throw new ApiError("rejected_text");
  }
}
