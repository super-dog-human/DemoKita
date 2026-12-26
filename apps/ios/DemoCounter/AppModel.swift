import DemoCounterKit
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var demos: [Demo] = []
    @Published var history: [Participation] = []
    @Published var snapshot: Snapshot?
    /// 地図に出す人数の分布。参加中のデモと、地図に表示しているデモの分
    @Published var heatmap: [Cell] = []
    /// 分布を読み込むデモ。縮尺によらず、地図の表示範囲にあるもの
    private var heatmapDemoIDs: Set<String> = []
    /// 地図に出すメッセージ。参加中のデモと、地図に表示しているデモの分
    @Published var messages: [Message] = []
    /// 地図を十分に拡大して表示しているデモ
    @Published var visibleDemoIDs: Set<String> = []
    /// 参加中のデモのタイムライン。新しいものから読んだ分
    @Published var timeline: [TimelineEntry] = []
    /// より古いタイムラインを読むための値。nil なら、参加した時刻まで読み終えている
    @Published var timelineNext: String?
    private var timelineDemoID: String?
    private var loadingOlder = false
    /// タイムラインを片方に絞っているとき。nil は両方
    @Published private(set) var timelineOnly: TimelineKind?
    @Published var errorMessage: String?
    @Published var busy = false
    /// 直近の現在地。地図の表示と、参加ボタンを有効にするかの判断に使う
    @Published var here: Point?
    /// シートを開いている間は、お知らせをシート側に出す
    @Published var sheetOpen = false

    private let api: APIClient
    private let location = LocationProvider()

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let base = URL(string: info["APIBaseURL"] as? String ?? "")!
        let store = KeychainStore(service: Bundle.main.bundleIdentifier!)
        #if DEBUG
        let attestor: Attestor = info["Attestation"] as? String == "appattest" ? AppAttestor() : DevAttestor(store: store)
        #else
        let attestor: Attestor = AppAttestor()
        #endif
        api = APIClient(baseURL: base, attestor: attestor, store: store,
                        synced: KeychainStore(service: Bundle.main.bundleIdentifier!, synchronizable: true),
                        appVersion: info["CFBundleShortVersionString"] as? String ?? "0")
    }

    /// 参加中のデモ。今日参加したもののうち、いる会場を優先し、どこにもいなければ最後に参加したもの
    var current: Demo? {
        let joined = history.filter { $0.leftAt == nil }.compactMap { item in demos.first { $0.id == item.demoId && $0.isEventDay() } }
        return joined.first { demo in here.map { demo.distance(to: $0) <= demo.radiusMeters } ?? false } ?? joined.first
    }

    var today: [Demo] { demos.filter { $0.isEventDay() } }

    /// 参加中のデモの ID。参加を終えた分は含まない
    var activeIDs: Set<String> { Set(history.filter { $0.leftAt == nil }.map(\.demoId)) }

    func isActive(_ demo: Demo) -> Bool { activeIDs.contains(demo.id) }

    func hasLeft(_ demo: Demo) -> Bool { history.contains { $0.demoId == demo.id && $0.leftAt != nil } }

    /// 画面を開いている間、5 分ごとに更新する
    func run() async {
        await perform { _ = try await locate() }
        while !Task.isCancelled {
            await refresh()
            await sendPing()
            await loadMessages()
            await loadHeatmap()
            await updateTimeline()
            try? await Task.sleep(nanoseconds: 300_000_000_000)
        }
    }

    func refresh() async {
        await perform {
            let calendar = Calendar.current
            let format = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Asia/Tokyo")!).year().month().day()
            let from = calendar.date(byAdding: .day, value: -14, to: .now)!.formatted(format)
            let to = calendar.date(byAdding: .day, value: 60, to: .now)!.formatted(format)
            demos = try await api.demos(from: from, to: to)
            history = try await api.history()
        }
    }

    /// 参加が記録できたら true。画面をすぐ閉じられるよう、続きの読み込みは待たない
    @discardableResult
    func join(_ demo: Demo) async -> Bool {
        var joined = false
        await perform {
            busy = true
            defer { busy = false }
            _ = try await api.checkIn(demoId: demo.id, location: try await locate())
            joined = true
            history = try await api.history()
        }
        Task {
            await refresh()
            await sendPing()
            await loadMessages()
            await loadHeatmap()
            await updateTimeline()
        }
        return joined
    }

    func sendPing() async {
        guard let demo = current else {
            snapshot = nil
            return
        }
        await perform { snapshot = try await api.ping(demoId: demo.id, location: try await locate()) }
    }

    /// 失敗しても知らせない。繰り返し呼ぶ場所で使う
    func updateLocation() async {
        _ = try? await locate()
    }

    private func locate(precise: Bool = false) async throws -> LocationSample {
        let sample = try await location.current(precise: precise)
        here = Point(latitude: sample.latitude, longitude: sample.longitude)
        return sample
    }

    /// タイムラインの最新の分を読み、読んである古い分とつなげる。reset なら最新の分だけにする
    func updateTimeline(reset: Bool = false) async {
        guard let demo = current else {
            timeline = []
            timelineNext = nil
            timelineDemoID = nil
            return
        }
        let only = timelineOnly
        await perform {
            let page = try await api.timeline(demoId: demo.id, only: only)
            guard only == timelineOnly else { return }
            let latest = TimelineEntry.list(page)
            let ids = Set(latest.map(\.id))
            // 読んである分と重ならなければ、間が抜けるので、最新の分からやり直す
            if !reset, timelineDemoID == demo.id, page.next != nil, let oldest = latest.last?.time,
               timeline.contains(where: { ids.contains($0.id) }) {
                // 最新の分の範囲にあるのに返らなかったものは、消されている
                timeline = latest + timeline.filter { !ids.contains($0.id) && $0.time <= oldest }
            } else {
                timeline = latest
                timelineNext = page.next
                timelineDemoID = demo.id
            }
        }
    }

    func filterTimeline(_ only: TimelineKind?) async {
        timelineOnly = only
        timeline = []
        timelineNext = nil
        await updateTimeline(reset: true)
    }

    /// 一覧の末尾まで来たら、続きを読む
    func loadOlderTimeline() async {
        guard !loadingOlder, let next = timelineNext, let demo = current, demo.id == timelineDemoID else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        let only = timelineOnly
        await perform {
            let page = try await api.timeline(demoId: demo.id, only: only, before: next)
            guard only == timelineOnly, timelineNext == next else { return }
            let known = Set(timeline.map(\.id))
            timeline += TimelineEntry.list(page).filter { !known.contains($0.id) }
            timelineNext = page.next
        }
    }

    func loadMessages() async {
        var ids = visibleDemoIDs
        if let current { ids.insert(current.id) }
        await perform {
            var loaded: [Message] = []
            for id in ids.sorted() {
                loaded += try await api.messages(demoId: id)
            }
            messages = loaded
        }
    }

    func showHeatmap(of ids: Set<String>) async {
        guard ids != heatmapDemoIDs else { return }
        heatmapDemoIDs = ids
        await loadHeatmap()
    }

    func loadHeatmap() async {
        var ids = heatmapDemoIDs
        if let current { ids.insert(current.id) }
        await perform {
            var loaded: [Cell] = []
            for id in ids.sorted() {
                loaded += try await api.heatmap(demoId: id)
            }
            heatmap = loaded
        }
    }

    func post(text: String, category: MessageCategory) async -> Bool {
        guard let demo = current else { return false }
        let sent = await perform {
            try await api.post(demoId: demo.id, text: text, category: category, location: try await locate(precise: true))
        }
        await loadMessages()
        await updateTimeline()
        return sent
    }

    func leave(_ demo: Demo) async {
        await perform {
            busy = true
            defer { busy = false }
            try await api.leave(demoId: demo.id)
            history = try await api.history()
        }
        await sendPing()
        await loadMessages()
        await updateTimeline()
    }

    func delete(_ message: Message) async {
        guard let demoId = message.demoId else { return }
        if await perform({ try await api.delete(demoId: demoId, messageId: message.id) }) {
            timeline.removeAll { $0.id == message.id }
        }
        await loadMessages()
    }

    func report(_ message: Message, reason: ReportReason) async {
        guard let demoId = message.demoId else { return }
        await perform { try await api.report(demoId: demoId, messageId: message.id, reason: reason) }
    }

    func setDisplayName(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return await perform { try await api.setDisplayName(trimmed.isEmpty ? nil : trimmed) }
    }

    func profile() async -> Profile? {
        var profile: Profile?
        await perform { profile = try await api.profile() }
        return profile
    }

    func setHideDemoCount(_ hidden: Bool) async -> Bool {
        let saved = await perform { try await api.setHideDemoCount(hidden) }
        await loadMessages()
        await updateTimeline(reset: true)
        return saved
    }

    func deleteAccount() async {
        await perform {
            try await api.deleteAccount()
            history = []
            snapshot = nil
            messages = []
            timeline = []
            timelineNext = nil
            timelineDemoID = nil
            visibleDemoIDs = []
            heatmap = []
            heatmapDemoIDs = []
        }
    }

    @discardableResult
    private func perform(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

/// タイムラインの 1 行。メッセージか、参加のお知らせ
struct TimelineEntry: Identifiable {
    enum Content {
        case message(Message)
        case join(String)
    }

    let id: String
    let time: Date
    let content: Content

    /// 2 種類を混ぜて、新しい順に並べる
    static func list(_ page: TimelinePage) -> [TimelineEntry] {
        let messages = page.messages.map { TimelineEntry(id: $0.id, time: $0.postedAt, content: .message($0)) }
        let joins = page.joins.map { TimelineEntry(id: $0.id, time: $0.joinedAt, content: .join($0.name)) }
        return (messages + joins).sorted { ($0.time, $0.order) > ($1.time, $1.order) }
    }

    /// 時刻は 5 分刻みなので、同じ枠の中は ID の末尾にあるミリ秒で並べる
    private var order: Int {
        Int(id.split(separator: "#").last?.split(separator: "-").first ?? "") ?? 0
    }
}
