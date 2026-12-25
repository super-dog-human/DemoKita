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

        // システムの許可ダイアログは端末の言語で表示される
        for label in ["アプリの使用中は許可", "Allow While Using App"] {
            let allow = board.buttons[label]
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
                break
            }
        }
        let demoPin = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "デモ: ")).firstMatch
        XCTAssertTrue(demoPin.waitForExistence(timeout: 15), "今日のデモのピンがない")
        sleep(4)
        shot(app, "1-map-before-join")
        app.tabBars.buttons["タイムライン"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "近くのデモのメッセージです")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["messageField"].exists, "参加前は投稿欄を出さない")
        shot(app, "1-timeline-before-join")
        app.tabBars.buttons["マップ"].tap()
        demoPin.tap()
        let join = app.buttons["join"]
        XCTAssertTrue(join.waitForExistence(timeout: 10), "デモの詳細が開かない")
        shot(app, "2-demo")
        join.tap()
        let joined = app.staticTexts["参加中です"]
        XCTAssertTrue(joined.waitForExistence(timeout: 20), "参加認証できない")
        shot(app, "3-joined")
        dismissSheet(app)

        app.tabBars.buttons["タイムライン"].tap()
        let field = app.textFields["messageField"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Hello")
        app.buttons["送信"].tap()
        let posted = app.buttons.containing(.staticText, identifier: "Hello").firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 10), "投稿が表示されない")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "送信後にキーボードが閉じない")
        shot(app, "4-timeline")
        XCTAssertTrue(app.staticTexts["匿名（1）さんがデモに参加しました"].firstMatch.waitForExistence(timeout: 10), "参加のお知らせがない")
        posted.tap()
        let more = app.buttons["その他"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "メッセージの詳細が開かない")
        shot(app, "5-message")
        more.tap()
        XCTAssertTrue(app.buttons["削除"].waitForExistence(timeout: 5), "メニューに削除がない")
        // メニューの外を押して閉じる
        app.navigationBars["メッセージ"].staticTexts["メッセージ"].tap()
        XCTAssertTrue(app.buttons["削除"].waitForNonExistence(timeout: 5))
        dismissSheet(app)

        app.tabBars.buttons["マップ"].tap()
        XCTAssertTrue(app.staticTexts["参加中: 今日のテストデモ"].waitForExistence(timeout: 10), "マップに切り替わらない")
        sleep(8)
        shot(app, "6-map")

        app.buttons["設定"].tap()
        let toggle = app.switches["参加回数を隠す"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "設定が開かない")
        shot(app, "8-settings")
        dismissSheet(app)
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5), "下スワイプで閉じない")

        app.tabBars.buttons["参加記録"].tap()
        XCTAssertTrue(app.staticTexts["今日のテストデモ"].waitForExistence(timeout: 5))
        shot(app, "7-record")
    }

    /// シートの上端を下へ引いて閉じる
    @MainActor
    private func dismissSheet(_ app: XCUIApplication) {
        let bar = app.navigationBars.allElementsBoundByIndex.last!
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
    }

    @MainActor
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
