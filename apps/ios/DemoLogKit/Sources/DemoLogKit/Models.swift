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
}

public struct Cell: Codable, Hashable, Sendable {
    public var center: Point
    public var count: Int

    public init(center: Point, count: Int) {
        self.center = center
        self.count = count
    }
}

extension [Cell] {
    /// 参加した直後は、集計がまだ自分を数えていない。自分のいるマスに誰もいなければ、1 人分を足す
    public func including(_ point: Point) -> [Cell] {
        // サーバーは約 50m のマスの中心を返すので、同じマスなら中心から 40m 以内にいる
        let covered = contains { cell in
            let north = (cell.center.latitude - point.latitude) * 111_320
            let east = (cell.center.longitude - point.longitude) * 111_320 * cos(point.latitude * .pi / 180)
            return hypot(north, east) <= 40
        }
        return covered ? self : self + [Cell(center: point, count: 1)]
    }
}

/// 画面に出す名前。後ろに参加回数（参加認証したデモの数）を付ける。隠している人は「？」にする。
/// 何も付けないと、名前に「（100）」などと書いた人と区別できないため
private func label(_ name: String?, _ count: Int?) -> String {
    tr("%1$@（%2$@）", name ?? tr("主権者"), count.map(String.init) ?? tr("？"))
}

public struct Participant: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var displayName: String?
    public var demoCount: Int?
    public var name: String { label(displayName, demoCount) }
    public var joinedAt: Date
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
    /// 投稿した時点で、投稿者が参加認証したことのあるデモの数
    /// 投稿者が隠している場合は nil
    public var authorDemoCount: Int?
    public var displayName: String?
    public var postedAt: Date
    public var position: Point
    public var mine: Bool
    public var likes: Int
    public var liked: Bool
    /// API の応答にはない。取得した側が入れる
    public var demoId: String?

    public var author: String { label(displayName, authorDemoCount) }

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
    public var hideDemoCount: Bool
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
