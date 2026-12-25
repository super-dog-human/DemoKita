import DemoCounterKit
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    var demos: [Demo] = []
    var history: [Participation] = []
    var snapshot: Snapshot?
    var messages: [Message] = []
    var errorMessage: String?
    var busy = false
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

    /// 今日参加認証したデモ（複数あれば、最後に参加したもの）
    var current: Demo? {
        history.lazy.compactMap { item in self.demos.first { $0.id == item.demoId && $0.isEventDay() } }.first
    }

    var today: [Demo] { demos.filter { $0.isEventDay() } }

    func hasJoined(_ demo: Demo) -> Bool { history.contains { $0.demoId == demo.id } }

    /// 画面を開いている間、5 分ごとに更新する
    func run() async {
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
            _ = try await api.checkIn(demoId: demo.id, location: try await location.current())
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
        await perform { snapshot = try await api.ping(demoId: demo.id, location: try await location.current()) }
    }

    func loadMessages() async {
        guard let demo = current else {
            messages = []
            return
        }
        await perform { messages = try await api.messages(demoId: demo.id) }
    }

    func post(template: MessageTemplate?, text: String?, category: MessageCategory? = nil) async -> Bool {
        guard let demo = current else { return false }
        let sent = await perform {
            try await api.post(demoId: demo.id, template: template, text: text, category: category,
                               location: try await location.current())
        }
        await loadMessages()
        return sent
    }

    func delete(_ message: Message) async {
        guard let demo = current else { return }
        await perform { try await api.delete(demoId: demo.id, messageId: message.id) }
        await loadMessages()
    }

    func report(_ message: Message, reason: ReportReason) async {
        guard let demo = current else { return }
        await perform { try await api.report(demoId: demo.id, messageId: message.id, reason: reason) }
    }

    func block(_ message: Message) async {
        guard let demo = current else { return }
        await perform { try await api.block(demoId: demo.id, messageId: message.id) }
        await loadMessages()
    }

    func setDisplayName(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return await perform { try await api.setDisplayName(trimmed.isEmpty ? nil : trimmed) }
    }

    func deleteAccount() async {
        await perform {
            try await api.deleteAccount()
            history = []
            snapshot = nil
            messages = []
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
