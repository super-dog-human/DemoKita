import XCTest

/// ローカル開発サーバー（ALLOW_SIMULATED=1、今日のデモを登録）と、
/// デモの開始地点に合わせたシミュレータの位置が必要
final class FlowTests: XCTestCase {
    @MainActor
    func testJoinAndPost() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-consented", "NO"]
        app.launch()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        shot(app, "1-consent")
        XCTAssertTrue(app.buttons["agree"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["-consented", "YES"]
        app.launch()

        // 実機で LAN の開発サーバーにつなぐときは、初回に許可が要る
        for label in ["許可", "Allow"] {
            let allow = board.buttons[label]
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
                app.terminate()
                app.launch()
                break
            }
        }

        app.tabBars.buttons["参加記録"].tap()
        let join = app.buttons["join"]
        XCTAssertTrue(join.waitForExistence(timeout: 15), "今日のデモが表示されない")
        join.tap()
        // システムの許可ダイアログは端末の言語で表示される
        for label in ["アプリの使用中は許可", "Allow While Using App"] {
            let allow = board.buttons[label]
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
                break
            }
        }
        let joined = app.staticTexts["参加認証しました"]
        XCTAssertTrue(joined.waitForExistence(timeout: 20), "参加認証できない")
        shot(app, "2-record")

        app.tabBars.buttons["タイムライン"].tap()
        let field = app.textFields["messageField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Hello")
        app.buttons["送信"].tap()
        XCTAssertTrue(app.staticTexts["Hello"].waitForExistence(timeout: 10), "投稿が表示されない")
        shot(app, "3-timeline")

        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "送信後にキーボードが閉じない")
        app.tabBars.buttons["マップ"].tap()
        XCTAssertTrue(app.staticTexts["参加中: 今日のテストデモ"].waitForExistence(timeout: 10), "マップに切り替わらない")
        sleep(8)
        shot(app, "4-map")
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
