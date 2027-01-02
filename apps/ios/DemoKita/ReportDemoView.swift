import DemoKitaKit
import SwiftUI

/// 掲載中のデモの報告。中止や終了、内容の問題を運営者に知らせる
struct ReportDemoView: View {
    let demo: Demo
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var detail = ""
    @State private var sending = false
    @State private var sent = false
    @State private var problem: SubmissionResult?

    private var reasons: [(String, String)] {
        [("ended", tr("中止または終了している")), ("changed", tr("予定が変更されている")),
         ("abusive", tr("暴力的・差別的なデモである")), ("other", tr("その他"))]
    }

    private var text: String { detail.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text(tr("報告する理由")), footer: Text(reason == "changed" ? tr("正しい日時や場所が分かるページがあれば、「修正を依頼」から送ってください。") : "")) {
                    ForEach(reasons, id: \.0) { value, label in
                        Button { reason = value } label: {
                            HStack {
                                Text(label).foregroundColor(.primary)
                                Spacer()
                                if reason == value { Image(systemName: "checkmark").foregroundColor(Theme.green) }
                            }
                        }
                        .accessibilityAddTraits(reason == value ? .isSelected : [])
                    }
                }
                Section(header: Text(tr("詳しい内容"))) {
                    TextField(reason == "other" ? tr("内容を入力してください") : tr("任意"), text: $detail)
                }
                Section {
                    if sent {
                        Text(tr("受け付けました。運営者が確認します。"))
                    } else if sending {
                        ProgressView()
                    } else {
                        if let problem {
                            Text(problem == .tooMany ? tr("今日はこれ以上送れません。") : tr("送れませんでした。時間をおいて、もう一度お試しください。"))
                        }
                        Button(tr("送る")) { send() }
                            .disabled(reason.isEmpty || (reason == "other" && text.isEmpty))
                    }
                }
            }
            .navigationTitle(tr("このデモを報告"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("閉じる")) { dismiss() } }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func send() {
        sending = true
        Task {
            problem = await model.reportDemo(demo, reason: reason, detail: text.isEmpty ? nil : String(text.prefix(500)))
            sent = problem == nil
            sending = false
        }
    }
}
