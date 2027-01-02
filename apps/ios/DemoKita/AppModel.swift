import DemoKitaKit
import Foundation

/// 投稿画面の書きかけ。別のデモには持ち越さない
struct MessageDraft {
    var demoId: String
    var text: String
    var category: MessageCategory
}

@MainActor
final class AppModel: ObservableObject {
    @Published var demos: [Demo] = []
    @Published var history: [Participation] = []
    /// 参加しているかが分かるまで、地図にデモのピンを出さない（参加中のデモが、一瞬未参加に見えないように）
    @Published private(set) var historyChecked = false
    @Published var snapshot: Snapshot?
    /// snapshot がどのデモのものか
    private var snapshotDemoID: String?
    /// デモの一覧と参加履歴を読んだ時刻
    private var refreshed: Date?
    /// 地図のメッセージを読んだ時刻と、そのデモ
    private var messagesLoaded: (ids: Set<String>, at: Date)?
    /// 地図に出す人数の分布。参加中のデモと、地図に表示しているデモの分
    @Published var heatmap: [Cell] = []
    /// 地図に描く分布。参加中で会場にいて、周りに人がいなくても、自分の 1 点は出す（自分の画面だけ）
    var mapCells: [Cell] {
        guard let current, let point = position(for: current), current.distance(to: point) <= current.radiusMeters else { return heatmap }
        return heatmap.including(point)
    }
    /// 分布を読み込むデモ。縮尺によらず、地図の表示範囲にあるもの
    private var heatmapDemoIDs: Set<String> = []
    /// 地図に出すメッセージ。参加中のデモと、地図に表示しているデモの分
    @Published var messages: [Message] = []
    /// ほかのタブから、地図で見たい場所
    @Published private(set) var mapRequest: MapFocus?

    /// 地図に移って、そのメッセージのピンを見せる
    func showOnMap(_ message: Message) {
        if !messages.contains(where: { $0.id == message.id }) { messages.append(message) }
        mapRequest = MapFocus(point: message.position)
    }

    /// 地図を十分に拡大して表示しているデモ
    @Published var visibleDemoIDs: Set<String> = []
    /// 参加中のデモのタイムライン。新しいものから読んだ分
    @Published var timeline: [TimelineEntry] = []
    /// より古いタイムラインを読むための値。nil なら、最後まで読み終えている
    @Published var timelineNext: String?
    private var timelineDemoID: String?
    /// 表示中の一覧を読んだ時刻。nil ならまだ読んでいないか、古くなっている
    @Published private(set) var timelineFetched: Date?
    /// 絞り込みを切り替えたときにすぐ出せるよう、絞り方ごとに読んだ分を残す
    private var timelineCache: [String: (entries: [TimelineEntry], next: String?, fetched: Date?)] = [:]
    /// タイムラインは、画面を開いている間だけ読む
    /// 投稿画面の書きかけ。アプリを終了するまで持つ（端末には保存しない）
    var draft: MessageDraft?
    var timelineVisible = false
    /// 地図が見えていないうちは、定期の更新で地図の分を読まない
    var mapVisible = true
    /// この時間内に読んでいれば、画面や絞り込みの切り替えでは読み直さない
    private let timelineFreshness: TimeInterval = 30
    private var loadingOlder = false
    /// いいねを送っている途中のメッセージ
    private var liking: Set<String> = []
    /// タイムラインを片方に絞っているとき。nil は両方
    @Published private(set) var timelineOnly: TimelineKind?
    @Published var errorMessage: String?
    /// 位置が使えない間は、エラーを繰り返し出さず、画面に案内を出し続ける
    @Published private(set) var locationProblem: LocationProblem?
    /// 画面の言語。nil は端末の設定に合わせる
    @Published private(set) var language = AppLanguage.selected
    @Published var busy = false
    /// 通報したメッセージ。参加の記録と同じく端末には残さないので、アプリを終了するまで
    @Published private(set) var reported: Set<String> = []
    /// そのうち、送り終えたもの
    @Published private(set) var reportSent: Set<String> = []
    /// 直近の現在地。地図の表示と、参加ボタンを有効にするかの判断に使う
    @Published var here: Point?
    /// 重ねて開いているシートの数。エラーは一番手前に出す
    @Published var sheetDepth = 0
    var sheetOpen: Bool { sheetDepth > 0 }

    private let api: APIClient
    private let location = LocationProvider()

    /// 前回読んだデモの一覧。起動してすぐ地図にピンを出すために、端末に残す（公開の情報だけ）
    private static let demosKey = "demos"

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        let base = URL(string: info["APIBaseURL"] as? String ?? "")!
        let store = KeychainStore(service: Bundle.main.bundleIdentifier!)
        #if DEBUG
        let attestor: Attestor = info["Attestation"] as? String == "appattest" ? AppAttestor() : DevAttestor(store: store)
        let devAccessKey = (info["DevAccessKey"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        #else
        let attestor: Attestor = AppAttestor()
        let devAccessKey: String? = nil
        #endif
        api = APIClient(baseURL: base, attestor: attestor, store: store,
                        synced: KeychainStore(service: Bundle.main.bundleIdentifier!, synchronizable: true),
                        appVersion: info["CFBundleShortVersionString"] as? String ?? "0",
                        devAccessKey: devAccessKey)
        demos = UserDefaults.standard.data(forKey: Self.demosKey)
            .flatMap { try? JSONDecoder().decode([Demo].self, from: $0) } ?? []
    }

    /// 参加中のデモ。今日参加したもののうち、いる会場を優先し、どこにもいなければ最後に参加したもの
    var current: Demo? {
        let joined = history.filter { $0.leftAt == nil }.compactMap { item in demos.first { $0.id == item.demoId && $0.isEventDay() } }
        return joined.first { demo in position(for: demo).map { demo.distance(to: $0) <= demo.radiusMeters } ?? false } ?? joined.first
    }

    /// 参加中で、会場の外にいないとき。現在地がまだ分からない間は、外とは扱わない
    var atVenue: Bool {
        guard let current else { return false }
        return position(for: current).map { current.distance(to: $0) <= current.radiusMeters } ?? true
    }

    /// そのデモに対して、自分がいるとみなす場所
    func position(for demo: Demo) -> Point? { demo.isReview ? demo.startPoint : here }

    var today: [Demo] { demos.filter { $0.isEventDay() } }

    /// 参加履歴の行のデモ。手元の一覧になければ、参加した日の前後を読み直す
    func demo(of record: Participation) async -> Demo? {
        if let demo = demos.first(where: { $0.id == record.demoId }) { return demo }
        var found: Demo?
        await perform {
            // 開催は最長 7 日なので、開始日は参加した日の 7 日前まで
            let format = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Asia/Tokyo")!).year().month().day()
            let from = record.joinedAt.addingTimeInterval(-7 * 86_400).formatted(format)
            found = try await api.demos(from: from, to: record.joinedAt.formatted(format)).first { $0.id == record.demoId }
        }
        if found == nil, errorMessage == nil { errorMessage = tr("このデモの情報は見つかりませんでした。") }
        return found
    }

    /// 参加中のデモの ID。参加を終えた分は含まない
    var activeIDs: Set<String> { Set(history.filter { $0.leftAt == nil }.map(\.demoId)) }

    func isActive(_ demo: Demo) -> Bool { activeIDs.contains(demo.id) }

    func hasLeft(_ demo: Demo) -> Bool { history.contains { $0.demoId == demo.id && $0.leftAt != nil } }

    func setLanguage(_ code: String?) {
        AppLanguage.selected = code
        language = code
    }

    /// 開催日は日本時間で数える
    private var japan: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    /// 画面を開いている間、5 分ごとと、日付が変わった直後に更新する
    func run() async {
        // 現在地を待たずに、一覧を読み始める
        async let located: Void = firstLocation()
        // 回線が遅いときは、待たずにピンを出す
        Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            historyChecked = true
        }
        await refreshIfStale()
        await located
        while !Task.isCancelled {
            await refreshIfStale()
            await sendPing()
            if mapVisible {
                await loadMessages()
                await loadHeatmap()
            }
            if timelineVisible { await updateTimeline() }
            let started = Date.now
            let midnight = japan.date(byAdding: .day, value: 1, to: japan.startOfDay(for: started))!
            let wait = min(300, midnight.timeIntervalSince(started) + 1)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            // 通信できなくても、「今日のデモ」の表示は切り替える
            if !japan.isDate(started, inSameDayAs: .now) { objectWillChange.send() }
        }
    }

    private func firstLocation() async {
        await perform {
            // 断られていることは、地図の案内で伝わる
            do { _ = try await locate() } catch LocationError.denied {}
        }
    }

    /// 一覧と履歴はめったに変わらないので、1 時間ごとと日付が変わったときだけ読む
    private func refreshIfStale() async {
        if refreshed.map({ -$0.timeIntervalSinceNow > 3600 || !japan.isDate($0, inSameDayAs: .now) }) ?? true { await refresh() }
    }

    /// 送れたら nil、送れなければ理由
    func reportDemo(_ demo: Demo, reason: String, detail: String?) async -> SubmissionResult? {
        do {
            try await api.reportDemo(demoId: demo.id, reason: reason, detail: detail)
            return nil
        } catch let error as APIError where error.code == "rate_limited" {
            return .tooMany
        } catch {
            return .failed
        }
    }

    func requestCorrection(_ demo: Demo, url: String, changes: [String: String]) async -> SubmissionResult {
        do {
            let result = try await api.requestCorrection(demoId: demo.id, url: url, changes: changes)
            // 直った内容を読み直す
            if result == .published {
                refreshed = nil
                await refresh()
            }
            return result
        } catch let error as APIError where error.code == "rate_limited" {
            return .tooMany
        } catch {
            return .failed
        }
    }

    func refresh() async {
        // 続けて引っ張っても、30 秒以内は通信しない。日付が変わった直後は読み直す
        if let refreshed, -refreshed.timeIntervalSinceNow < 30, japan.isDate(refreshed, inSameDayAs: .now) { return }
        await perform {
            let calendar = Calendar.current
            let format = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "Asia/Tokyo")!).year().month().day()
            let from = calendar.date(byAdding: .day, value: -7, to: .now)!.formatted(format)
            // 使うのは今日の分だけ。圏外のまま日付が変わっても表示を切り替えられるように、翌日の分まで取る
            let to = calendar.date(byAdding: .day, value: 1, to: .now)!.formatted(format)
            demos = try await api.demos(from: from, to: to)
            UserDefaults.standard.set(try? JSONEncoder().encode(demos), forKey: Self.demosKey)
            history = try await api.history()
            refreshed = .now
        }
        // 通信できなくても、ピンは出す
        historyChecked = true
    }

    /// 参加が記録できたら true。画面をすぐ閉じられるよう、続きの読み込みは待たない
    @discardableResult
    func join(_ demo: Demo) async -> Bool? {
        var counted: Bool?
        await perform {
            busy = true
            defer { busy = false }
            let result = try await api.checkIn(demo: demo, location: try await sample(for: demo))
            counted = result.counted ?? false
            summaries = [:]
            history = try await api.history()
        }
        Task {
            await sendPing()
            await loadMessages()
            await loadHeatmap()
        }
        return counted
    }

    func sendPing() async {
        guard let demo = current else {
            snapshot = nil
            return
        }
        await perform {
            let sample: LocationSample
            do { sample = try await self.sample(for: demo) } catch LocationError.denied {
                snapshot = nil
                return
            }
            // おおよその位置は送らない
            guard demo.isReview || locationProblem == nil else {
                snapshot = nil
                return
            }
            if let latest = try await api.ping(demo: demo, location: sample) {
                snapshot = latest
                snapshotDemoID = demo.id
            } else if !demo.contains(sample) {
                // 会場の外では何も送らない。分布は、位置を含まない読み込みで取る
                snapshot = nil
            }
        }
    }

    /// 失敗しても知らせない。繰り返し呼ぶ場所で使う
    func updateLocation() async {
        _ = try? await locate()
    }

    /// デモに送る位置。審査用のデモには、実際の位置を送らない
    private func sample(for demo: Demo, precise: Bool = false) async throws -> LocationSample {
        if demo.isReview { return demo.reviewSample }
        return try await locate(precise: precise)
    }

    private func locate(precise: Bool = false) async throws -> LocationSample {
        defer {
            locationProblem = location.problem
            if locationProblem != nil { here = nil }
        }
        let sample = try await location.current(precise: precise)
        here = Point(latitude: sample.latitude, longitude: sample.longitude)
        return sample
    }

    /// タイムラインの最新の分を読み、読んである古い分とつなげる。
    /// reset は引っ張って更新したとき。読んだばかりでも読み直し、最新の分だけにする
    func updateTimeline(reset: Bool = false) async {
        guard let demo = current else {
            clearTimeline()
            return
        }
        if timelineDemoID != demo.id {
            clearTimeline()
            timelineDemoID = demo.id
        }
        // 引っ張って更新した場合も、読んだばかりなら通信しない
        if let fetched = timelineFetched, -fetched.timeIntervalSinceNow < timelineFreshness { return }
        let only = timelineOnly
        await perform {
            let page = try await api.timeline(demoId: demo.id, only: only)
            guard only == timelineOnly, timelineDemoID == demo.id else { return }
            let latest = TimelineEntry.list(page)
            let ids = Set(latest.map(\.id))
            // 読んである分と重ならなければ、間が抜けるので、最新の分からやり直す
            if !reset, page.next != nil, let oldest = latest.last?.time, timeline.contains(where: { ids.contains($0.id) }) {
                // 最新の分の範囲にあるのに返らなかったものは、消されている
                timeline = latest + timeline.filter { !ids.contains($0.id) && $0.time <= oldest }
            } else {
                timeline = latest
                timelineNext = page.next
            }
            timelineFetched = .now
        }
    }

    func filterTimeline(_ only: TimelineKind?) async {
        timelineCache[timelineOnly?.rawValue ?? ""] = (timeline, timelineNext, timelineFetched)
        timelineOnly = only
        let cached = timelineCache[only?.rawValue ?? ""]
        // 一覧が空になる瞬間を作らないよう、読んである分をすぐ出す
        timeline = cached?.entries ?? timeline.filter { $0.matches(only) }
        timelineNext = cached?.next
        timelineFetched = cached?.fetched
        // 初めての絞り方は、手元の分では続きが分からないので、最新の分から読む
        await updateTimeline(reset: cached == nil)
    }

    private func clearTimeline() {
        timeline = []
        timelineNext = nil
        timelineDemoID = nil
        timelineFetched = nil
        timelineCache = [:]
    }

    /// 次に開いたときに読み直す
    private func expireTimeline() {
        timelineFetched = nil
        for key in timelineCache.keys { timelineCache[key]?.fetched = nil }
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

    private var mapReloaded = Date.distantPast

    /// ほかのタブから地図に戻ったときに、分布と人数を読み直す。行き来を繰り返しても、30 秒以内は通信しない
    func reloadMap() async {
        guard -mapReloaded.timeIntervalSinceNow >= 30 else { return }
        mapReloaded = .now
        await sendPing()
        await loadHeatmap()
    }

    /// unlessRecent は画面を開き直したとき用で、同じデモを 30 秒以内に読んでいれば読まない
    func loadMessages(unlessRecent: Bool = false) async {
        // メッセージは参加したデモの分だけ読める
        var ids = visibleDemoIDs.intersection(history.map(\.demoId))
        if let current { ids.insert(current.id) }
        if unlessRecent, let last = messagesLoaded, last.ids == ids, -last.at.timeIntervalSinceNow < 30 { return }
        await perform {
            var loaded: [Message] = []
            for id in ids.sorted() {
                loaded += try await api.messages(demoId: id)
            }
            messages = loaded
            messagesLoaded = (ids, .now)
        }
    }

    /// 参加した直後の人数。集計は 5 分ごとなので、自分が数えられるまで、この人数より少なくは出さない
    @Published private var countedMyself: (demoID: String, total: Int, until: Date)?

    private func shown(_ total: Int, of demoID: String) -> Int {
        guard let mine = countedMyself, mine.demoID == demoID, mine.until > .now else { return total }
        return max(total, mine.total)
    }

    /// 参加中のデモの見出しに出す人数。会場の外にいる間と、0 人の間は nil
    var currentCount: Int? {
        guard atVenue, let current else { return nil }
        let total = shown(snapshotDemoID == current.id ? snapshot?.total ?? 0 : 0, of: current.id)
        return total > 0 ? total : nil
    }

    /// デモの詳細に出す、今の参加人数。分からないときは nil
    func headcount(of demo: Demo) async -> Int? {
        guard demo.isEventDay() else { return nil }
        if let snapshot, snapshotDemoID == demo.id { return shown(snapshot.total, of: demo.id) }
        // 補足の情報なので、失敗しても知らせない
        return (try? await summary(of: demo.id)).map { shown($0.total ?? 0, of: demo.id) }
    }

    /// 参加で自分の分が増えた
    func countMyself(in demo: Demo, total: Int) {
        countedMyself = (demo.id, total, .now.addingTimeInterval(600))
    }

    /// デモごとの分布と人数。集計は 5 分ごとなので、60 秒以内は読み直さない(地図を動かすたびに読まない)
    private var summaries: [String: (value: DemoSummary, fetched: Date)] = [:]

    private func summary(of demoID: String) async throws -> DemoSummary {
        if let cached = summaries[demoID], -cached.fetched.timeIntervalSinceNow < 60 { return cached.value }
        let value = try await api.heatmap(demoId: demoID)
        summaries[demoID] = (value, .now)
        return value
    }

    func showHeatmap(of ids: Set<String>) async {
        guard ids != heatmapDemoIDs else { return }
        heatmapDemoIDs = ids
        await loadHeatmap()
    }

    func loadHeatmap() async {
        var ids = heatmapDemoIDs
        var own: [Cell] = []
        if let current {
            ids.insert(current.id)
            // 参加中のデモの分は、位置を送った応答に入っている
            if let snapshot, snapshotDemoID == current.id {
                own = snapshot.cells
                ids.remove(current.id)
            }
        }
        await perform {
            var loaded = own
            for id in ids.sorted() {
                loaded += try await summary(of: id).cells
            }
            heatmap = loaded
        }
    }

    func post(text: String, category: MessageCategory) async -> Bool {
        guard let demo = current else { return false }
        let sent = await perform {
            try await api.post(demo: demo, text: text, category: category, location: try await sample(for: demo, precise: true))
        }
        expireTimeline()
        await loadMessages()
        return sent
    }

    func leave(_ demo: Demo) async -> Bool {
        let left = await perform {
            busy = true
            defer { busy = false }
            try await api.leave(demoId: demo.id)
            summaries = [:]
            history = try await api.history()
        }
        clearTimeline()
        // 詳細の画面はすぐ閉じたいので、地図の更新は待たせない
        Task {
            await sendPing()
            await loadMessages()
        }
        return left
    }

    func delete(_ message: Message) async {
        guard let demoId = message.demoId else { return }
        if await perform({ try await api.delete(demoId: demoId, messageId: message.id) }) {
            timeline.removeAll { $0.id == message.id }
            for key in timelineCache.keys { timelineCache[key]?.entries.removeAll { $0.id == message.id } }
        }
        await loadMessages()
    }

    /// 開いた後に件数が変わっていれば、読み直した方を返す
    func latest(_ message: Message) -> Message {
        for entry in timeline {
            if case .message(let found) = entry.content, found.id == message.id { return found }
        }
        return messages.first { $0.id == message.id } ?? message
    }

    /// いいねできるのは、そのデモに参加中の間だけ
    func canLike(_ message: Message) -> Bool { current?.id == message.demoId }

    /// 押したらすぐ画面に出し、送れなければ戻す
    func toggleLike(_ message: Message) async {
        let before = latest(message)
        guard let demoId = before.demoId, liking.insert(before.id).inserted else { return }
        defer { liking.remove(before.id) }
        let liked = !before.liked
        setLikes(before.id, LikeState(likes: max(0, before.likes + (liked ? 1 : -1)), liked: liked))
        var state = LikeState(likes: before.likes, liked: before.liked)
        await perform { state = try await api.setLike(demoId: demoId, messageId: before.id, liked: liked) }
        setLikes(before.id, state)
    }

    private func setLikes(_ id: String, _ state: LikeState) {
        func apply(_ message: inout Message) {
            guard message.id == id else { return }
            message.likes = state.likes
            message.liked = state.liked
        }
        func apply(_ entries: inout [TimelineEntry]) {
            for index in entries.indices {
                guard case .message(var message) = entries[index].content, message.id == id else { continue }
                apply(&message)
                entries[index].content = .message(message)
            }
        }
        for index in messages.indices { apply(&messages[index]) }
        apply(&timeline)
        for key in timelineCache.keys {
            guard var cached = timelineCache[key] else { continue }
            apply(&cached.entries)
            timelineCache[key] = cached
        }
    }

    func report(_ message: Message, reason: ReportReason) async {
        guard let demoId = message.demoId else { return }
        // サーバーはメールを送り終えるまで返さないので、印は先に変え、送れなかったら戻す
        reported.insert(message.id)
        let done = await perform { try await api.report(demoId: demoId, messageId: message.id, reason: reason) }
        if done { reportSent.insert(message.id) } else { reported.remove(message.id) }
    }

    func block(_ message: Message) async -> Bool {
        guard let demoId = message.demoId else { return false }
        let done = await perform { try await api.block(demoId: demoId, messageId: message.id) }
        if done {
            // 設定に「元に戻す」を出す
            UserDefaults.standard.set(true, forKey: "hasBlocks")
            await reloadMessages()
        }
        return done
    }

    func unblockAll() async -> Bool {
        let done = await perform { try await api.unblockAll() }
        if done {
            UserDefaults.standard.set(false, forKey: "hasBlocks")
            await reloadMessages()
        }
        return done
    }

    private func reloadMessages() async {
        messagesLoaded = nil
        clearTimeline()
        await loadMessages()
    }

    func setDisplayName(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = await perform { try await api.setDisplayName(trimmed.isEmpty ? nil : trimmed) }
        if saved {
            cachedProfile?.displayName = trimmed.isEmpty ? nil : trimmed
            clearTimeline()
        }
        return saved
    }

    /// 設定画面を開くたびに読まないように、起動している間だけ覚えておく
    private(set) var cachedProfile: Profile?

    func profile() async -> Profile? {
        if let cachedProfile { return cachedProfile }
        await perform { cachedProfile = try await api.profile() }
        // 別の端末でブロックした分や、機種変更の前の分も、ここで分かる
        if let cachedProfile { UserDefaults.standard.set(cachedProfile.hasBlocks, forKey: "hasBlocks") }
        return cachedProfile
    }

    func deleteAccount() async {
        await perform {
            try await api.deleteAccount()
            UserDefaults.standard.removeObject(forKey: "hasBlocks")
            cachedProfile = nil
            draft = nil
            countedMyself = nil
            history = []
            refreshed = nil
            messagesLoaded = nil
            snapshot = nil
            messages = []
            clearTimeline()
            visibleDemoIDs = []
            heatmap = []
            heatmapDemoIDs = []
            summaries = [:]
        }
    }

    @discardableResult
    private func perform(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch is CancellationError {
            return false
        } catch let error as URLError where error.code == .cancelled {
            // 画面を切り替えて読み込みを打ち切ったときは、知らせない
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
    var content: Content

    func matches(_ only: TimelineKind?) -> Bool {
        switch content {
        case .message: only != .joins
        case .join: only != .messages
        }
    }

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
