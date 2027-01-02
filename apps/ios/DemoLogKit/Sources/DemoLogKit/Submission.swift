import Foundation

public enum SubmissionResult: Equatable, Sendable {
    case published, review, rejected
    /// アプリを開いてログインし直す必要がある
    case signInNeeded
    case tooMany, failed

    init(server result: String) {
        switch result {
        case "published": self = .published
        case "rejected": self = .rejected
        default: self = .review
        }
    }
}

/// 共有シート（Share Extension）から、デモの告知の URL を送る。
/// 端末の本物確認は拡張機能ではできないので、アプリが取ったトークンをキーチェーンから借りる（30 日使える）
public struct Submitter: Sendable {
    private let baseURL: URL
    private let store: SecretStore
    private let appVersion: String
    private let devAccessKey: String?
    private let session: URLSession

    public init(baseURL: URL, store: SecretStore, appVersion: String, devAccessKey: String? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.store = store
        self.appVersion = appVersion
        self.devAccessKey = devAccessKey
        self.session = session
    }

    public func submit(_ url: URL) async -> SubmissionResult {
        struct Token: Decodable { var token: String }
        struct Response: Decodable { var result: String }
        guard let data = store.data(for: "submitToken") ?? store.data(for: "token"), let token = try? JSONDecoder().decode(Token.self, from: data) else {
            return .signInNeeded
        }
        // サーバーがページを読んで判定するので、長めに待つ
        var request = URLRequest(url: URL(string: "\(baseURL.absoluteString)/submissions")!, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(["url": url.absoluteString])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ios", forHTTPHeaderField: "X-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-App-Version")
        request.setValue("Bearer \(token.token)", forHTTPHeaderField: "Authorization")
        if let devAccessKey { request.setValue(devAccessKey, forHTTPHeaderField: "X-Dev-Access-Key") }
        guard let (body, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .failed }
        if status == 401 { return .signInNeeded }
        if status == 429 { return .tooMany }
        guard (200..<300).contains(status), let result = try? JSONDecoder().decode(Response.self, from: body).result else { return .failed }
        return SubmissionResult(server: result)
    }
}
