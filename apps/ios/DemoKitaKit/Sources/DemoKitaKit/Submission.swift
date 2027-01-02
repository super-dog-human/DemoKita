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
/// アプリが取ったトークンがキーチェーンにあれば借りる（1 年使える）。アプリを開いていなければ、
/// DeviceCheck のトークンで本物の端末であることを示す
public struct Submitter: Sendable {
    private let baseURL: URL
    private let store: SecretStore
    private let appVersion: String
    private let devAccessKey: String?
    private let deviceToken: @Sendable () async -> Data?
    private let session: URLSession

    public init(baseURL: URL, store: SecretStore, appVersion: String, devAccessKey: String? = nil,
                deviceToken: @escaping @Sendable () async -> Data?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.store = store
        self.appVersion = appVersion
        self.devAccessKey = devAccessKey
        self.deviceToken = deviceToken
        self.session = session
    }

    public func submit(_ url: URL) async -> SubmissionResult {
        struct Token: Decodable { var token: String }
        if let data = store.data(for: "submitToken") ?? store.data(for: "token"), let token = try? JSONDecoder().decode(Token.self, from: data) {
            let result = await send(url, headers: ["Authorization": "Bearer \(token.token)"])
            if result != .signInNeeded { return result }
        }
        guard let device = await deviceToken() else { return .signInNeeded }
        return await send(url, headers: ["X-Device-Token": device.base64EncodedString(), "X-Share-Id": shareId()])
    }

    /// 1 日の件数を数え、悪用を止めるための、この端末だけの識別子
    private func shareId() -> String {
        if let data = store.data(for: "shareId"), let id = String(data: data, encoding: .utf8) { return id }
        let id = UUID().uuidString.lowercased()
        store.set(Data(id.utf8), for: "shareId")
        return id
    }

    private func send(_ url: URL, headers: [String: String]) async -> SubmissionResult {
        struct Response: Decodable { var result: String }
        // サーバーがページを読んで判定するので、長めに待つ
        var request = URLRequest(url: URL(string: "\(baseURL.absoluteString)/submissions")!, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(["url": url.absoluteString])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ios", forHTTPHeaderField: "X-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-App-Version")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let devAccessKey { request.setValue(devAccessKey, forHTTPHeaderField: "X-Dev-Access-Key") }
        guard let (body, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return .failed }
        if status == 401 { return .signInNeeded }
        if status == 429 { return .tooMany }
        guard (200..<300).contains(status), let result = try? JSONDecoder().decode(Response.self, from: body).result else { return .failed }
        return SubmissionResult(server: result)
    }
}
