import XCTest
@testable import DemoKitaKit

private final class Stub: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        // アプリのトークンは期限切れ、DeviceCheck の依頼は受け付ける
        let status = request.value(forHTTPHeaderField: "Authorization") == nil ? 200 : 401
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"result":"review"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class SubmissionTests: XCTestCase {
    func testFallsBackToDeviceCheck() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        let store = MemorySecretStore()
        store.set(Data(#"{"token":"old"}"#.utf8), for: "submitToken")
        func submitter(_ device: Data?) -> Submitter {
            Submitter(baseURL: URL(string: "https://example.com/v1")!, store: store, appVersion: "1",
                      deviceToken: { device }, session: URLSession(configuration: configuration))
        }
        let page = URL(string: "https://example.org/a")!

        let first = await submitter(Data("device".utf8)).submit(page)
        let second = await submitter(Data("device".utf8)).submit(page)
        XCTAssertEqual([first, second], [.review, .review])
        let shared = Stub.requests.filter { $0.value(forHTTPHeaderField: "X-Device-Token") != nil }
        XCTAssertEqual(shared.count, 2)
        // 識別子は 1 回作って使い回す
        XCTAssertEqual(Set(shared.compactMap { $0.value(forHTTPHeaderField: "X-Share-Id") }).count, 1)

        let unsupported = await submitter(nil).submit(page)
        XCTAssertEqual(unsupported, .signInNeeded)
    }
}
