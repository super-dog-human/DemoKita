// Web 版。見るだけで、参加と投稿はできない。通報はできる
import { radiusPixels, render } from "./heat.js";

const $ = (id) => document.getElementById(id);
const MINUTE = 60_000;
/** 分布は 5 分ごと。これより古いものは、人がいなくなったとみなして出さない */
const FRAME_MS = 10 * MINUTE;

const dayFormat = new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Tokyo" });
const timeFormat = new Intl.DateTimeFormat("ja-JP", { timeZone: "Asia/Tokyo", hour: "2-digit", minute: "2-digit" });
const today = () => dayFormat.format(Date.now());

const state = { date: today(), demos: [], time: Date.now(), following: true, playing: undefined, loading: 0 };
let config, map, heatLayer;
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

async function api(path, body) {
  const headers = {};
  if (config.needsKey) headers["x-dev-access-key"] = storedKey();
  if (body) headers["content-type"] = "application/json";
  const response = await fetch(`/v1${path}`, { method: body ? "POST" : "GET", headers, body: body && JSON.stringify(body) });
  if (!response.ok) throw Object.assign(new Error(`HTTP ${response.status}`), { status: response.status });
  return response.status === 202 || response.status === 204 ? undefined : response.json();
}

function askKey() {
  $("key").showModal();
}

async function load() {
  const request = ++state.loading;
  const date = state.date;
  try {
    const { demos } = await api(`/public/demos?from=${date}&to=${date}`);
    const loaded = await Promise.all(demos.map(async (demo) => ({
      ...demo,
      ...(await api(`/public/demos/${encodeURIComponent(demo.id)}/replay`)),
    })));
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
    ...d.frames.map((f) => Date.parse(f.time)), ...d.messages.map((m) => Date.parse(m.postedAt)),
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

const messagesAt = (time) =>
  state.demos
    .flatMap((demo) => demo.messages.map((m) => ({ ...m, demo })))
    // 時刻は 5 分刻みなので、選んだ時刻の区切りに入るものまで含める
    .filter((m) => Date.parse(m.postedAt) <= time)
    .sort((a, b) => Date.parse(b.postedAt) - Date.parse(a.postedAt) || b.id.localeCompare(a.id));

const author = (m) => `${m.displayName ?? "主権者"}（${m.authorDemoCount ?? "？"}）`;

function meta(m) {
  return element("div", { className: "meta" },
    element("span", { textContent: timeFormat.format(Date.parse(m.postedAt)) }),
    element("span", { textContent: author(m) }),
    m.likes > 0 ? element("span", { textContent: `いいね ${m.likes}` }) : undefined,
    element("button", { type: "button", textContent: "通報", onclick: () => openReport(m) }));
}

function drawTimeline(messages) {
  const items = messages.map((m) =>
    element("li", { className: m.category },
      meta(m),
      element("p", { className: "text", textContent: m.text, onclick: () => map?.panTo(latLng(m.position)) }),
      state.demos.length > 1 ? element("div", { className: "meta", textContent: m.demo.title }) : undefined));
  if (items.length === 0) items.push(element("li", { className: "empty", textContent: "この時刻までのメッセージはありません。" }));
  const list = $("timeline");
  const top = list.scrollTop;
  list.replaceChildren(...items);
  list.scrollTop = top;
}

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

function openReport(message) {
  $("detail").close();
  stop();
  state.reporting = message;
  $("report-form").reset();
  $("report-error").textContent = "";
  $("report-text").textContent = message.text;
  $("report").showModal();
}

// MARK: 地図

const latLng = (p) => ({ lat: p.latitude, lng: p.longitude });

const svg = (body, size) => ({
  url: `data:image/svg+xml;charset=utf-8,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 40 40">${body}</svg>`)}`,
});
const demoIcon = () => ({
  ...svg('<rect x="2" y="2" width="36" height="36" rx="10" fill="#34c759" stroke="#fff" stroke-width="3"/><path d="M10 17v7h4l11 6V11l-11 6zM28 16a6 6 0 0 1 0 9" fill="#fff" stroke="#fff" stroke-width="2" stroke-linejoin="round"/>', 40),
  anchor: new google.maps.Point(20, 38),
});
const messageIcon = (category) => ({
  ...svg(`<path d="M6 8h28a3 3 0 0 1 3 3v15a3 3 0 0 1-3 3H18l-9 8v-8H6a3 3 0 0 1-3-3V11a3 3 0 0 1 3-3z" fill="${category === "urgent" ? "#d93025" : "#1a73e8"}" stroke="#fff" stroke-width="3"/>`, 30),
  anchor: new google.maps.Point(7, 27),
});

function createHeatLayer() {
  class HeatLayer extends google.maps.OverlayView {
    cells = [];
    canvas = element("canvas");

    onAdd() {
      this.canvas.style.position = "absolute";
      this.getPanes().overlayLayer.append(this.canvas);
    }

    onRemove() {
      this.canvas.remove();
    }

    draw() {
      const projection = this.getProjection();
      const bounds = this.getMap()?.getBounds();
      if (!projection || !bounds) return;
      const ne = projection.fromLatLngToDivPixel(bounds.getNorthEast());
      const sw = projection.fromLatLngToDivPixel(bounds.getSouthWest());
      const width = Math.ceil(ne.x - sw.x);
      const height = Math.ceil(sw.y - ne.y);
      if (width <= 0 || height <= 0) return;
      Object.assign(this.canvas.style, { left: `${sw.x}px`, top: `${ne.y}px`, width: `${width}px`, height: `${height}px` });
      // 半分の大きさで描いて引き伸ばす（ぼかしなので見た目は変わらない）
      this.canvas.width = Math.ceil(width / 2);
      this.canvas.height = Math.ceil(height / 2);
      if (this.cells.length === 0) return;
      const points = this.cells.map((c) => {
        const p = projection.fromLatLngToDivPixel(new google.maps.LatLng(latLng(c.center)));
        return { x: (p.x - sw.x) / 2, y: (p.y - ne.y) / 2, count: c.count };
      });
      const radius = radiusPixels(this.getMap().getZoom(), this.cells[0].center.latitude) / 2;
      const peak = Math.max(...this.cells.map((c) => c.count));
      const pixels = render(points, this.canvas.width, this.canvas.height, radius, peak);
      this.canvas.getContext("2d").putImageData(new ImageData(pixels, this.canvas.width, this.canvas.height), 0, 0);
    }
  }
  return new HeatLayer();
}

function drawMap(messages) {
  if (!map) return;
  for (const marker of markers.splice(0)) marker.setMap(null);
  for (const demo of state.demos) {
    const marker = new google.maps.Marker({ map, position: latLng(demo.startPoint), icon: demoIcon(), title: demo.title, zIndex: 3 });
    marker.addListener("click", () => showDemo(demo));
    markers.push(marker);
  }
  // 時刻のスライダーがあるので、アプリと違って古いものも地図に残す
  for (const m of messages) {
    const marker = new google.maps.Marker({ map, position: latLng(m.position), icon: messageIcon(m.category), title: m.text, zIndex: 2 });
    marker.addListener("click", () => showDetail("メッセージ", meta(m), element("p", { className: "text", textContent: m.text })));
    markers.push(marker);
  }
  heatLayer.cells = state.demos.flatMap((demo) => cellsAt(demo, state.time));
  heatLayer.draw();
}

function fitMap() {
  if (!map || state.demos.length === 0) return;
  const bounds = new google.maps.LatLngBounds();
  for (const demo of state.demos) bounds.extend(latLng(demo.startPoint));
  map.fitBounds(bounds);
  // デモが 1 つだけのときに、寄りすぎないようにする
  google.maps.event.addListenerOnce(map, "idle", () => map.getZoom() > 16 && map.setZoom(16));
}

function draw() {
  $("time").textContent = timeFormat.format(state.time);
  const messages = messagesAt(state.time + 5 * MINUTE - 1);
  drawTimeline(messages);
  drawMap(messages);
}

/** 地図を出せないときに、地図の場所で謝る */
function apologize() {
  $("map").replaceChildren(element("div", { className: "sorry", role: "alert" },
    element("p", { className: "face", textContent: "（´；ω；｀）" }),
    element("p", { textContent: "ごめんなさい……。今日の分の地図は、もう使い切ってしまいました……。" }),
    element("p", { textContent: "お財布がさみしくて、これ以上は出せないんです……。日本時間の夕方（16〜17時ごろ）にはまた出せるので、どうか見捨てないでください……。" }),
    element("p", { textContent: "タイムラインと通報は、今も使えます……。" })));
}

function loadMaps() {
  if (config.limited) return apologize();
  if (!config.mapsKey) return notice("地図の API キーが設定されていないため、地図は表示できません。");
  window.gm_authFailure = () => notice("地図を表示できません（API キーの設定を確認してください）。");
  window.initMap = () => {
    map = new google.maps.Map($("map"), {
      center: { lat: 35.6759, lng: 139.7448 }, zoom: 12,
      streetViewControl: false, fullscreenControl: false, mapTypeControl: false, clickableIcons: false,
    });
    heatLayer = createHeatLayer();
    heatLayer.setMap(map);
    map.addListener("idle", () => heatLayer.draw());
    fitMap();
    draw();
  };
  const src = `https://maps.googleapis.com/maps/api/js?key=${encodeURIComponent(config.mapsKey)}&language=ja&loading=async&callback=initMap`;
  document.head.append(element("script", { src, async: true }));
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
$("report-cancel").addEventListener("click", () => $("report").close());
$("report-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(event.target);
  const { demo, id } = state.reporting;
  try {
    await api("/public/reports", { demoId: demo.id, messageId: id, reason: form.get("reason"), detail: form.get("detail") || undefined });
    $("report").close();
    showDetail("通報しました", element("p", { textContent: "管理者が内容を確認します。" }));
  } catch {
    $("report-error").textContent = "送れませんでした。しばらくしてから、もう一度お試しください。";
  }
});
$("key-form").addEventListener("submit", (event) => {
  event.preventDefault();
  localStorage.setItem("devAccessKey", new FormData(event.target).get("key").trim());
  $("key").close();
  load();
});

config = await (await fetch("/config.json")).json();
$("date").value = state.date;
loadMaps();
await load();
// 開いたままでも、今日の分は新しくする
setInterval(async () => {
  if (state.date === today() && !document.hidden && !state.playing) await load();
}, MINUTE);
