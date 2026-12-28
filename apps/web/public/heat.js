// 人数の分布を、青から赤へのぼかしで描く。色と形は iOS アプリ（HeatmapLayer.swift）に合わせる
const RADIUS_METERS = 27;
const MAX_PIXELS = 43;

const STOPS = [
  [0.0, 110, 80, 230, 0],
  [0.05, 100, 85, 240, 0.2],
  [0.11, 70, 100, 255, 0.4],
  [0.2, 40, 130, 255, 0.6],
  [0.35, 0, 220, 230, 0.65],
  [0.5, 40, 230, 60, 0.7],
  [0.7, 255, 235, 0, 0.75],
  [1.0, 240, 30, 0, 0.8],
];

/** 0（人がいない）〜1（最も多い）を [r, g, b, a] にする */
export function color(t) {
  let upper = STOPS.findIndex((s) => s[0] >= t);
  if (upper < 0) upper = STOPS.length - 1;
  const a = STOPS[Math.max(0, upper - 1)];
  const b = STOPS[upper];
  const f = b[0] > a[0] ? (t - a[0]) / (b[0] - a[0]) : 0;
  return [1, 2, 3, 4].map((i) => a[i] + (b[i] - a[i]) * f);
}

/** 1 つの点がにじむ半径（画素） */
export function radiusPixels(zoom, latitude) {
  const metersPerPixel = (40_075_017 * Math.cos((latitude * Math.PI) / 180)) / (256 * 2 ** zoom);
  const min = Math.max(8, 11 - 0.75 * Math.max(0, 16 - zoom));
  return Math.min(Math.max(RADIUS_METERS / metersPerPixel, min), MAX_PIXELS);
}

/** まとめたマス（size m）は、画面上で小さく見えるまで地図を引いたときだけ出す */
export function shows(size, zoom, latitude) {
  const metersPerPixel = (40_075_017 * Math.cos((latitude * Math.PI) / 180)) / (256 * 2 ** zoom);
  return !size || size <= 50 || size / metersPerPixel <= 32;
}

/** まとめたマスは、隣とつながる形になるように広くぼかす */
export function groupRadiusPixels(size, zoom, latitude) {
  const metersPerPixel = (40_075_017 * Math.cos((latitude * Math.PI) / 180)) / (256 * 2 ** zoom);
  return Math.max(radiusPixels(zoom, latitude), Math.min((size * 0.6) / metersPerPixel, MAX_PIXELS));
}

/** points は {x, y, count, radius?}（画素）。RGBA の画素の並びを返す */
export function render(points, width, height, radius, peak) {
  const density = new Float32Array(width * height);
  const floor = Math.exp(-1.1 * 2.2 * 2.2);
  // 分布に出るのは 2 人から。2 人を淡い青にするため、1 人分を引いて色を決める
  for (const { x, y, count, radius: own = radius } of points) {
    const reach = own * 2.2;
    const weight = count - 1;
    if (weight <= 0) continue;
    for (let py = Math.max(0, Math.floor(y - reach)); py < Math.min(height, y + reach); py++) {
      for (let px = Math.max(0, Math.floor(x - reach)); px < Math.min(width, x + reach); px++) {
        const d = Math.hypot(px - x, py - y) / own;
        if (d < 2.2) density[py * width + px] += (weight * (Math.exp(-1.1 * d * d) - floor)) / (1 - floor);
      }
    }
  }
  const pixels = new Uint8ClampedArray(width * height * 4);
  const scale = Math.log(1 + Math.max(30, peak - 1));
  for (let i = 0; i < density.length; i++) {
    if (density[i] <= 0) continue;
    const [r, g, b, a] = color(Math.min(1, Math.log(1 + density[i]) / scale));
    pixels.set([r, g, b, 255 * a], i * 4);
  }
  return pixels;
}
