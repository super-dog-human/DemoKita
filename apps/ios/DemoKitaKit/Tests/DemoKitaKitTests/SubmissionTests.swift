import XCTest
@testable import DemoKitaKit

private final class Stub: URLProtocol {
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"result":"review"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class SubmissionTests: XCTestCase {
    func testSendsDeviceTokenWithoutAccount() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        let store = MemorySecretStore()
        store.set(Data(#"{"token":"app"}"#.utf8), for: "token")
        func submitter(_ device: Data?) -> Submitter {
            Submitter(baseURL: URL(string: "https://example.com/v1")!, store: store, appVersion: "1",
                      deviceToken: { device }, session: URLSession(configuration: configuration))
        }
        let page = URL(string: "https://example.org/a")!

        let first = await submitter(Data("device".utf8)).submit(page)
        let second = await submitter(Data("device".utf8)).submit(page)
        XCTAssertEqual([first, second], [.review, .review])
        XCTAssertTrue(Stub.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
        // 識別子は 1 回作って使い回す
        XCTAssertEqual(Set(Stub.requests.compactMap { $0.value(forHTTPHeaderField: "X-Share-Id") }).count, 1)

        let unsupported = await submitter(nil).submit(page)
        XCTAssertEqual(unsupported, .failed)
        XCTAssertEqual(Stub.requests.count, 2)
    }
}
