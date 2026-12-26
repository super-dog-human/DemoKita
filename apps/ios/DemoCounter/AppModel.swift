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

    func join(_ demo: Demo) async {
        await perform {
            busy = true
            defer { busy = false }
            _ = try await api.checkIn(demoId: demo.id, location: try await locate())
            history = try await api.history()
        }
        await refresh()
        await sendPing()
        await loadMessages()
        await loadHeatmap()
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

    /// タイムラインに出すのは、参加中のデモの分だけ
    var currentMessages: [Message] { messages.filter { $0.demoId == current?.id } }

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
    }

    func delete(_ message: Message) async {
        guard let demoId = message.demoId else { return }
        await perform { try await api.delete(demoId: demoId, messageId: message.id) }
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
        return saved
    }

    func deleteAccount() async {
        await perform {
            try await api.deleteAccount()
            history = []
            snapshot = nil
            messages = []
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
