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

    /// 開始地点からの距離（m）。参加できるかの目安で、判定するのはサーバー
    public func distance(to point: Point) -> Double {
        let rad = Double.pi / 180
        let h = pow(sin((point.latitude - startPoint.latitude) * rad / 2), 2)
            + cos(point.latitude * rad) * cos(startPoint.latitude * rad)
            * pow(sin((point.longitude - startPoint.longitude) * rad / 2), 2)
        return 2 * 6_371_000 * asin(sqrt(h))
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
}

public struct Cell: Codable, Hashable, Sendable {
    public var center: Point
    public var count: Int
}

/// 画面に出す名前。参加回数（参加認証したデモの数）は、隠している人には付かない
private func label(_ name: String?, _ count: Int?) -> String {
    let name = name ?? "匿名"
    return count.map { "\(name)（\($0)）" } ?? name
}

public struct Participant: Codable, Hashable, Sendable {
    public var displayName: String?
    public var demoCount: Int?
    public var name: String { label(displayName, demoCount) }
    public var joinedAt: Date
}

public struct Snapshot: Codable, Sendable {
    public var generatedAt: Date
    public var cells: [Cell]
    public var participants: [Participant]
}

public struct Message: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var templateId: String?
    public var text: String?
    public var category: MessageCategory
    /// 投稿した時点で、投稿者が参加認証したことのあるデモの数
    /// 投稿者が隠している場合は nil
    public var authorDemoCount: Int?
    public var displayName: String?
    public var postedAt: Date
    public var position: Point
    public var mine: Bool
    /// API の応答にはない。取得した側が入れる
    public var demoId: String?

    public var author: String { label(displayName, authorDemoCount) }

    public var body: String {
        text ?? MessageTemplate(rawValue: templateId ?? "")?.text ?? "（未対応の定型文です）"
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
        case .info: "情報"
        case .urgent: "緊急"
        }
    }
}

public enum MessageTemplate: String, CaseIterable, Sendable {
    case kairo, water, toilet
    case needHelp = "need_help"
    case sick

    public var text: String {
        switch self {
        case .kairo: "冷えてきたのでカイロがあると嬉しいです"
        case .water: "水があると嬉しいです"
        case .toilet: "近くのトイレを教えてください"
        case .needHelp: "手を貸してください"
        case .sick: "体調が悪い人がいます"
        }
    }
}

public enum ReportReason: String, CaseIterable, Sendable {
    case spam, harassment, other
    case personalInfo = "personal_info"

    public var label: String {
        switch self {
        case .spam: "宣伝・迷惑な投稿"
        case .harassment: "嫌がらせ"
        case .personalInfo: "個人情報が含まれる"
        case .other: "その他"
        }
    }
}
