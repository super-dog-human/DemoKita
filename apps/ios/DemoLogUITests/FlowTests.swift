import XCTest

/// ローカル開発サーバー（ALLOW_SIMULATED=1、今日のデモを登録）と、
/// デモの開始地点に合わせたシミュレータの位置が必要
final class FlowTests: XCTestCase {
    @MainActor
    func testJoinAndPost() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-consentedV2", "NO", "-AppleLanguages", "(ja)"]
        app.launch()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        shot(app, "1-consent")
        XCTAssertTrue(app.buttons["agree"].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments = ["-consentedV2", "YES", "-AppleLanguages", "(ja)"]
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
        let demoPin = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "デモ: 今日のテストデモ")).firstMatch
        XCTAssertTrue(demoPin.waitForExistence(timeout: 15), "今日のデモのピンがない")
        sleep(4)
        shot(app, "1-map-before-join")
        app.buttons["地図の表示"].tap()
        XCTAssertTrue(app.switches["ヒートマップ"].waitForExistence(timeout: 5), "参加前にもヒートマップを切り替えられる")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        sleep(1)
        XCTAssertFalse(app.buttons["タイムライン"].isEnabled, "参加前はタイムラインを選べない")
        // 地図の下のボタンから、今日のデモの一覧を開いて詳細へ
        let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "今日のデモ（")).firstMatch
        list.tap()
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH %@", "今日のデモ（")).firstMatch.waitForExistence(timeout: 10), "一覧が出ない")
        shot(app, "1-list")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "今日のテストデモ、")).firstMatch.tap()
        let join = app.buttons["join"]
        XCTAssertTrue(join.waitForExistence(timeout: 10), "デモの詳細が開かない")
        shot(app, "2-demo")
        join.tap()
        XCTAssertTrue(join.waitForNonExistence(timeout: 20), "参加しても詳細が閉じない")
        let leave = app.buttons["参加を終わる"]
        let joinedPin = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "参加中のデモ: ")).firstMatch
        XCTAssertTrue(joinedPin.waitForExistence(timeout: 20), "参加認証できない")
        shot(app, "3-after-join")
        // 参加を終えて、もう一度参加する
        // 開始地点では小さな点が現在地に隠れるので、詳細は上の見出しから開く
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "参加中、")).firstMatch.tap()
        XCTAssertTrue(leave.waitForExistence(timeout: 10))
        shot(app, "3-joined")
        app.buttons["参加を終わる"].tap()
        XCTAssertTrue(app.buttons["参加を終わる"].waitForNonExistence(timeout: 20), "参加を終えても詳細が閉じない")
        sleep(2)
        demoPin.tap()
        XCTAssertTrue(join.waitForExistence(timeout: 20), "参加を終われない")
        shot(app, "3-left")
        join.tap()
        XCTAssertTrue(join.waitForNonExistence(timeout: 20), "もう一度参加できない")

        // 右上の鉛筆で、投稿の画面が出る
        sleep(3)
        shot(app, "4-map")
        app.buttons["投稿"].tap()
        let field = app.descendants(matching: .any)["messageField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "投稿の画面が出ない")
        sleep(1)
        field.typeText("Hello\nWorld")
        shot(app, "4-compose")
        // X の投稿画面はブラウザで開く。戻っても下書きは残っている
        app.buttons["Xに投稿"].tap()
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "ブラウザが開かない")
        sleep(8)
        shot(safari, "4-x")
        app.activate()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "下書きの画面が残っていない")
        sleep(1)
        app.buttons["送信"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "送信後に投稿の画面が閉じない")
        app.buttons["タイムライン"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["messageField"].exists, "タイムラインには投稿欄を出さない")
        let posted = app.buttons.containing(.staticText, identifier: "Hello\nWorld").firstMatch
        XCTAssertTrue(posted.waitForExistence(timeout: 10), "投稿が表示されない")
        // 開かずにいいねでき、もう一度押すと取り消せる
        let like = app.buttons["いいね"].firstMatch
        like.tap()
        expectation(for: NSPredicate(format: "value == %@", "1件・押しています"), evaluatedWith: like)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.buttons["削除"].exists, "いいねでメッセージが開いた")
        shot(app, "4-timeline")
        like.tap()
        expectation(for: NSPredicate(format: "value == %@", "0件"), evaluatedWith: like)
        waitForExpectations(timeout: 10)
        like.tap()
        // 参加のお知らせは隠せる。メッセージは残る
        let notice = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "さんが参加しました")).firstMatch
        app.buttons["メッセージのみ"].tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 10), "参加のお知らせが消えない")
        XCTAssertTrue(posted.waitForExistence(timeout: 10))
        shot(app, "4-timeline-messages")
        app.buttons["メッセージのみ"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "参加のお知らせが戻らない")
        posted.tap()
        let remove = app.buttons["削除"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "メッセージの詳細が開かない")
        let likes = app.buttons.matching(identifier: "いいね").allElementsBoundByIndex
        let detailValue = likes.last?.value as? String ?? ""
        XCTAssertEqual(detailValue, "1件・押しています", "詳細にも反映する")
        shot(app, "5-message")
        remove.tap()
        XCTAssertTrue(app.buttons["削除する"].waitForExistence(timeout: 5), "削除の確認が出ない")
        // 確認の外を押して閉じる
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        if !app.buttons["削除する"].waitForNonExistence(timeout: 3) { app.buttons["キャンセル"].tap() }
        dismissSheet(app)

        app.buttons["マップ"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "参加人数：")).firstMatch.waitForExistence(timeout: 10), "参加人数が出ない")
        sleep(8)
        shot(app, "6-map")

        // 起動し直して集計を受け取り、ヒートマップと方位磁針を確かめる
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "参加人数：")).firstMatch.waitForExistence(timeout: 20))
        sleep(8)
        app.windows.firstMatch.rotate(0.8, withVelocity: 1)
        sleep(3)
        shot(app, "6-map-rotated")
        chooseLayer(app, "ヒートマップ")
        sleep(2)
        shot(app, "6-map-noheat")
        chooseLayer(app, "ヒートマップ")
        chooseLayer(app, "施設名")
        sleep(3)
        shot(app, "6-map-noshops")
        chooseLayer(app, "施設名")
        // 自分の投稿のピンは、ずらさずに押せる
        let pin = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "情報: Hello")).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "投稿のピンがない")
        pin.tap()
        XCTAssertTrue(app.buttons["削除"].waitForExistence(timeout: 5), "デモの近くのピンが押せない")
        dismissSheet(app)

        app.buttons["設定"].tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5), "設定が開かない")
        // 名前は保存ボタンなしで、タブを切り替えると保存される
        let nameField = app.textFields.firstMatch
        nameField.tap()
        nameField.typeText("Taro\n")
        XCTAssertFalse(app.buttons["保存"].exists)
        app.buttons["参加履歴"].tap()
        sleep(2)
        app.terminate()
        app.launch()
        app.buttons["設定"].tap()
        expectation(for: NSPredicate(format: "value == %@", "Taro"), evaluatedWith: nameField)
        waitForExpectations(timeout: 10)
        shot(app, "8-settings")
        // 見た目の変更は、地図にすぐ反映される
        app.buttons["マップ"].tap()
        app.buttons["設定"].tap()
        chooseMap(app, "ダーク")
        app.buttons["マップ"].tap()
        sleep(3)
        shot(app, "9-map-dark")
        app.buttons["設定"].tap()
        chooseMap(app, "ライト")

        app.buttons["参加履歴"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "今日のテストデモ")).firstMatch.waitForExistence(timeout: 5))
        shot(app, "7-record")
        // 行を押すと、そのデモの詳細が開く
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "今日のテストデモ", "集計中")).firstMatch.tap()
        // 隠している地図の部品は、読み上げの対象にしない
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "参加中、")).firstMatch.exists)
        XCTAssertTrue(app.links["デモカレンダーで見る"].waitForExistence(timeout: 10) || app.buttons["デモカレンダーで見る"].exists, "履歴から詳細が開かない")
        sleep(2)
        shot(app, "7-record-detail")
    }

    /// 地図の右上の切り替えを 1 つ押して、閉じる。押しても切り替えは開いたまま
    @MainActor
    private func chooseLayer(_ app: XCUIApplication, _ name: String) {
        app.buttons["地図の表示"].tap()
        let item = app.switches[name].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(name)がない")
        item.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        sleep(1)
        XCTAssertTrue(item.exists, "選ぶと切り替えが閉じる")
        app.buttons["地図の表示"].tap()
        sleep(1)
    }

    /// 設定で地図の見た目を選ぶ
    @MainActor
    private func chooseMap(_ app: XCUIApplication, _ name: String) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "マップのテーマ、")).firstMatch.tap()
        let item = app.buttons[name]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(name)がない")
        item.tap()
        sleep(1)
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
