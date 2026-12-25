import CryptoKit
import Foundation

/// 端末の鍵と署名。本番は App Attest
public protocol Attestor: Sendable {
    var provider: String { get }
    /// 新しい鍵を作り、鍵 ID と証明を返す
    func register(challenge: String) async throws -> (keyId: String, attestation: Data)
    /// リクエスト本文に署名する
    func sign(body: Data, keyId: String) async throws -> Data
    /// 再登録の判別に使う OS 発行の値
    func deviceToken() async -> String?
}

public enum AttestorError: Error {
    /// 保存してある鍵が使えない（再インストールなど）。登録し直す
    case keyUnavailable
    case unsupported
}

#if os(iOS)
import DeviceCheck

public struct AppAttestor: Attestor {
    public let provider = "appattest"
    public init() {}

    public func register(challenge: String) async throws -> (keyId: String, attestation: Data) {
        let service = DCAppAttestService.shared
        guard service.isSupported else { throw AttestorError.unsupported }
        let keyId = try await service.generateKey()
        let attestation = try await service.attestKey(keyId, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))
        return (keyId, attestation)
    }

    public func sign(body: Data, keyId: String) async throws -> Data {
        do {
            return try await DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: Data(SHA256.hash(data: body)))
        } catch let error as DCError where error.code == .invalidKey || error.code == .invalidInput {
            throw AttestorError.keyUnavailable
        }
    }

    public func deviceToken() async -> String? {
        guard DCDevice.current.isSupported else { return nil }
        return try? await DCDevice.current.generateToken().base64EncodedString()
    }
}
#endif

#if DEBUG
/// ローカル開発用サーバーだけが受け付ける方式。App Attest が使えない環境で動かすためのもので、
/// 端末やアプリが本物であることは何も示さない
public struct DevAttestor: Attestor {
    public let provider = "dev"
    private let store: SecretStore

    public init(store: SecretStore) {
        self.store = store
    }

    public func register(challenge: String) async throws -> (keyId: String, attestation: Data) {
        let key = P256.Signing.PrivateKey()
        store.set(key.rawRepresentation, for: "dev.key")
        let publicKey = key.publicKey.x963Representation
        return (Data(SHA256.hash(data: publicKey)).base64EncodedString(), publicKey)
    }

    public func sign(body: Data, keyId: String) async throws -> Data {
        guard let raw = store.data(for: "dev.key") else { throw AttestorError.keyUnavailable }
        let key = try P256.Signing.PrivateKey(rawRepresentation: raw)
        let next = store.data(for: "dev.counter").map { $0.reduce(0) { $0 << 8 | UInt32($1) } + 1 } ?? 1
        let counter = withUnsafeBytes(of: next.bigEndian) { Data($0) }
        store.set(counter, for: "dev.counter")
        return counter + (try key.signature(for: counter + body).derRepresentation)
    }

    public func deviceToken() async -> String? { nil }
}
#endif
