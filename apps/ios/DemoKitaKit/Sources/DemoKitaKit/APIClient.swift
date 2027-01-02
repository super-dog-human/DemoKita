import Foundation

public struct APIError: Error, Equatable, LocalizedError {
    public var status: Int
    public var code: String

    public var errorDescription: String? {
        switch code {
        case "not_event_day": tr("このデモの開催日ではありません")
        case "outside_area": tr("参加と投稿は、開始地点から 500m 以内でできます")
        case "low_accuracy": tr("位置の精度が足りません。空の見える場所でもう一度お試しください")
        case "stale_location": tr("位置の取得に時間がかかりました。端末の時刻を確認してもう一度お試しください")
        case "simulated_location": tr("シミュレートされた位置では参加できません")
        case "rejected_text": tr("この内容は投稿できません。禁止されている言葉や、電話番号・メールアドレス・URL は含められません")
        case "rate_limited": tr("投稿の間隔が短すぎます。少し待ってください")
        case "upgrade_required": tr("アプリを最新版に更新してください")
        case "not_joined": tr("参加すると利用できます")
        case "not_found": tr("見つかりませんでした")
        default: tr("通信に失敗しました（%@）", code)
        }
    }
}

/// アカウントを引き継ぐための値。iCloud キーチェーンで同期する
private struct Account: Codable, Equatable {
    var accountId: String
    var recoverySecret: String
}

/// この端末の鍵を含む登録情報。端末の外には出さない
private struct Credentials: Codable {
    var accountId: String
    var recoverySecret: String
    var keyId: String
}

private struct Token: Codable {
    var token: String
    var expiresAt: Date
}

/// 端末の登録とトークンの更新は、必要になったときに自動で行う
public actor APIClient {
    private let baseURL: URL
    private let attestor: Attestor
    private let store: SecretStore
    private let synced: SecretStore
    private let session: URLSession
    /// staging を使うための合言葉。production と Release ビルドでは使わない
    private let devAccessKey: String?
    private let appVersion: String
    private var token: Token?
    private var signingIn: Task<Token, Error>?

    public init(baseURL: URL, attestor: Attestor, store: SecretStore, synced: SecretStore, appVersion: String, devAccessKey: String? = nil, session: URLSession = .shared) {
        self.devAccessKey = devAccessKey
        self.baseURL = baseURL
        self.attestor = attestor
        self.store = store
        self.synced = synced
        // 引き継ぎに対応する前に登録した端末は、ここで同期の対象にする
        if synced.data(for: "account") == nil, let data = store.data(for: "credentials"),
           let account = try? Self.decoder.decode(Account.self, from: data) {
            synced.set(try? Self.encoder.encode(account), for: "account")
        }
        self.appVersion = appVersion
        self.session = session
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            // サーバーは秒の小数があるものとないものの両方を返す
            let style = Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))
            return try style.parse(text)
        }
        return decoder
    }()

    // MARK: - 公開する操作

    public func demos(from: String, to: String) async throws -> [Demo] {
        struct Response: Decodable { var demos: [Demo] }
        let response: Response = try await authorized("GET", "demos?from=\(from)&to=\(to)")
        return response.demos
    }

    // 位置をサーバーに送るのは、下の checkIn、ping、post だけ。
    // どれも会場の外の位置は、通信する前に止める（端末の外に出さない）
    private func requireInside(_ demo: Demo, _ location: LocationSample) throws {
        guard demo.contains(location) else { throw APIError(status: 0, code: "outside_area") }
    }

    public func checkIn(demo: Demo, location: LocationSample) async throws -> Participation {
        try requireInside(demo, location)
        let demoId = demo.id
        struct Body: Encodable {
            var challenge: String
            var demoId: String
            var location: LocationSample
        }
        func attempt() async throws -> Participation {
            let token = try await currentToken()
            return try await signed("demos/\(demoId)/checkin", token: token) {
                Body(challenge: $0, demoId: demoId, location: location)
            }
        }
        do {
            return try await attempt()
        } catch let error as APIError where error.code == "invalid_proof" {
            forgetToken()
            return try await attempt()
        }
    }

    public func leave(demoId: String) async throws {
        _ = try await send("POST", "demos/\(demoId)/leave", token: currentToken())
    }

    /// 参加中の位置を送る。会場の外、精度が悪い、古い位置のときは、何も送らずに nil を返す
    public func ping(demo: Demo, location: LocationSample) async throws -> Snapshot? {
        // 古い位置は、会場を出る前のものかもしれないので使わない
        guard demo.contains(location), location.horizontalAccuracy <= 100,
              -location.capturedAt.timeIntervalSinceNow <= 30 else { return nil }
        struct Body: Encodable { var location: LocationSample }
        return try await authorized("POST", "demos/\(demo.id)/ping", body: Body(location: location))
    }

    /// 開催日のデモの人数の分布と参加人数。参加していなくても取れる
    public func heatmap(demoId: String) async throws -> DemoSummary {
        try await authorized("GET", "demos/\(demoId)/heatmap")
    }

    public func messages(demoId: String) async throws -> [Message] {
        struct Response: Decodable { var messages: [Message] }
        let response: Response = try await authorized("GET", "demos/\(demoId)/messages")
        return response.messages.map { message in
            var message = message
            message.demoId = demoId
            return message
        }
    }

    public func timeline(demoId: String, only: TimelineKind? = nil, before: String? = nil) async throws -> TimelinePage {
        let query = [only.map { "only=\($0.rawValue)" }, before.map { "before=\($0)" }].compactMap { $0 }.joined(separator: "&")
        var page: TimelinePage = try await authorized("GET", "demos/\(demoId)/timeline" + (query.isEmpty ? "" : "?\(query)"))
        for index in page.messages.indices { page.messages[index].demoId = demoId }
        return page
    }

    public func post(demo: Demo, text: String, category: MessageCategory, location: LocationSample) async throws {
        try requireInside(demo, location)
        let demoId = demo.id
        struct Body: Encodable {
            var text: String
            var category: MessageCategory
            var location: LocationSample
        }
        let body = Body(text: text, category: category, location: location)
        let _: Message = try await authorized("POST", "demos/\(demoId)/messages", body: body)
    }

    public func delete(demoId: String, messageId: String) async throws {
        _ = try await send("DELETE", "demos/\(demoId)/messages/\(messageId)", token: currentToken())
    }

    public func setLike(demoId: String, messageId: String, liked: Bool) async throws -> LikeState {
        try await authorized(liked ? "PUT" : "DELETE", "demos/\(demoId)/messages/\(messageId)/like")
    }

    public func report(demoId: String, messageId: String, reason: ReportReason) async throws {
        let body = ["demoId": demoId, "messageId": messageId, "reason": reason.rawValue]
        _ = try await send("POST", "reports", body: Self.encoder.encode(body), token: currentToken())
    }

    /// このメッセージの投稿者を、自分には出さないようにする
    public func block(demoId: String, messageId: String) async throws {
        let body = ["demoId": demoId, "messageId": messageId]
        _ = try await send("POST", "blocks", body: Self.encoder.encode(body), token: currentToken())
    }

    public func unblockAll() async throws {
        _ = try await send("DELETE", "blocks", token: currentToken())
    }

    /// 掲載内容の修正を依頼する。changes は直したい項目だけ
    public func requestCorrection(demoId: String, url: String, changes: [String: String]) async throws -> SubmissionResult {
        struct Body: Encodable {
            var url: String
            var changes: [String: String]
        }
        struct Response: Decodable { var result: String }
        let body = try Self.encoder.encode(Body(url: url, changes: changes))
        // サーバーがページを読んで判定するので、長めに待つ
        let data = try await withFreshToken {
            try await self.send("POST", "demos/\(demoId)/corrections", body: body, token: $0, timeout: 75)
        }
        return SubmissionResult(server: try Self.decoder.decode(Response.self, from: data).result)
    }

    /// 掲載中のデモを運営者に報告する
    public func reportDemo(demoId: String, reason: String, detail: String?) async throws {
        struct Body: Encodable {
            var reason: String
            var detail: String?
        }
        let body = try Self.encoder.encode(Body(reason: reason, detail: detail))
        _ = try await withFreshToken {
            try await self.send("POST", "demos/\(demoId)/reports", body: body, token: $0)
        }
    }

    public func profile() async throws -> Profile {
        try await authorized("GET", "me")
    }

    public func setDisplayName(_ name: String?) async throws {
        // nil は匿名。JSON の null を明示して送る
        let body = try JSONSerialization.data(withJSONObject: ["displayName": name as Any? ?? NSNull()])
        _ = try await send("PATCH", "me", body: body, token: currentToken())
    }

    public func history() async throws -> [Participation] {
        struct Response: Decodable { var items: [Participation] }
        let response: Response = try await authorized("GET", "me/history")
        return response.items
    }

    public func deleteAccount() async throws {
        _ = try await send("DELETE", "me", token: currentToken())
        store.set(nil, for: "credentials")
        synced.set(nil, for: "account")
        forgetToken()
    }

    // MARK: - 認証

    private var credentials: Credentials? {
        get { store.data(for: "credentials").flatMap { try? Self.decoder.decode(Credentials.self, from: $0) } }
    }

    private var syncedAccount: Account? {
        synced.data(for: "account").flatMap { try? Self.decoder.decode(Account.self, from: $0) }
    }

    /// 引き継ぎ先のアカウント。同期された値を、この端末の値より優先する
    private var recoverable: Account? {
        syncedAccount ?? credentials.map { Account(accountId: $0.accountId, recoverySecret: $0.recoverySecret) }
    }

    private func save(_ credentials: Credentials) throws {
        store.set(try Self.encoder.encode(credentials), for: "credentials")
        let account = Account(accountId: credentials.accountId, recoverySecret: credentials.recoverySecret)
        if syncedAccount != account { synced.set(try Self.encoder.encode(account), for: "account") }
    }

    private func forgetToken() {
        token = nil
        store.set(nil, for: "token")
    }

    private func currentToken() async throws -> String {
        if token == nil {
            token = store.data(for: "token").flatMap { try? Self.decoder.decode(Token.self, from: $0) }
        }
        if let token, token.expiresAt > Date.now.addingTimeInterval(30) { return token.token }
        // 同時に呼ばれても、登録とログインは 1 回だけにする
        if let signingIn { return try await signingIn.value.token }
        let task = Task { try await signIn() }
        signingIn = task
        defer { signingIn = nil }
        let new = try await task.value
        token = new
        store.set(try Self.encoder.encode(new), for: "token")
        return new.token
    }

    private func signIn() async throws -> Token {
        if credentials == nil { try await register(recovering: recoverable) }
        do {
            return try await createSession()
        } catch AttestorError.keyUnavailable {
            try await register(recovering: recoverable)
            return try await createSession()
        } catch let error as APIError where error.code == "invalid_proof" {
            // 別の端末に引き継いで鍵が無効になったか、サーバー側にアカウントがない
            try await register(recovering: recoverable)
            return try await createSession()
        }
    }

    private func createSession() async throws -> Token {
        struct Body: Encodable {
            var challenge: String
            var accountId: String
        }
        guard let accountId = credentials?.accountId else { throw AttestorError.keyUnavailable }
        return try await signed("sessions", token: nil) { Body(challenge: $0, accountId: accountId) }
    }

    private func register(recovering old: Account?) async throws {
        do {
            try await sendRegistration(recovering: old)
        } catch let error as APIError where error.code == "recovery_failed" {
            // 引き継ぐアカウントがない（退会済みなど）。新しく登録する
            store.set(nil, for: "credentials")
            synced.set(nil, for: "account")
            try await sendRegistration(recovering: nil)
        }
    }

    private func sendRegistration(recovering old: Account?) async throws {
        struct Recovery: Encodable {
            var accountId: String
            var secret: String
        }
        struct Body: Encodable {
            var challenge: String
            var provider: String
            var keyId: String
            var attestation: String
            var deviceToken: String?
            var recovery: Recovery?
        }
        struct Response: Decodable {
            var accountId: String
            var recoverySecret: String
        }
        let challenge = try await newChallenge()
        let key = try await attestor.register(challenge: challenge)
        let body = Body(
            challenge: challenge, provider: attestor.provider, keyId: key.keyId,
            attestation: key.attestation.base64EncodedString(), deviceToken: await attestor.deviceToken(),
            recovery: old.map { Recovery(accountId: $0.accountId, secret: $0.recoverySecret) })
        let data = try await send("POST", "devices", body: Self.encoder.encode(body))
        let response = try Self.decoder.decode(Response.self, from: data)
        try save(Credentials(accountId: response.accountId, recoverySecret: response.recoverySecret, keyId: key.keyId))
    }

    private func newChallenge() async throws -> String {
        struct Response: Decodable { var challenge: String }
        return try Self.decoder.decode(Response.self, from: await send("POST", "challenge")).challenge
    }

    // MARK: - 通信

    private func signed<Body: Encodable, Result: Decodable>(
        _ path: String, token: String?, _ makeBody: (String) -> Body
    ) async throws -> Result {
        let body = try Self.encoder.encode(makeBody(try await newChallenge()))
        guard let keyId = credentials?.keyId else { throw AttestorError.keyUnavailable }
        let proof = try await attestor.sign(body: body, keyId: keyId)
        let data = try await send("POST", path, body: body, token: token, proof: proof.base64EncodedString())
        return try Self.decoder.decode(Result.self, from: data)
    }

    private func authorized<Result: Decodable>(_ method: String, _ path: String) async throws -> Result {
        try Self.decoder.decode(Result.self, from: await withFreshToken { try await self.send(method, path, token: $0) })
    }

    private func authorized<Body: Encodable, Result: Decodable>(_ method: String, _ path: String, body: Body) async throws -> Result {
        let encoded = try Self.encoder.encode(body)
        return try Self.decoder.decode(Result.self, from: await withFreshToken {
            try await self.send(method, path, body: encoded, token: $0)
        })
    }

    /// トークンがサーバーに拒否されたら、一度だけ取り直す
    private func withFreshToken(_ request: (String) async throws -> Data) async throws -> Data {
        do {
            return try await request(try await currentToken())
        } catch let error as APIError where error.code == "invalid_proof" {
            forgetToken()
            return try await request(try await currentToken())
        }
    }

    private func send(_ method: String, _ path: String, body: Data? = nil, token: String? = nil, proof: String? = nil, timeout: TimeInterval = 15) async throws -> Data {
        var request = URLRequest(url: URL(string: "\(baseURL.absoluteString)/\(path)")!, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("ios", forHTTPHeaderField: "X-Platform")
        request.setValue(appVersion, forHTTPHeaderField: "X-App-Version")
        if let devAccessKey { request.setValue(devAccessKey, forHTTPHeaderField: "X-Dev-Access-Key") }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let proof { request.setValue(proof, forHTTPHeaderField: "X-Integrity-Proof") }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Failure: Decodable { var code: String }
            throw APIError(status: status, code: (try? Self.decoder.decode(Failure.self, from: data))?.code ?? "http_\(status)")
        }
        return data
    }
}
