// Web 版。地図にデモとヒートマップを表示するだけで、メッセージは出さず、参加もできない
import { basemapStyle } from "./basemap.js";
import { groupRadiusPixels, radiusPixels, render, shows } from "./heat.js";

const $ = (id) => document.getElementById(id);
const MINUTE = 60_000;
/** 分布は 5 分ごと。これより古いものは、人がいなくなったとみなして出さない */
const FRAME_MS = 10 * MINUTE;
const LAST_MINUTE = 24 * 60 - 5;

/** 開催期間の上限（日）。サーバーの MAX_DEMO_DAYS と合わせる */
const MAX_DEMO_DAYS = 7;
const DAY = 86_400_000;
const dayFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Tokyo" });
const timeFormat = new Intl.DateTimeFormat("ja-JP", { timeZone: "Asia/Tokyo", hour: "2-digit", minute: "2-digit" });
const today = () => dayFormat.format(Date.now());

/** minutes は選んだ日の 0 時（日本時間）からの分。following の間は、最新の時刻を追いかける */
const state = { date: today(), demos: [], minutes: 0, following: true, playing: undefined, loading: 0, selected: undefined, wanted: undefined };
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

// MARK: URL
// 見ている日とデモを URL に残し、そのまま共有できるようにする

/** 履歴は増やさず、今の URL だけを書き換える */
function syncUrl() {
  const url = new URL(location.href);
  const demo = state.selected ?? state.wanted;
  url.searchParams.set("date", state.date);
  if (demo) url.searchParams.set("demo", demo);
  else url.searchParams.delete("demo");
  history.replaceState(null, "", url);
}

/** 開いた URL の日付とデモを読む。デモは、一覧を読み込んでから選ぶ */
function readUrl() {
  const params = new URLSearchParams(location.search);
  const date = params.get("date") ?? "";
  // ない日付や、明日以降は今日にする
  const time = Date.parse(`${date}T00:00:00+09:00`);
  if (!Number.isNaN(time) && dayFormat.format(time) === date && date <= today()) state.date = date;
  state.wanted = params.get("demo") ?? undefined;
}

/** スマートフォンでは共有の画面を開き、それ以外では URL をコピーする */
async function share() {
  syncUrl();
  const title = [selectedDemo()?.title, "デモきたWeb"].filter(Boolean).join(" | ");
  if (navigator.share && matchMedia("(pointer: coarse)").matches) {
    // 途中でやめた場合は、何もしない
    await navigator.share({ title, url: location.href }).catch(() => {});
    return;
  }
  try {
    await navigator.clipboard.writeText(location.href);
  } catch {
    return notice(location.href);
  }
  const copied = (done) => {
    $("share").classList.toggle("done", done);
    $("share").querySelector("span").textContent = done ? "コピーしました" : "共有";
  };
  copied(true);
  setTimeout(() => copied(false), 2000);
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
    // API は開始日で絞るので、数日続くデモのために最長の開催期間だけさかのぼって読む
    const from = dayFormat.format(Date.parse(`${date}T00:00:00+09:00`) - MAX_DEMO_DAYS * DAY);
    const found = await api(`/public/demos?from=${from}&to=${date}`);
    // 読んでいる間に日付を変えたら捨てる
    if (request !== state.loading) return;
    const demos = found.demos.filter((d) => dayFormat.format(Date.parse(d.endAt)) >= date);
    // 読み直す間も、前の分布は出したままにする
    const previous = new Map(state.demos.map((d) => [d.id, d]));
    state.demos = demos.map((demo) => {
      const { frames = [], total, live } = previous.get(demo.id) ?? {};
      return { ...demo, frames, total, live };
    });
    notice(undefined);
    drawList();
    // URL で指定されたデモがこの日にあれば選ぶ
    const wanted = state.demos.find((d) => d.id === state.wanted);
    state.wanted = undefined;
    if (wanted) return select(wanted);
    syncUrl();
    refresh();
    loadFrames();
  } catch (error) {
    if (request !== state.loading) return;
    if (config.needsKey && error.status === 404) $("key").showModal();
    else notice("読み込めませんでした。しばらくしてから開き直してください。");
  }
}

const selectedDemo = () => state.demos.find((d) => d.id === state.selected);

/** 分布は、選んだデモの分だけを読む */
async function loadFrames() {
  const demo = selectedDemo();
  if (!demo) return;
  const heatmap = await optional(api(`${demoPath(demo)}/heatmap`)).catch(() => null);
  if (heatmap === null) return notice("分布を読み込めませんでした。しばらくしてから開き直してください。");
  demo.frames = heatmap?.frames ?? [];
  demo.live = Boolean(heatmap?.live);
  demo.total = heatmap?.total ?? demo.total;
  // 古い日の確定版に人数がないときは、確定した人数を読む
  if (demo.total === undefined) {
    const count = await optional(api(`${demoPath(demo)}/count`)).catch(() => undefined);
    demo.total = count?.total;
  }
  refresh();
}

// MARK: 時刻

/** 選んだ日の 0 時（日本時間） */
const dayStart = () => Date.parse(`${state.date}T00:00:00+09:00`);
const selectedTime = () => dayStart() + state.minutes * MINUTE;
const minutesOf = (time) => Math.min(Math.max(Math.floor((time - dayStart()) / (5 * MINUTE)) * 5, 0), LAST_MINUTE);

/** スライダーで進める先の端。今日は現在まで（先の時刻には分布がない） */
const maxMinutes = () => (state.date === today() ? minutesOf(Date.now()) : LAST_MINUTE);

/** 選んだデモを見られる時刻の範囲（分）。0 時からで、今日は現在まで。デモを選んでいないときはない */
function range() {
  return selectedDemo() ? { min: 0, max: maxMinutes() } : undefined;
}

/** 今日なら現在まで、過ぎた日なら分布のある最後の時刻 */
function latestMinutes({ min, max }) {
  if (state.date === today()) return max;
  // 数日続くデモは、ほかの日の分布を除く
  const times = selectedDemo().frames.map((f) => Date.parse(f.time))
    .filter((t) => t >= dayStart() && t < dayStart() + DAY).map(minutesOf).filter((m) => m >= min && m <= max);
  return times.length === 0 ? min : Math.max(...times);
}

function refresh() {
  const limit = range();
  if (limit && state.following) state.minutes = latestMinutes(limit);
  if (limit) state.minutes = Math.min(Math.max(state.minutes, limit.min), limit.max);
  draw();
}

function stop() {
  clearInterval(state.playing);
  state.playing = undefined;
  $("play").textContent = "再生";
}

function play() {
  if (state.playing) return stop();
  const limit = range();
  if (!limit) return;
  state.following = false;
  // 終わりまで来ていたら、最初から
  if (state.minutes >= limit.max) state.minutes = limit.min;
  $("play").textContent = "停止";
  draw();
  state.playing = setInterval(() => {
    const now = range();
    if (!now || state.minutes >= now.max) return stop();
    state.minutes += 5;
    draw();
  }, 250);
}

// MARK: 地図

const latLng = (p) => [p.latitude, p.longitude];

function frameAt(demo, time) {
  let latest;
  for (const frame of demo.frames) {
    const at = Date.parse(frame.time);
    if (at <= time && time - at < FRAME_MS && !(latest && Date.parse(latest.time) > at)) latest = frame;
  }
  return latest;
}

/** 開催中の分布は、アプリと同じく 2 人を淡い青にするため、1 人分を引いて描く */
function cellsAt(demo, time) {
  const cells = frameAt(demo, time)?.cells ?? [];
  return demo.live ? cells.map((c) => ({ ...c, count: c.count - 1 })) : cells;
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
    if (cells.length === 0 || width === 0 || height === 0) return;
    const visible = cells.filter((c) => shows(c.size, map.getZoom(), c.center.latitude));
    const points = visible.map((c) => {
      const p = map.latLngToContainerPoint(latLng(c.center));
      const radius = c.size > 50 ? groupRadiusPixels(c.size, map.getZoom(), c.center.latitude) / 2 : undefined;
      return { x: p.x / 2, y: p.y / 2, count: c.count, radius };
    });
    const radius = radiusPixels(map.getZoom(), cells[0].center.latitude) / 2;
    const peak = cells.reduce((max, c) => Math.max(max, c.count), 0);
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

/** 選んだデモの、スライダーの時刻に滞在していた人数と、参加人数 */
function drawCounts(time) {
  const demo = selectedDemo();
  $("counts").hidden = !demo;
  if (!demo) return;
  const people = (n) => `${n.toLocaleString("ja-JP")}人`;
  const frame = frameAt(demo, time);
  // 開催中の分布には 1 人のマスがないので、人数は集計した値を使う
  const present = frame?.present ?? (frame?.cells ?? []).reduce((sum, c) => sum + c.count, 0);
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

const narrow = () => matchMedia("(max-width: 720px)").matches;
/** 右側（狭い画面では下側）の欄に隠れる分 */
const covered = () => {
  if (!narrow()) return [350, 0];
  const panel = $("panel");
  const height = panel.offsetHeight + 28;
  // 開いた一覧は読み込みの前後で高さが変わるので、少なめには見積もらない
  return [0, panel.classList.contains("folded") ? height : Math.max(height, Math.round(map.getSize().y * 0.4))];
};

/** 狭い画面では地図を広く見せるため、時刻の操作を下の欄にまとめる */
function arrange() {
  if (narrow()) $("panel").prepend($("timebar"));
  else $("controls").append($("timebar"));
}

/** 最初は、欄に隠れない部分に日本列島（北海道から沖縄まで）を映す */
function showJapan() {
  const [right, bottom] = covered();
  map.fitBounds([[24, 123], [46, 146]], { paddingBottomRight: [right, bottom], animate: false });
  // 背の低い画面でも、広い画面なら列島が小さくなりすぎないようにする
  if (!narrow() && map.getZoom() < 5) map.setZoom(5, { animate: false });
}

/** その日のデモの一覧。開始の早い順 */
function drawList() {
  const demos = [...state.demos].sort((a, b) => a.startAt.localeCompare(b.startAt) || a.title.localeCompare(b.title, "ja", { numeric: true }));
  const [, month, day] = state.date.split("-").map(Number);
  $("list-title").textContent = `${month}月${day}日のデモ（${demos.length}件）`;
  drawFoldTitle();
  $("list").replaceChildren(...demos.map((demo) =>
    element("li", {}, element("button", { type: "button", onclick: () => select(demo) },
      element("strong", { textContent: demo.title }),
      element("span", { textContent: [period(demo), demo.venue].filter(Boolean).join("　") })))));
}

/** 開催時間。数日続くデモには日付も付ける */
function period(demo) {
  const [start, end] = [demo.startAt, demo.endAt].map((value) => Date.parse(value));
  const days = dayFormat.format(start) !== dayFormat.format(end);
  const label = (t) => (days ? `${Number(dayFormat.format(t).slice(5, 7))}/${Number(dayFormat.format(t).slice(8))} ` : "") + timeFormat.format(t);
  return `${label(start)}〜${label(end)}`;
}

function draw() {
  const limit = range();
  $("next-day").disabled = state.date >= today();
  const slider = $("slider");
  const demo = selectedDemo();
  // 時刻の操作は、デモを選ぶまで出さない
  $("timebar").hidden = !demo;
  // 狭い画面では、デモを選んだら見出しと説明を隠す
  document.body.classList.toggle("has-demo", Boolean(demo));
  if (limit) {
    // 目盛りは今日も 24 時間分で、現在より先には進めない
    slider.value = state.minutes;
  }
  const time = selectedTime();
  $("time").textContent = timeFormat.format(time);
  drawPins();
  drawCounts(time);
  heat.show(limit ? cellsAt(demo, time) : []);
}

function createMap() {
  // 地図は国土地理院のベクトルタイル（キーも料金も要らない）。出す文字は basemap.js で選ぶ。
  // zoom 5 より引くと、タイルがない
  map = L.map("map", { minZoom: 5, maxZoom: 18, zoomControl: false }).setView([35.6759, 139.7448], 12);
  L.control.zoom({ position: "bottomleft" }).addTo(map);
  maplibregl.addProtocol("pmtiles", new pmtiles.Protocol().tile);
  L.maplibreGL({ style: basemapStyle() }).addTo(map);
  heat = createHeatLayer();
  showJapan();
}

// MARK: デモの情報

async function select(demo) {
  stop();
  state.selected = demo.id;
  syncUrl();
  // 最初はスライダーの左端（0 時）を指す
  state.following = false;
  state.minutes = 0;
  const item = (label, value) => (value ? [element("dt", { textContent: label }), element("dd", { textContent: value })] : []);
  // 個別のページがわからないデモは、アプリと同じくカレンダーの最初のページへ
  const link = element("a", {
    href: /^https?:\/\//.test(demo.sourceUrl ?? "") ? demo.sourceUrl : "https://democalendar.jp/",
    target: "_blank", rel: "noopener noreferrer", textContent: "デモカレンダーで見る",
  });
  $("panel-body").replaceChildren(
    element("h2", { textContent: demo.title }),
    element("dl", {}, ...item("時間", period(demo)), ...item("主催", demo.organizer), ...item("開催地", demo.venue)),
    link);
  showList(false);
  // 狭い画面では、分布が隠れないように欄を畳む
  if (narrow()) fold(true);
  refresh();
  // 選んだデモを、欄に隠れていない部分の中央にして拡大する。
  // 狭い画面では上のカードも地図を覆うので、時刻の操作を出したあとで高さを測る
  const [right, bottom] = covered();
  const top = narrow() ? $("controls").offsetHeight + 10 : 0;
  map.setView(map.unproject(map.project(latLng(demo.startPoint), 17).add([right / 2, (bottom - top) / 2]), 17), 17);
  await loadFrames();
}

function closePanel() {
  stop();
  state.selected = undefined;
  state.wanted = undefined;
  syncUrl();
  showList(true);
  fold(false);
  draw();
}

/** 右側の欄は、デモの一覧と、選んだデモの情報を切り替える */
function showList(list) {
  $("list-view").hidden = !list;
  $("detail-view").hidden = list;
  drawFoldTitle();
  scrollToTop();
}

/** 広い画面では欄の全体が、狭い画面では中の一覧や情報がスクロールする */
function scrollToTop() {
  for (const id of ["panel", "list-view", "detail-view"]) $(id).scrollTop = 0;
}

/** 畳んでいても何の欄かわかるように、選んだデモの名前か、一覧の件数を出す */
function drawFoldTitle() {
  $("fold-title").textContent = selectedDemo()?.title ?? $("list-title").textContent;
}

function fold(folded) {
  $("panel").classList.toggle("folded", folded);
  $("fold").setAttribute("aria-expanded", String(!folded));
  scrollToTop();
}

// MARK: 操作

$("date").addEventListener("change", (event) => {
  if (!event.target.value) return;
  // 日付を変えたら、選択を外して最初の表示に戻す
  closePanel();
  // 明日以降は選べない（手で打ち込んだ場合は今日にする）
  if (event.target.value > today()) event.target.value = today();
  Object.assign(state, { date: event.target.value, demos: [], following: true });
  syncUrl();
  drawList();
  refresh();
  showJapan();
  load();
});
/** 欄のどこを押しても、カレンダーが開くようにする */
$("date").addEventListener("click", () => $("date").showPicker?.());
/** 前後の日へ移る。明日には進めない */
function moveDay(days) {
  const date = dayFormat.format(dayStart() + days * 24 * 60 * MINUTE);
  if (date > today()) return;
  $("date").value = date;
  $("date").dispatchEvent(new Event("change"));
}
$("prev-day").addEventListener("click", () => moveDay(-1));
$("next-day").addEventListener("click", () => moveDay(1));
$("slider").addEventListener("input", (event) => {
  stop();
  state.following = false;
  const limit = range();
  if (!limit) return;
  state.minutes = Math.min(Number(event.target.value), limit.max);
  draw();
});
$("play").addEventListener("click", play);
$("latest").addEventListener("click", () => {
  stop();
  state.following = true;
  refresh();
  load();
});
$("back").addEventListener("click", closePanel);
$("share").addEventListener("click", share);
$("fold").addEventListener("click", () => fold(!$("panel").classList.contains("folded")));
$("key-form").addEventListener("submit", (event) => {
  event.preventDefault();
  localStorage.setItem("devAccessKey", new FormData(event.target).get("key").trim());
  $("key").close();
  load();
});

config = await (await fetch("/config.json")).json();
readUrl();
$("date").value = state.date;
$("date").max = today();
arrange();
matchMedia("(max-width: 720px)").addEventListener("change", arrange);
createMap();
await load();
// 開いたままでも、今日の分は新しくする。分布は 5 分ごとにしか変わらない
setInterval(() => {
  $("date").max = today();
  if (state.date === today() && !document.hidden && !state.playing) load();
}, 5 * MINUTE);
