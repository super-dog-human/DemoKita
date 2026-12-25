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

/** 約 50m 四方のマスの中心に丸める。経度の幅は緯度の行ごとに決めるので、同じ点は常に同じマスになる */
export function cellCenter(p: Point): Point {
  const latStep = CELL_METERS / METERS_PER_DEGREE;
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
