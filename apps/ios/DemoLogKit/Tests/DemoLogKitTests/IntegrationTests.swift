import XCTest
@testable import DemoLogKit

/// ローカル開発サーバーを相手にした結合テスト。
///   cd services/api && ALLOW_SIMULATED=1 DEMOS=<今日のデモ> npm run dev
///   DEMOLOG_URL=http://127.0.0.1:8787/v1 swift test
final class IntegrationTests: XCTestCase {
    func testJoinPostReportAndDelete() async throws {
        guard let text = ProcessInfo.processInfo.environment["DEMOLOG_URL"], let url = URL(string: text) else {
            throw XCTSkip("DEMOLOG_URL がないので省略")
        }
        func client() -> APIClient {
            let store = MemorySecretStore()
            return APIClient(baseURL: url, attestor: DevAttestor(store: store), store: store, synced: MemorySecretStore(), appVersion: "1.0")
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

        let joined = try await a.checkIn(demo: demo, location: here())
        _ = try await b.checkIn(demo: demo, location: here())
        let history = try await a.history()
        XCTAssertEqual(history, [joined])

        try await a.post(demo: demo, text: "カイロがあると\n嬉しい", category: .info, location: here())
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

        try await b.leave(demoId: demo.id)
        let left = try await b.history()
        XCTAssertNotNil(left.first?.leftAt)
        let back = try await b.checkIn(demo: demo, location: here())
        XCTAssertNil(back.leftAt)

        try await a.setDisplayName("テスト")
        try await a.setDisplayName(nil)
        _ = try await a.ping(demo: demo, location: here())
        try await a.deleteAccount()
        try await b.deleteAccount()
    }

    /// iCloud キーチェーンの同期は、同じ保存先を 2 台で使うことで代える
    func testAccountMovesBetweenDevices() async throws {
        guard let text = ProcessInfo.processInfo.environment["DEMOLOG_URL"], let url = URL(string: text) else {
            throw XCTSkip("DEMOLOG_URL がないので省略")
        }
        let synced = MemorySecretStore()
        func device() -> APIClient {
            let store = MemorySecretStore()
            return APIClient(baseURL: url, attestor: DevAttestor(store: store), store: store, synced: synced, appVersion: "1.0")
        }
        let old = device()
        try await old.setDisplayName("引き継ぎ")
        let new = device()
        let moved = try await new.profile()
        XCTAssertEqual(moved.displayName, "引き継ぎ")
        // 古い端末も、鍵を取り直して同じアカウントを使える
        let back = try await old.profile()
        XCTAssertEqual(back.displayName, "引き継ぎ")
        // 退会した後は、別のアカウントになる
        try await new.deleteAccount()
        let fresh = try await device().profile()
        XCTAssertNil(fresh.displayName)
    }

    /// 会場の外の位置は、通信しない。つながらない宛先なので、通信すれば別のエラーになる
    func testLocationOutsideVenueIsNeverSent() async throws {
        let store = MemorySecretStore()
        let client = APIClient(baseURL: URL(string: "http://127.0.0.1:1/v1")!, attestor: DevAttestor(store: store),
                               store: store, synced: MemorySecretStore(), appVersion: "1.0")
        let demo = Demo(id: "a", title: "t", startAt: .now, endAt: .now,
                        startPoint: Point(latitude: 35.675888, longitude: 139.744858), radiusMeters: 500)
        func sample(north: Double, accuracy: Double = 5, age: TimeInterval = 0) -> LocationSample {
            LocationSample(latitude: demo.startPoint.latitude + north, longitude: demo.startPoint.longitude,
                           horizontalAccuracy: accuracy, capturedAt: Date(timeIntervalSinceNow: -age),
                           simulated: false, externalAccessory: false)
        }
        // 約 560m 北は外
        let outside = sample(north: 0.005)
        for location in [outside, sample(north: 0, accuracy: 200), sample(north: 0, age: 60)] {
            let snapshot = try await client.ping(demo: demo, location: location)
            XCTAssertNil(snapshot)
        }
        do {
            _ = try await client.checkIn(demo: demo, location: outside)
            XCTFail()
        } catch { XCTAssertEqual((error as? APIError)?.code, "outside_area") }
        do {
            try await client.post(demo: demo, text: "a", category: .info, location: outside)
            XCTFail()
        } catch { XCTAssertEqual((error as? APIError)?.code, "outside_area") }
        // 中の位置は送ろうとする（つながらないので失敗する）
        do {
            _ = try await client.ping(demo: demo, location: sample(north: 0.001))
            XCTFail()
        } catch { XCTAssertNil(error as? APIError) }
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
