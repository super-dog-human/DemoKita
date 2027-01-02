// 住所から緯度経度を引く（国土地理院の住所検索）。番地まである住所だけを受け付ける
import type { Point } from "./geo.ts";

export type Geocode = (address: string) => Promise<Point | undefined>;

// 市区町村や町の代表点は、参加できる範囲（半径 500m）を外すことがある
const HAS_NUMBER = /[0-9０-９一二三四五六七八九十]+\s*(丁目|番|号|[-‐−ー－]\s*[0-9０-９])/;

export function gsiGeocode(send: typeof fetch = fetch): Geocode {
  return async (address) => {
    if (!HAS_NUMBER.test(address)) return undefined;
    const response = await send(`https://msearch.gsi.go.jp/address-search/AddressSearch?q=${encodeURIComponent(address)}`, {
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return undefined;
    const found = (await response.json()) as { geometry?: { coordinates?: [number, number] }; properties?: { title?: string } }[];
    const first = found[0];
    const [longitude, latitude] = first?.geometry?.coordinates ?? [];
    // 見つからないと、町名までの結果が返る。番地や丁目まで一致したものだけを使う
    if (latitude === undefined || longitude === undefined || !HAS_NUMBER.test(first?.properties?.title ?? "")) return undefined;
    return { latitude, longitude };
  };
}
