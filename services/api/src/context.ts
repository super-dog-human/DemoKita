import type { Verifier, DeviceRegistry } from "./attest/types.ts";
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
  /** シミュレートされた位置を受け付ける（ローカル開発専用） */
  allowSimulatedLocation?: boolean;
  minAppVersion?: string;
}
