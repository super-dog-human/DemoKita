import Foundation

// api/openapi.yaml の型

public struct Point: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct Demo: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var startAt: Date
    public var endAt: Date
    public var startPoint: Point
    public var radiusMeters: Double
    public var sourceUrl: String?
    public var organizer: String?
    public var venue: String?
    /// App Store の審査用のデモなら、対象の版。サーバーは、その版のアプリにだけ返す
    public var reviewVersion: String?

    /// 審査用のデモは、実際の位置の代わりに、開始地点にいるものとして扱う
    public var isReview: Bool { reviewVersion != nil }

    /// 審査用のデモで送る位置。端末の位置は読まない
    public var reviewSample: LocationSample {
        LocationSample(latitude: startPoint.latitude, longitude: startPoint.longitude, horizontalAccuracy: 10,
                       capturedAt: .now, simulated: false, externalAccessory: false)
    }

    /// 開始地点からの距離（m）。参加できるかの目安で、判定するのはサーバー
    public func distance(to point: Point) -> Double {
        let rad = Double.pi / 180
        let h = pow(sin((point.latitude - startPoint.latitude) * rad / 2), 2)
            + cos(point.latitude * rad) * cos(startPoint.latitude * rad)
            * pow(sin((point.longitude - startPoint.longitude) * rad / 2), 2)
        return 2 * 6_371_000 * asin(sqrt(h))
    }

    /// 位置が会場の中かどうか
    public func contains(_ sample: LocationSample) -> Bool {
        distance(to: Point(latitude: sample.latitude, longitude: sample.longitude)) <= radiusMeters
    }

    /// 開催日（日本時間）かどうか
    public func isEventDay(_ now: Date = .now) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let today = calendar.startOfDay(for: now)
        return today >= calendar.startOfDay(for: startAt) && today <= calendar.startOfDay(for: endAt)
    }
}

public struct LocationSample: Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var horizontalAccuracy: Double
    public var capturedAt: Date
    public var simulated: Bool
    public var externalAccessory: Bool
    public init(latitude: Double, longitude: Double, horizontalAccuracy: Double, capturedAt: Date, simulated: Bool, externalAccessory: Bool) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.capturedAt = capturedAt
        self.simulated = simulated
        self.externalAccessory = externalAccessory
    }
}

public struct Participation: Codable, Identifiable, Hashable, Sendable {
    public var demoId: String
    public var title: String
    public var joinedAt: Date
    public var id: String { demoId }
    /// 「参加を終わる」を押した時刻
    public var leftAt: Date?
    /// このデモの参加人数。開催日が終わって確定するまではない
    public var total: Int?
    /// 参加の応答だけにある。この操作で参加人数が増えるか
    public var counted: Bool?
}

public struct Cell: Codable, Hashable, Sendable {
    public var center: Point
    public var count: Int
    /// まとめたマスの一辺（m）。地図を引いたときだけ出す
    public var size: Int?

    public init(center: Point, count: Int) {
        self.center = center
        self.count = count
    }
}

public struct Participant: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var displayName: String?
    public var name: String { displayName ?? tr("主権者") }
    public var joinedAt: Date
}

public struct DemoSummary: Decodable, Sendable {
    public var cells: [Cell]
    /// 集計の前はない
    public var total: Int?
}

public struct Snapshot: Codable, Sendable {
    public var generatedAt: Date
    public var cells: [Cell]
    /// このデモの現在までの参加人数
    public var total: Int
}

/// タイムラインを片方に絞るときの種類
public enum TimelineKind: String, Sendable {
    case messages, joins
}

/// タイムラインの 1 回分。next があれば、それより古いものが残っている
public struct TimelinePage: Codable, Sendable {
    public var messages: [Message]
    public var joins: [Participant]
    public var next: String?
}

public struct Message: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var text: String
    public var category: MessageCategory
    public var displayName: String?
    public var postedAt: Date
    public var position: Point
    public var mine: Bool
    public var likes: Int
    public var liked: Bool
    /// API の応答にはない。取得した側が入れる
    public var demoId: String?

    public var author: String { displayName ?? tr("主権者") }

}

public struct LikeState: Codable, Sendable {
    public var likes: Int
    public var liked: Bool

    public init(likes: Int, liked: Bool) {
        self.likes = likes
        self.liked = liked
    }
}

public struct Profile: Codable, Sendable {
    public var displayName: String?
    public var hasBlocks: Bool
}

public enum MessageCategory: String, Codable, CaseIterable, Sendable {
    case info, urgent

    public var label: String {
        switch self {
        case .info: tr("情報")
        case .urgent: tr("緊急")
        }
    }
}

public enum ReportReason: String, CaseIterable, Sendable {
    // 並べた順に選択肢を出す
    case spam
    case personalInfo = "personal_info"
    case other

    public var label: String {
        switch self {
        case .spam: tr("宣伝・迷惑な投稿")
        case .personalInfo: tr("個人情報が含まれる")
        case .other: tr("その他")
        }
    }
}

extension [Cell] {
    /// 自分のいるマスが分布になければ、自分の 1 点を足す
    public func including(_ point: Point) -> [Cell] {
        // サーバーは約 50m のマスの中心を返すので、同じマスなら中心から 40m 以内にいる。
        // まとめたマスは拡大すると消えるので、含まれているとは扱わない
        let covered = contains { cell in
            let north = (cell.center.latitude - point.latitude) * 111_320
            let east = (cell.center.longitude - point.longitude) * 111_320 * cos(point.latitude * .pi / 180)
            return (cell.size ?? 50) <= 50 && hypot(north, east) <= 40
        }
        return covered ? self : self + [Cell(center: point, count: 1)]
    }
}
