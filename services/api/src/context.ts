import type { Verifier, DeviceRegistry } from "./attest/types.ts";
import type { Judge } from "./gemini.ts";
import type { Geocode } from "./geocode.ts";
import type { ObjectStore } from "./objects.ts";
import type { Store } from "./store.ts";

export interface Context {
  store: Store;
  /** 認証ログ（Object Lock） */
  logs: ObjectStore;
  /** ヒートマップ */
  heatmap: ObjectStore;
  verifiers: Verifier[];
  /** 再登録の判別。ローカル開発では省略できる */
  devices?: DeviceRegistry;
  tokenSecret: string;
  notify: (subject: string, message: string) => Promise<void>;
  now: () => number;
  /** 掲載の依頼の判定。鍵を設定していない環境は持たず、すべて人が確認する */
  judge?: Judge;
  geocode?: Geocode;
  /** false なら自動では掲載しない */
  autoPublish?: boolean;
  /** シミュレートされた位置を受け付ける（ローカル開発専用） */
  allowSimulatedLocation?: boolean;
  minAppVersion?: string;
}
