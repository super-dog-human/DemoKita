export interface Point {
  latitude: number;
  longitude: number;
}

const EARTH_RADIUS_M = 6_371_000;
const METERS_PER_DEGREE = (Math.PI / 180) * EARTH_RADIUS_M;
export const CELL_METERS = 50;

const rad = (deg: number) => (deg * Math.PI) / 180;

export function distanceMeters(a: Point, b: Point): number {
  const h =
    Math.sin(rad(b.latitude - a.latitude) / 2) ** 2 +
    Math.cos(rad(a.latitude)) * Math.cos(rad(b.latitude)) * Math.sin(rad(b.longitude - a.longitude) / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.sqrt(h));
}

/** 約 50m（または指定した大きさ）四方のマスの中心に丸める。経度の幅は緯度の行ごとに決めるので、同じ点は常に同じマスになる */
export function cellCenter(p: Point, meters = CELL_METERS): Point {
  const latStep = meters / METERS_PER_DEGREE;
  const latitude = (Math.floor(p.latitude / latStep) + 0.5) * latStep;
  const lngStep = latStep / Math.cos(rad(latitude));
  const longitude = (Math.floor(p.longitude / lngStep) + 0.5) * lngStep;
  return { latitude: Number(latitude.toFixed(6)), longitude: Number(longitude.toFixed(6)) };
}

export function countCells(points: Point[]): { center: Point; count: number }[] {
  const cells = new Map<string, { center: Point; count: number }>();
  for (const center of points) {
    const key = `${center.latitude},${center.longitude}`;
    const cell = cells.get(key) ?? { center, count: 0 };
    cell.count += 1;
    cells.set(key, cell);
  }
  return [...cells.values()];
}

/** 分布に出す最少の人数。1 人だけのマスは、その人の居場所が分かってしまう */
const MIN_CELL_COUNT = 2;
const GROUP_METERS = [CELL_METERS, 200];

/**
 * 50m のマスで 1 人だった参加者は、200m のマスにまとめ直し、それでも 1 人なら出さない。points は 50m のマスの中心。
 * 1 人は 1 つの大きさでしか数えないので、大きさの違うマスを突き合わせても、ひとりの場所は割り出せない。
 * size は画面側が、どこまで地図を引いたら出すかを決めるのに使う
 */
export function groupCells(points: Point[]): { center: Point; count: number; size: number }[] {
  let rest = points;
  return GROUP_METERS.flatMap((size) => {
    const centerOf = (p: Point) => (size === CELL_METERS ? p : cellCenter(p, size));
    const groups = countCells(rest.map(centerOf)).filter((c) => c.count >= MIN_CELL_COUNT);
    const taken = new Set(groups.map((c) => `${c.center.latitude},${c.center.longitude}`));
    rest = rest.filter((p) => !taken.has(`${centerOf(p).latitude},${centerOf(p).longitude}`));
    return groups.map((c) => ({ ...c, size }));
  });
}
