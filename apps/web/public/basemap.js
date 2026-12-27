// 地図の見た目。国土地理院の最適化ベクトルタイル（試験公開）を、白黒の淡い色で描く。
// https://github.com/gsi-cyberjapan/optimal_bvmap
// ここでの zoom は MapLibre のもので、Leaflet の zoom より 1 小さい

const TILES = "pmtiles://https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles/{z}/{x}/{y}";

const LAND = "#f4f4f2";
const WATER = "#d3d7da";
const FONT = ["NotoSansJP-Regular"];

/** 文字を出す項目（注記分類コード）。ここにないもの（神社・寺院・史跡・植生など）は出さない */
const PLACES = [110, 140, 210, 220]; // 市区町村、都道府県、町名、集落
const NATURE = [321, 322, 344, 345, 351, 352]; // 湖、河川、海、湾、列島、島
const FACILITIES = [
  422, 441, // 鉄道駅、空港
  534, 870, // 公園
  611, 612, 621, 3205, 3206, 880, 881, // 国の機関、都道府県庁、区市町村役場
  681, // その他の主要な建物
  883, 3241, // 警察
];
const ROADS = [411]; // 道路名

const code = (codes) => ["in", ["get", "vt_code"], ["literal", codes]];
/** 詳しい縮尺のデータは 1 つのタイルにまとまっているので、縮尺に合うものだけを出す */
const atZoom = (filter) => ["step", ["zoom"], filter,
  16, ["all", ["in", ["get", "vt_flag17"], ["literal", [0, 1]]], filter],
  17, ["all", ["in", ["get", "vt_flag17"], ["literal", [1, 2]]], filter]];

const layer = (id, type, sourceLayer, rest) => ({ id, type, source: "gsi", "source-layer": sourceLayer, ...rest });
const line = (id, sourceLayer, color, width, rest = {}) =>
  layer(id, "line", sourceLayer, { paint: { "line-color": color, "line-width": width }, ...rest });

/** 主な道路は太く */
const major = ["in", ["get", "vt_rdctg"], ["literal", ["国道", "都道府県道", "主要道路", "高速自動車国道等"]]];
const roadWidth = (scale) => ["interpolate", ["exponential", 1.6], ["zoom"],
  10, ["case", major, scale * 1.2, scale * 0.4],
  14, ["case", major, scale * 5, scale * 2],
  18, ["case", major, scale * 28, scale * 14]];
const underground = ["in", ["get", "vt_railstate"], ["literal", ["地下", "トンネル"]]];

const label = (id, codes, { size = 12, color = "#555", geometry = "Point", ...layout } = {}) =>
  layer(id, "symbol", "Anno", {
    filter: atZoom(["all", ["==", ["geometry-type"], geometry], code(codes)]),
    layout: { "text-field": ["get", "vt_text"], "text-font": FONT, "text-size": size, ...layout },
    paint: { "text-color": color, "text-halo-color": "#fff", "text-halo-width": 1.5 },
  });

export const basemapStyle = () => ({
  version: 8,
  glyphs: "https://gsi-cyberjapan.github.io/optimal_bvmap/glyphs/{fontstack}/{range}.pbf",
  sources: {
    gsi: {
      type: "vector",
      tiles: [TILES],
      minzoom: 4,
      maxzoom: 16,
      attribution: '<a href="https://github.com/gsi-cyberjapan/optimal_bvmap" target="_blank" rel="noopener">国土地理院最適化ベクトルタイル</a>',
    },
  },
  layers: [
    // 8 未満の縮尺のデータは海の面を持たないので、背景を海の色にして陸を重ねる
    { id: "background", type: "background", paint: { "background-color": ["step", ["zoom"], WATER, 8, LAND] } },
    layer("land", "fill", "AdmArea", { maxzoom: 8, paint: { "fill-color": LAND } }),
    layer("water", "fill", "WA", { paint: { "fill-color": WATER } }),
    line("river", "RvrCL", WATER, 1),
    line("coast", "Cstline", "#b4babf", 0.6),
    line("boundary", "AdmBdry", "#b8b8b8", 0.8, { paint: { "line-color": "#b8b8b8", "line-width": 0.8, "line-dasharray": [4, 2] } }),
    layer("building", "fill", "BldA", { minzoom: 14, paint: { "fill-color": "#e6e6e3", "fill-outline-color": "#d6d6d2" } }),
    line("road-edge", "RdCL", "#cfcfcb", roadWidth(1.3), { minzoom: 10 }),
    line("road", "RdCL", "#fff", roadWidth(1), { minzoom: 10 }),
    line("rail", "RailCL", "#9a9a9a", ["interpolate", ["linear"], ["zoom"], 8, 0.6, 16, 2.5], { filter: ["!", underground] }),
    label("road-name", ROADS, { size: 11, color: "#777", geometry: "LineString", "symbol-placement": "line" }),
    label("nature", NATURE, { color: "#6d7880" }),
    label("facility", FACILITIES, { size: 12, color: "#444" }),
    label("place", PLACES, { size: 13, color: "#333" }),
  ],
});
