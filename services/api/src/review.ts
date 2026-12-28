// App Store の審査用のデモ。審査担当者は開催日に会場にいないので、指定した版のアプリにだけ見せ、
// 参加者の分布と投稿の見本を入れ続ける。アプリはこのデモでは、実際の位置の代わりに開始地点を送る
import type { Context } from "./context.ts";
import { cellCenter } from "./geo.ts";
import { type Demo, isEventDay, keys } from "./model.ts";
import { DAY_MS, epochSeconds, jstDate, jstDayEnd, slotOf } from "./time.ts";

/** 開始地点からのずれ（度）。2 人以上のマスができるように、数か所に固める */
const SPOTS = [[0, 0], [0.0006, 0.0004], [-0.0005, 0.0007], [0.0003, -0.0008], [-0.0009, -0.0003], [0.0011, -0.0002]];
const PEOPLE = 24;
const MESSAGES = [
  { category: "info", text: "Sample: The north exit is crowded. 北口は混み合っています。" },
  { category: "urgent", text: "Sample: Water is available near the park. 公園の近くに給水所があります。" },
  { category: "info", text: "Sample: The speeches have started. スピーチが始まりました。" },
];
const MESSAGE_SECONDS = 60 * 60;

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
    // 参加人数に数える分。開始の時刻で並べるので、担当者のタイムラインには出ない
    await ctx.store.put({
      pk,
      sk: `MEMBER#${demo.startAt}#0-sample${i}`,
      displayName: null,
      restricted: false,
      reRegistered: false,
      joinedAt: demo.startAt,
      expiresAt: epochSeconds(end),
    });
  }
  // 地図のピンは 60 分で消え、タイムラインには参加した後の分だけが出るので、集計のたびに 1 件ずつ足す
  const turn = Math.floor(now / (5 * 60 * 1000)) % MESSAGES.length;
  const id = `${now}-sample`;
  await ctx.store.put({
    pk,
    sk: `MSG#${id}`,
    id,
    ...MESSAGES[turn],
    restricted: false,
    accountId: `sample${turn}`,
    participantId: `sample${turn}`,
    displayName: null,
    postedAt: slotOf(now),
    position: near(turn + 1),
    expiresAt: epochSeconds(now) + MESSAGE_SECONDS,
  });
}
