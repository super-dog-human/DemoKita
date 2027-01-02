import XCTest
@testable import DemoKitaKit

final class CellTests: XCTestCase {
    private let here = Point(latitude: 35.675888, longitude: 139.744858)

    func testAddsOwnPointOnlyWhenNoCellCoversIt() {
        XCTAssertEqual([Cell]().including(here), [Cell(center: here, count: 1)])
        // 同じマスの中心（北に約 20m）があれば、足さない
        let near = [Cell(center: Point(latitude: here.latitude + 0.00018, longitude: here.longitude), count: 3)]
        XCTAssertEqual(near.including(here), near)
        // 離れたマス（約 100m）だけなら、足す
        let far = [Cell(center: Point(latitude: here.latitude + 0.0009, longitude: here.longitude), count: 3)]
        XCTAssertEqual(far.including(here).count, 2)
        // 近くにまとめたマスの中心があっても、足す
        var group = Cell(center: here, count: 2)
        group.size = 200
        XCTAssertEqual([group].including(here).count, 2)
    }
}
