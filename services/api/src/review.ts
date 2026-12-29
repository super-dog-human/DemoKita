// App Store の審査用のデモ。審査担当者は開催日に会場にいないので、指定した版のアプリにだけ見せ、
// 参加者の分布と投稿の見本を入れ続ける。アプリはこのデモでは、実際の位置の代わりに開始地点を送る
import type { Context } from "./context.ts";
import { cellCenter } from "./geo.ts";
import { type Demo, isEventDay, keys } from "./model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "./time.ts";

/** 開始地点からのずれ（度）。2 人以上のマスができるように、数か所に固める */
const SPOTS = [[0, 0], [0.0006, 0.0004], [-0.0005, 0.0007], [0.0003, -0.0008], [-0.0009, -0.0003], [0.0011, -0.0002]];
const PEOPLE = 24;
/** 開始地点からのずれ（度）。地図でピンが分かれるように離す。重なった例として、最後の 2 件だけ同じ場所にする */
const MESSAGES = [
  { category: "info", spot: [0.0018, -0.0018], text: "Sample: The north exit is crowded. 北口は混み合っています。" },
  { category: "urgent", spot: [0.0005, 0.0027], text: "Sample: Someone feels sick. Is there a nurse? 体調の悪い方がいます。看護のできる方はいませんか。" },
  { category: "info", spot: [-0.0022, -0.0012], text: "Sample: You can get through on the south sidewalk. 南側の歩道は通れます。" },
  { category: "info", spot: [-0.0012, 0.0022], text: "Sample: Water is available near the park. 公園の近くに給水所があります。" },
  { category: "info", spot: [-0.0012, 0.0022], text: "Sample: The speeches have started. スピーチが始まりました。" },
];
const MESSAGE_SECONDS = 60 * 60;
/** 見本を作り直すまでの時間 */
const REFRESH_MS = 45 * 60 * 1000;
/** 見本の参加者の名前。null は名前を決めていない人 */
const NAMES = [null, "Sample: Haru", null, "Sample: ゆき", null, null, "Sample: Ken", null];

export async function seedReview(ctx: Context, demo: Demo): Promise<void> {
  const now = ctx.now();
  if (!isEventDay(demo, now)) return;
  const pk = keys.demo(demo.id);
  const end = jstDayEnd(jstDate(Date.parse(demo.endAt))) + DAY_MS;
  const near = (i: number) => {
    const [north, east] = SPOTS[i % SPOTS.length];
    return { latitude: demo.startPoint.latitude + north, longitude: demo.startPoint.longitude + east };
  };
  for (let i = 0; i < PEOPLE; i++) {
    await ctx.store.put({ pk, sk: `PRESENCE#sample${i}`, cell: cellCenter(near(i)), expiresAt: epochSeconds(now) + 10 * 60 });
  }
  // 参加人数に数える分で、タイムラインには参加のお知らせとして出る。投稿と交ざるように時刻をずらし、
  // 古くなったら同じ人数を作り直す
  const members = (await ctx.store.query(pk, { prefix: "MEMBER#" })).filter((m) => m.sk.includes("-sample"));
  const latest = Math.max(0, ...members.map((m) => Number(m.sk.slice(m.sk.lastIndexOf("#") + 1).split("-")[0])));
  if (members.length !== PEOPLE || now - latest >= REFRESH_MS) {
    for (const old of members) await ctx.store.delete(pk, old.sk);
    for (let i = 0; i < PEOPLE; i++) {
      const joinedMs = now - 30_000 - i * 90_000;
      const joinedAt = slotOf(joinedMs);
      await ctx.store.put({
        pk,
        sk: `MEMBER#${joinedAt}#${joinedMs}-sample${i}`,
        displayName: NAMES[i % NAMES.length],
        restricted: false,
        reRegistered: false,
        joinedAt,
        expiresAt: epochSeconds(end),
      });
    }
  }
  // 地図のピンは投稿から 60 分で消えるので、古くなったら同じ 5 件を作り直す（件数は増えない）。
  // タイムラインは ID の先頭の時刻で並ぶので、ID には表示する時刻を使う
  const samples = (await ctx.store.query(pk, { prefix: "MSG#" })).filter((m) => m.sk.endsWith("-sample"));
  const newest = Math.max(0, ...samples.map((m) => Number(m.sk.slice(4).split("-")[0])));
  const fresh = samples.length === MESSAGES.length && now - newest < REFRESH_MS;
  if (!fresh) for (const old of samples) await ctx.store.delete(pk, old.sk);
  for (const [i, { category, spot: [north, east], text }] of MESSAGES.entries()) {
    const kept = fresh ? samples.find((m) => m.accountId === `sample${i}`) : undefined;
    const postedMs = kept ? Number(kept.sk.slice(4).split("-")[0]) : now - (MESSAGES.length - 1 - i) * 60 * 1000;
    const id = `${postedMs}-sample`;
    await ctx.store.put({
      pk,
      sk: `MSG#${id}`,
      id,
      category,
      text,
      restricted: false,
      accountId: `sample${i}`,
      participantId: `sample${i}`,
      displayName: null,
      postedAt: slotOf(postedMs),
      position: { latitude: demo.startPoint.latitude + north!, longitude: demo.startPoint.longitude + east! },
      expiresAt: epochSeconds(now) + MESSAGE_SECONDS,
    });
  }
}
