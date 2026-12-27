// Web 版。地図にデモとヒートマップを表示するだけで、メッセージは出さず、参加もできない
import { radiusPixels, render } from "./heat.js";

const $ = (id) => document.getElementById(id);
const MINUTE = 60_000;
/** 分布は 5 分ごと。これより古いものは、人がいなくなったとみなして出さない */
const FRAME_MS = 10 * MINUTE;

const dayFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Tokyo" });
const timeFormat = new Intl.DateTimeFormat("ja-JP", { timeZone: "Asia/Tokyo", hour: "2-digit", minute: "2-digit" });
const today = () => dayFormat.format(Date.now());

const state = { date: today(), demos: [], time: Date.now(), following: true, playing: undefined, loading: 0 };
let config, map, heat;
const markers = [];

function element(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children.filter((c) => c !== undefined && c !== null));
  return node;
}

function notice(text) {
  $("notice").textContent = text ?? "";
  $("notice").hidden = !text;
}

// MARK: 通信

const storedKey = () => localStorage.getItem("devAccessKey") ?? "";

async function api(path) {
  const headers = {};
  if (config.needsKey) headers["x-dev-access-key"] = storedKey();
  const response = await fetch(`/v1${path}`, { headers });
  if (!response.ok) throw Object.assign(new Error(`HTTP ${response.status}`), { status: response.status });
  return response.json();
}

function askKey() {
  $("key").showModal();
}

/** まだ集計がなければ 404 なので、空として扱う */
const optional = (promise) => promise.catch((error) => {
  if (error.status === 404) return undefined;
  throw error;
});

async function load() {
  const request = ++state.loading;
  const date = state.date;
  try {
    const { demos } = await api(`/public/demos?from=${date}&to=${date}`);
    const loaded = await Promise.all(demos.map(async (demo) => {
      const base = `/public/demos/${encodeURIComponent(demo.id)}`;
      const [heatmap, count] = await Promise.all([optional(api(`${base}/heatmap`)), optional(api(`${base}/count`))]);
      return { ...demo, frames: heatmap?.frames ?? [], total: count?.total };
    }));
    // 読んでいる間に日付を変えたら捨てる
    if (request !== state.loading) return;
    const first = state.demos.length === 0 && loaded.length > 0;
    state.demos = loaded;
    notice(loaded.length === 0 ? "この日のデモはありません。" : undefined);
    updateRange();
    draw();
    if (first) fitMap();
  } catch (error) {
    if (request !== state.loading) return;
    if (config.needsKey && error.status === 404) askKey();
    else notice("読み込めませんでした。しばらくしてから開き直してください。");
  }
}

// MARK: 時刻

/** 選んだ日の 0 時（日本時間） */
const dayStart = () => Date.parse(`${state.date}T00:00:00+09:00`);

function range() {
  const times = state.demos.flatMap((d) => [
    Date.parse(d.startAt), Date.parse(d.endAt),
    ...d.frames.map((f) => Date.parse(f.time)),
  ]);
  const start = dayStart();
  const clamp = (t) => Math.min(Math.max(t, start), start + 24 * 60 * MINUTE - 5 * MINUTE);
  if (times.length === 0) return [start, start + 24 * 60 * MINUTE - 5 * MINUTE];
  const now = state.date === today() ? [Date.now()] : [];
  return [clamp(Math.min(...times, ...now)), clamp(Math.max(...times, ...now))];
}

const step = (t) => Math.floor(t / (5 * MINUTE)) * 5 * MINUTE;

function updateRange() {
  const [min, max] = range().map(step);
  const slider = $("slider");
  slider.min = 0;
  slider.max = (max - min) / MINUTE;
  slider.dataset.from = min;
  // 追いかけている間は、今日なら現在、過ぎた日なら終わりを指す
  if (state.following) state.time = state.date === today() ? step(Date.now()) : max;
  state.time = Math.min(Math.max(state.time, min), max);
  slider.value = (state.time - min) / MINUTE;
}

function setTime(minutes) {
  state.time = Number($("slider").dataset.from) + minutes * MINUTE;
  $("slider").value = minutes;
  draw();
}

function stop() {
  clearInterval(state.playing);
  state.playing = undefined;
  $("play").textContent = "再生";
}

function play() {
  if (state.playing) return stop();
  state.following = false;
  const slider = $("slider");
  if (Number(slider.value) >= Number(slider.max)) setTime(0);
  $("play").textContent = "停止";
  state.playing = setInterval(() => {
    const next = Number(slider.value) + 5;
    if (next > Number(slider.max)) return stop();
    setTime(next);
  }, 500);
}

// MARK: 表示

const cellsAt = (demo, time) => {
  const frame = demo.frames.findLast((f) => Date.parse(f.time) <= time);
  return frame && time - Date.parse(frame.time) < FRAME_MS ? frame.cells : [];
};

function showDetail(title, ...children) {
  $("detail-body").replaceChildren(element("h2", { textContent: title }), ...children.filter(Boolean));
  $("detail").showModal();
}

function showDemo(demo) {
  const period = `${timeFormat.format(Date.parse(demo.startAt))}〜${timeFormat.format(Date.parse(demo.endAt))}`;
  const line = (label, value) => (value ? element("p", { textContent: `${label}：${value}` }) : undefined);
  const link = /^https?:\/\//.test(demo.sourceUrl ?? "")
    ? element("a", { href: demo.sourceUrl, target: "_blank", rel: "noopener noreferrer", textContent: "カレンダーで見る" })
    : undefined;
  showDetail(demo.title,
    line("時間", period), line("主催", demo.organizer), line("開催地", demo.venue),
    line("参加人数", demo.total > 0 ? `${demo.total.toLocaleString("ja-JP")}人` : "集計中"), link);
}

// MARK: 地図

const latLng = (p) => [p.latitude, p.longitude];

const demoIcon = () => L.divIcon({
  className: "pin",
  iconSize: [40, 40],
  iconAnchor: [20, 38],
  html: '<svg width="40" height="40" viewBox="0 0 40 40"><rect x="2" y="2" width="36" height="36" rx="10" fill="#34c759" stroke="#fff" stroke-width="3"/><path d="M10 17v7h4l11 6V11l-11 6zM28 16a6 6 0 0 1 0 9" fill="#fff" stroke="#fff" stroke-width="2" stroke-linejoin="round"/></svg>',
});

/** 地図の上に重ねる、分布の絵 */
function createHeatLayer() {
  const canvas = element("canvas", { className: "leaflet-zoom-hide" });
  canvas.style.position = "absolute";
  let cells = [];
  const redraw = () => {
    const { x: width, y: height } = map.getSize();
    L.DomUtil.setPosition(canvas, map.containerPointToLayerPoint([0, 0]));
    Object.assign(canvas.style, { width: `${width}px`, height: `${height}px` });
    // 半分の大きさで描いて引き伸ばす（ぼかしなので見た目は変わらない）
    canvas.width = Math.ceil(width / 2);
    canvas.height = Math.ceil(height / 2);
    if (cells.length === 0 || width === 0 || height === 0) return;
    const points = cells.map((c) => {
      const p = map.latLngToContainerPoint(latLng(c.center));
      return { x: p.x / 2, y: p.y / 2, count: c.count };
    });
    const radius = radiusPixels(map.getZoom(), cells[0].center.latitude) / 2;
    const peak = Math.max(...cells.map((c) => c.count));
    const pixels = render(points, canvas.width, canvas.height, radius, peak);
    canvas.getContext("2d").putImageData(new ImageData(pixels, canvas.width, canvas.height), 0, 0);
  };
  map.getPanes().overlayPane.append(canvas);
  map.on("moveend zoomend resize", redraw);
  return {
    show(next) {
      cells = next;
      redraw();
    },
  };
}

function drawMap() {
  for (const marker of markers.splice(0)) marker.remove();
  for (const demo of state.demos) {
    const marker = L.marker(latLng(demo.startPoint), { icon: demoIcon(), title: demo.title, alt: demo.title }).addTo(map);
    marker.on("click keypress", () => showDemo(demo));
    markers.push(marker);
  }
  heat.show(state.demos.flatMap((demo) => cellsAt(demo, state.time)));
}

function fitMap() {
  if (state.demos.length === 0) return;
  // デモが 1 つだけのときに、寄りすぎないようにする
  map.fitBounds(state.demos.map((d) => latLng(d.startPoint)), { maxZoom: 16, padding: [60, 60] });
}

function draw() {
  $("time").textContent = timeFormat.format(state.time);
  drawMap();
}

function createMap() {
  // 大まかな場所がわかればよいので、国土地理院の淡色地図を使う（キーも料金も要らない）。
  // 広域（8 以下）は追加の出典表示が要るので、そこまでは引けないようにする
  map = L.map("map", { minZoom: 9, maxZoom: 18, zoomControl: false }).setView([35.6759, 139.7448], 12);
  L.control.zoom({ position: "topright" }).addTo(map);
  L.tileLayer("https://cyberjapandata.gsi.go.jp/xyz/pale/{z}/{x}/{y}.png", {
    attribution: '<a href="https://maps.gsi.go.jp/development/ichiran.html" target="_blank" rel="noopener">地理院タイル</a>',
  }).addTo(map);
  heat = createHeatLayer();
}

// MARK: 操作

$("date").addEventListener("change", (event) => {
  if (!event.target.value) return;
  stop();
  Object.assign(state, { date: event.target.value, demos: [], following: true });
  draw();
  load();
});
$("slider").addEventListener("input", (event) => {
  stop();
  state.following = false;
  setTime(Number(event.target.value));
});
$("play").addEventListener("click", play);
$("latest").addEventListener("click", () => {
  stop();
  state.following = true;
  updateRange();
  draw();
});
$("key-form").addEventListener("submit", (event) => {
  event.preventDefault();
  localStorage.setItem("devAccessKey", new FormData(event.target).get("key").trim());
  $("key").close();
  load();
});

config = await (await fetch("/config.json")).json();
$("date").value = state.date;
createMap();
await load();
// 開いたままでも、今日の分は新しくする
setInterval(async () => {
  if (state.date === today() && !document.hidden && !state.playing) await load();
}, MINUTE);
