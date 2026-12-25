import DemoCounterKit
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    var demos: [Demo] = []
    var history: [Participation] = []
    var snapshot: Snapshot?
    /// 地図に出すメッセージ。参加中のデモと、地図に表示しているデモの分
    var messages: [Message] = []
    /// 地図を十分に拡大して表示しているデモ
    var visibleDemoIDs: Set<String> = []
    var errorMessage: String?
    var busy = false
    /// 直近の現在地。地図の表示と、参加ボタンを有効にするかの判断に使う
    var here: Point?
    /// シートを開いている間は、お知らせをシート側に出す
    var sheetOpen = false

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
                        appVersion: info["CFBundleShortVersionString"] as? String ?? "0")
    }

    /// 参加中のデモ。今日参加したもののうち、いる会場を優先し、どこにもいなければ最後に参加したもの
    var current: Demo? {
        let joined = history.compactMap { item in demos.first { $0.id == item.demoId && $0.isEventDay() } }
        return joined.first { demo in here.map { demo.distance(to: $0) <= demo.radiusMeters } ?? false } ?? joined.first
    }

    var today: [Demo] { demos.filter { $0.isEventDay() } }

    func hasJoined(_ demo: Demo) -> Bool { history.contains { $0.demoId == demo.id } }

    /// 画面を開いている間、5 分ごとに更新する
    func run() async {
        await perform { _ = try await locate() }
        while !Task.isCancelled {
            await refresh()
            await sendPing()
            await loadMessages()
            try? await Task.sleep(for: .seconds(300))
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

    private func locate() async throws -> LocationSample {
        let sample = try await location.current()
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

    func post(text: String, category: MessageCategory) async -> Bool {
        guard let demo = current else { return false }
        let sent = await perform {
            try await api.post(demoId: demo.id, text: text, category: category, location: try await locate())
        }
        await loadMessages()
        return sent
    }

    func cancel(_ demo: Demo) async {
        await perform {
            busy = true
            defer { busy = false }
            try await api.cancelCheckIn(demoId: demo.id)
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
