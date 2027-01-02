import DemoKitaKit
import SwiftUI

/// 掲載内容の修正の依頼。直した項目だけを、根拠のページの URL と一緒に送る
struct CorrectionView: View {
    let demo: Demo
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var venue: String
    @State private var organizer: String
    @State private var date: Date
    @State private var start: Date
    @State private var end: Date
    @State private var url = ""
    @State private var sending = false
    @State private var result: SubmissionResult?

    private static let zone = TimeZone(identifier: "Asia/Tokyo")!

    init(demo: Demo) {
        self.demo = demo
        _title = State(initialValue: demo.title)
        _venue = State(initialValue: demo.venue ?? "")
        _organizer = State(initialValue: demo.organizer ?? "")
        _date = State(initialValue: demo.startAt)
        _start = State(initialValue: demo.startAt)
        _end = State(initialValue: demo.endAt)
    }

    private static func text(_ value: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = format
        return formatter.string(from: value)
    }

    private var changes: [String: String] {
        var changes: [String: String] = [:]
        func add(_ name: String, _ new: String, _ old: String) {
            let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
            if !new.isEmpty, new != old { changes[name] = new }
        }
        add("title", title, demo.title)
        add("venue", venue, demo.venue ?? "")
        add("organizer", organizer, demo.organizer ?? "")
        add("date", Self.text(date, "yyyy-MM-dd"), Self.text(demo.startAt, "yyyy-MM-dd"))
        add("startTime", Self.text(start, "HH:mm"), Self.text(demo.startAt, "HH:mm"))
        add("endTime", Self.text(end, "HH:mm"), Self.text(demo.endAt, "HH:mm"))
        return changes
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(tr("根拠のページのURL")), footer: Text(tr("主催者の告知など、直す内容が書かれたページを指定してください。確認には AI（Google の Gemini）を使います。"))) {
                    TextField("https://", text: $url)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section(header: Text(tr("直す項目"))) {
                    field(tr("名称"), $title)
                    DatePicker(tr("開催日"), selection: $date, displayedComponents: .date)
                    DatePicker(tr("開始時刻"), selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker(tr("終了時刻"), selection: $end, displayedComponents: .hourAndMinute)
                    field(tr("会場"), $venue)
                    field(tr("主催者"), $organizer)
                }
                Section {
                    if let result {
                        Text(message(result))
                    } else if sending {
                        ProgressView()
                    } else {
                        Button(tr("送る")) { send() }
                            .disabled(!url.hasPrefix("https://") || changes.isEmpty)
                    }
                }
            }
            .environment(\.timeZone, Self.zone)
            .navigationTitle(tr("修正を依頼"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("閉じる")) { dismiss() } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundColor(Theme.muted)
            TextField(label, text: text)
        }
    }

    private func send() {
        sending = true
        Task {
            result = await model.requestCorrection(demo, url: url.trimmingCharacters(in: .whitespacesAndNewlines), changes: changes)
            sending = false
        }
    }

    private func message(_ result: SubmissionResult) -> String {
        switch result {
        case .published: tr("修正しました。ありがとうございます。")
        case .review: tr("受け付けました。運営者が確認します。")
        case .rejected: tr("この内容では修正できません。")
        case .tooMany: tr("今日はこれ以上送れません。")
        case .signInNeeded, .failed: tr("送れませんでした。入力内容を確かめて、時間をおいてもう一度お試しください。")
        }
    }
}
