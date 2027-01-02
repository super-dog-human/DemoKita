export interface AttestedKey {
  /** PEM 形式の公開鍵 */
  publicKey: string;
}

export interface Verifier {
  readonly provider: string;
  readonly platform: "ios" | "android";
  /** clientDataHash は、アプリが attestKey に渡した値（通常は challenge の SHA256） */
  verifyAttestation(input: { keyId: string; attestation: Buffer; clientDataHash: Buffer }): Promise<AttestedKey>;
  /** 署名が正しければ、新しいカウンターを返す */
  verifyAssertion(input: { assertion: Buffer; body: Buffer; publicKey: string }): Promise<{ counter: number }>;
}

export interface DeviceRegistry {
  /** 本物の端末の、このアプリ（と拡張機能）が作ったトークンでなければ例外にする */
  validate(deviceToken: string): Promise<void>;
  /** この端末が登録済みだったかを返し、登録済みの印を付ける */
  markRegistered(deviceToken: string): Promise<{ wasRegistered: boolean }>;
}
