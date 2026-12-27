// Web 版。地図にデモとヒートマップを表示するだけで、メッセージは出さず、参加もできない
import { radiusPixels, render } from "./heat.js";

const $ = (id) => document.getElementById(id);
const MINUTE = 60_000;
/** 分布は 5 分ごと。これより古いものは、人がいなくなったとみなして出さない */
const FRAME_MS = 10 * MINUTE;
const LAST_MINUTE = 24 * 60 - 5;

const dayFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Tokyo" });
const timeFormat = new Intl.DateTimeFormat("ja-JP", { timeZone: "Asia/Tokyo", hour: "2-digit", minute: "2-digit" });
const today = () => dayFormat.format(Date.now());

/** minutes は選んだ日の 0 時（日本時間）からの分。following の間は、最新の時刻を追いかける */
const state = { date: today(), demos: [], minutes: 0, following: true, playing: undefined, loading: 0, selected: undefined };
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

async function api(path) {
  const headers = {};
  if (config.needsKey) headers["x-dev-access-key"] = localStorage.getItem("devAccessKey") ?? "";
  const response = await fetch(`/v1${path}`, { headers });
  if (!response.ok) throw Object.assign(new Error(`HTTP ${response.status}`), { status: response.status });
  return response.json();
}

/** まだ集計がなければ 404 なので、空として扱う */
const optional = (promise) => promise.catch((error) => {
  if (error.status === 404) return undefined;
  throw error;
});

const demoPath = (demo) => `/public/demos/${encodeURIComponent(demo.id)}`;

async function load() {
  const request = ++state.loading;
  const date = state.date;
  try {
    const { demos } = await api(`/public/demos?from=${date}&to=${date}`);
    // 読んでいる間に日付を変えたら捨てる
    if (request !== state.loading) return;
    const first = state.demos.length === 0 && demos.length > 0;
    // 読み直す間も、前の分布は出したままにする
    const previous = new Map(state.demos.map((d) => [d.id, d]));
    state.demos = demos.map((demo) => {
      const { frames = [], total } = previous.get(demo.id) ?? {};
      return { ...demo, frames, total, stale: true };
    });
    notice(demos.length === 0 ? "この日のデモはありません。" : undefined);
    refresh();
    if (first) fitMap();
    loadFrames();
  } catch (error) {
    if (request !== state.loading) return;
    if (config.needsKey && error.status === 404) $("key").showModal();
    else notice("読み込めませんでした。しばらくしてから開き直してください。");
  }
}

/** 分布は、地図に見えているデモの分だけを読む。全国のデモが増えても、通信は見ている範囲で済む */
function loadFrames() {
  const view = map.getBounds().pad(0.5);
  for (const demo of state.demos) {
    if (!demo.stale || !view.contains(latLng(demo.startPoint))) continue;
    demo.stale = false;
    optional(api(`${demoPath(demo)}/heatmap`)).then(
      (heatmap) => {
        demo.frames = heatmap?.frames ?? [];
        demo.total = heatmap?.total ?? demo.total;
        if (state.demos.includes(demo)) refresh();
      },
      () => (demo.stale = true),
    );
  }
}

// MARK: 時刻

/** 選んだ日の 0 時（日本時間） */
const dayStart = () => Date.parse(`${state.date}T00:00:00+09:00`);
const selectedTime = () => dayStart() + state.minutes * MINUTE;
const minutesOf = (time) => Math.min(Math.max(Math.floor((time - dayStart()) / (5 * MINUTE)) * 5, 0), LAST_MINUTE);

/** スライダーで進める先の端。今日は現在まで（先の時刻には分布がない） */
const maxMinutes = () => (state.date === today() ? minutesOf(Date.now()) : LAST_MINUTE);

/** 今日なら現在、過ぎた日なら分布のある最後の時刻 */
function latestMinutes() {
  if (state.date === today()) return maxMinutes();
  const times = state.demos.flatMap((d) => d.frames.map((f) => Date.parse(f.time)));
  return times.length === 0 ? 12 * 60 : minutesOf(Math.max(...times));
}

function refresh() {
  if (state.following) state.minutes = latestMinutes();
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
  // 終わりまで来ていたら、分布のある最初の時刻から
  const times = state.demos.flatMap((d) => d.frames.map((f) => Date.parse(f.time)));
  if (times.length > 0 && selectedTime() >= Math.max(...times)) state.minutes = minutesOf(Math.min(...times));
  $("play").textContent = "停止";
  draw();
  state.playing = setInterval(() => {
    if (state.minutes >= maxMinutes()) return stop();
    state.minutes += 5;
    draw();
  }, 250);
}

// MARK: 地図

const latLng = (p) => [p.latitude, p.longitude];

function cellsAt(demo, time) {
  let latest;
  for (const frame of demo.frames) {
    const at = Date.parse(frame.time);
    if (at <= time && time - at < FRAME_MS && !(latest && Date.parse(latest.time) > at)) latest = frame;
  }
  return latest?.cells ?? [];
}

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
    // 画面の外は描かない。色の濃さも、見えている中で決める
    const view = map.getBounds().pad(0.1);
    const visible = cells.filter((c) => view.contains(latLng(c.center)));
    if (visible.length === 0 || width === 0 || height === 0) return;
    const points = visible.map((c) => {
      const p = map.latLngToContainerPoint(latLng(c.center));
      return { x: p.x / 2, y: p.y / 2, count: c.count };
    });
    const radius = radiusPixels(map.getZoom(), visible[0].center.latitude) / 2;
    const peak = visible.reduce((max, c) => Math.max(max, c.count), 0);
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

/** 選んだデモの、スライダーの時刻に会場にいた人数と、総参加人数 */
function drawCounts(time) {
  const demo = state.demos.find((d) => d.id === state.selected);
  $("counts").hidden = !demo;
  if (!demo) return;
  const people = (n) => `${n.toLocaleString("ja-JP")}人`;
  const present = cellsAt(demo, time).reduce((sum, c) => sum + c.count, 0);
  $("counts-title").textContent = demo.title;
  $("present").textContent = people(present);
  $("total").textContent = demo.total === undefined ? "集計中" : people(demo.total);
}

/** ピンは、デモの一覧が変わったときだけ作り直す（再生のたびに作り直すと押せなくなる） */
let pinned;
function drawPins() {
  if (pinned === state.demos) return;
  pinned = state.demos;
  for (const marker of markers.splice(0)) marker.remove();
  for (const demo of state.demos) {
    const marker = L.marker(latLng(demo.startPoint), { icon: demoIcon(), title: demo.title, alt: demo.title }).addTo(map);
    marker.on("click keypress", () => select(demo));
    markers.push(marker);
  }
}

function fitMap() {
  if (state.demos.length === 0) return;
  // デモが 1 つだけのときに、寄りすぎないようにする
  map.fitBounds(state.demos.map((d) => latLng(d.startPoint)), { maxZoom: 16, padding: [60, 60] });
}

function draw() {
  const time = selectedTime();
  $("slider").value = state.minutes;
  $("time").textContent = timeFormat.format(time);
  drawPins();
  drawCounts(time);
  heat.show(state.demos.flatMap((demo) => cellsAt(demo, time)));
}

function createMap() {
  // 大まかな場所がわかればよいので、国土地理院の淡色地図を使う（キーも料金も要らない）
  map = L.map("map", { minZoom: 5, maxZoom: 18, zoomControl: false }).setView([35.6759, 139.7448], 12);
  L.control.zoom({ position: "bottomright" }).addTo(map);
  L.tileLayer("https://cyberjapandata.gsi.go.jp/xyz/pale/{z}/{x}/{y}.png", {
    attribution: '<a href="https://maps.gsi.go.jp/development/ichiran.html" target="_blank" rel="noopener">地理院タイル</a>',
  }).addTo(map);
  // 広い範囲（8 以下）の地図には、海岸線データの出典も要る
  const shoreline = 'Shoreline data is derived from: United States. National Imagery and Mapping Agency. "Vector Map Level 0 (VMAP0)." Bethesda, MD: Denver, CO: The Agency; USGS Information Services, 1997.';
  let wide = false;
  map.on("zoomend", () => {
    if (wide === map.getZoom() <= 8) return;
    wide = !wide;
    map.attributionControl[wide ? "addAttribution" : "removeAttribution"](shoreline);
  });
  heat = createHeatLayer();
  map.on("moveend", loadFrames);
}

// MARK: デモの情報

async function select(demo) {
  state.selected = demo.id;
  // 情報の欄に隠れない位置まで、地図を寄せる
  const narrow = matchMedia("(max-width: 720px)").matches;
  map.panInside(latLng(demo.startPoint), {
    paddingTopLeft: [40, 120],
    paddingBottomRight: narrow ? [40, map.getSize().y / 2] : [370, 40],
  });
  const period = `${timeFormat.format(Date.parse(demo.startAt))}〜${timeFormat.format(Date.parse(demo.endAt))}`;
  const item = (label, value) => (value ? [element("dt", { textContent: label }), element("dd", { textContent: value })] : []);
  const link = /^https?:\/\//.test(demo.sourceUrl ?? "")
    ? element("a", { href: demo.sourceUrl, target: "_blank", rel: "noopener noreferrer", textContent: "デモカレンダーで見る" })
    : undefined;
  $("panel-body").replaceChildren(
    element("h2", { textContent: demo.title }),
    element("dl", {}, ...item("時間", period), ...item("主催", demo.organizer), ...item("開催地", demo.venue)),
    ...(link ? [link] : []));
  $("panel").hidden = false;
  draw();
  // 分布を読む前や、古い日の確定版に人数がないときは、確定した人数を読む
  if (demo.total !== undefined) return;
  const count = await optional(api(`${demoPath(demo)}/count`)).catch(() => undefined);
  demo.total ??= count?.total;
  draw();
}

function closePanel() {
  state.selected = undefined;
  $("panel").hidden = true;
  $("counts").hidden = true;
}

// MARK: 操作

$("date").addEventListener("change", (event) => {
  if (!event.target.value) return;
  stop();
  closePanel();
  // 明日以降は選べない（手で打ち込んだ場合は今日にする）
  if (event.target.value > today()) event.target.value = today();
  Object.assign(state, { date: event.target.value, demos: [], following: true });
  refresh();
  load();
});
$("slider").addEventListener("input", (event) => {
  stop();
  state.following = false;
  state.minutes = Math.min(Number(event.target.value), maxMinutes());
  draw();
});
$("play").addEventListener("click", play);
$("latest").addEventListener("click", () => {
  stop();
  state.following = true;
  refresh();
  load();
});
$("panel-close").addEventListener("click", closePanel);
$("key-form").addEventListener("submit", (event) => {
  event.preventDefault();
  localStorage.setItem("devAccessKey", new FormData(event.target).get("key").trim());
  $("key").close();
  load();
});

config = await (await fetch("/config.json")).json();
$("date").value = state.date;
$("date").max = state.date;
$("slider").max = LAST_MINUTE;
createMap();
await load();
// 開いたままでも、今日の分は新しくする。分布は 5 分ごとにしか変わらない
setInterval(() => {
  $("date").max = today();
  if (state.date === today() && !document.hidden && !state.playing) load();
}, 5 * MINUTE);
