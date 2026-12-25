import DemoCounterKit
import SwiftUI

struct TimelineTab: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var reporting: Message?
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Group {
                if model.current == nil {
                    ContentUnavailableView("参加認証すると表示されます", systemImage: "lock",
                                           description: Text("「参加記録」タブから参加してください"))
                } else {
                    list
                }
            }
            .navigationTitle("タイムライン")
        }
    }

    private var list: some View {
        List {
            Section("メッセージ") {
                if model.messages.isEmpty { Text("まだありません").foregroundStyle(.secondary) }
                ForEach(model.messages) { row($0) }
            }
            Section {
                ForEach(Array((model.snapshot?.participants ?? []).enumerated()), id: \.offset) { _, p in
                    LabeledContent(p.displayName ?? "匿名") { Text(p.joinedAt, style: .time) }
                }
            } header: {
                Text("参加者")
            } footer: {
                Text("参加者の一覧と地図の分布は、5分ごとに更新されます。")
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await reload() }
        .task { await reload() }
        .safeAreaInset(edge: .bottom) { composer }
        .confirmationDialog("通報の理由", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { reason in
                Button(reason.label) {
                    if let message = reporting { Task { await model.report(message, reason: reason) } }
                }
            }
        }
    }

    private func reload() async {
        await model.sendPing()
        await model.loadMessages()
    }

    private func row(_ message: Message) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(message.body)
                HStack {
                    Text(message.mine ? "自分" : message.displayName ?? "匿名")
                    Text(message.postedAt, style: .time)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                if message.mine {
                    Button("削除", role: .destructive) { Task { await model.delete(message) } }
                } else {
                    Button("管理者に通報") { reporting = message }
                    Button("この投稿者をブロック", role: .destructive) { Task { await model.block(message) } }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 32, height: 32)
            }
            .accessibilityLabel("メッセージの操作")
        }
    }

    private var composer: some View {
        HStack {
            Menu {
                ForEach(MessageTemplate.allCases, id: \.self) { template in
                    Button(template.text) { Task { _ = await model.post(template: template, text: nil) } }
                }
            } label: {
                Image(systemName: "text.badge.plus").font(.title2)
            }
            .accessibilityLabel("定型文")
            TextField("メッセージ（100文字まで）", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($typing)
                .accessibilityIdentifier("messageField")
                .onChange(of: text) { _, new in
                    if new.count > 100 { text = String(new.prefix(100)) }
                }
            Button("送信") {
                Task {
                    if await model.post(template: nil, text: text) {
                        text = ""
                        typing = false
                    }
                }
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
        .background(.bar)
    }
}
