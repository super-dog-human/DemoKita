import XCTest
@testable import DemoCounterKit

/// ローカル開発サーバーを相手にした結合テスト。
///   cd services/api && ALLOW_SIMULATED=1 DEMOS=<今日のデモ> npm run dev
///   DEMOCOUNTER_URL=http://127.0.0.1:8787/v1 swift test
final class IntegrationTests: XCTestCase {
    func testJoinPostReportAndDelete() async throws {
        guard let text = ProcessInfo.processInfo.environment["DEMOCOUNTER_URL"], let url = URL(string: text) else {
            throw XCTSkip("DEMOCOUNTER_URL がないので省略")
        }
        func client() -> APIClient {
            let store = MemorySecretStore()
            return APIClient(baseURL: url, attestor: DevAttestor(store: store), store: store, appVersion: "1.0")
        }
        let a = client(), b = client()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        let today = formatter.string(from: .now)
        let demos = try await a.demos(from: today, to: today)
        let demo = try XCTUnwrap(demos.first)
        func here() -> LocationSample {
            LocationSample(latitude: demo.startPoint.latitude, longitude: demo.startPoint.longitude,
                           horizontalAccuracy: 5, capturedAt: .now, simulated: false, externalAccessory: false)
        }

        let joined = try await a.checkIn(demoId: demo.id, location: here())
        _ = try await b.checkIn(demoId: demo.id, location: here())
        let history = try await a.history()
        XCTAssertEqual(history, [joined])

        try await a.post(demoId: demo.id, text: "カイロがあると\n嬉しい", category: .info, location: here())
        // 参加していなくても読める
        let c = client()
        let visible = try await c.messages(demoId: demo.id)
        XCTAssertTrue(visible.contains { !$0.mine && $0.demoId == demo.id })
        try await c.deleteAccount()
        let seen = try await b.messages(demoId: demo.id)
        let message = try XCTUnwrap(seen.first { !$0.mine })
        XCTAssertEqual(message.text, "カイロがあると\n嬉しい")
        XCTAssertEqual(message.category, .info)
        XCTAssertEqual(message.authorDemoCount, 1)
        try await a.setHideDemoCount(true)
        let hidden = try await b.messages(demoId: demo.id)
        XCTAssertNil(hidden.first { $0.id == message.id }?.authorDemoCount)
        let profile = try await a.profile()
        XCTAssertTrue(profile.hideDemoCount)
        try await b.report(demoId: demo.id, messageId: message.id, reason: .spam)
        try await a.delete(demoId: demo.id, messageId: message.id)

        try await b.cancelCheckIn(demoId: demo.id)
        let remaining = try await b.history()
        XCTAssertTrue(remaining.isEmpty)
        _ = try await b.checkIn(demoId: demo.id, location: here())

        try await a.setDisplayName("テスト")
        try await a.setDisplayName(nil)
        _ = try await a.ping(demoId: demo.id, location: here())
        try await a.deleteAccount()
        try await b.deleteAccount()
    }

    func testDistanceFromStartPoint() {
        let demo = Demo(id: "a", title: "t", startAt: .now, endAt: .now,
                        startPoint: Point(latitude: 35.675888, longitude: 139.744858), radiusMeters: 500)
        XCTAssertEqual(demo.distance(to: demo.startPoint), 0, accuracy: 0.1)
        XCTAssertEqual(demo.distance(to: Point(latitude: 35.685888, longitude: 139.744858)), 1112, accuracy: 2)
    }

    func testDecodesDatesWithAndWithoutFraction() throws {
        let json = #"[{"demoId":"a","title":"t","joinedAt":"2027-03-07T03:05:00Z"},{"demoId":"b","title":"t","joinedAt":"2027-03-07T03:05:00.000Z"}]"#
        let items = try APIClient.decoder.decode([Participation].self, from: Data(json.utf8))
        XCTAssertEqual(items[0].joinedAt, items[1].joinedAt)
    }
}
