import DemoCounterKit
import SwiftUI

struct TimelineTab: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var category = MessageCategory.info
    @State private var opened: Message?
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
        .sheet(item: $opened) { MessageDetail(message: $0).sheetContent() }
    }

    private func reload() async {
        await model.sendPing()
        await model.loadMessages()
    }

    private func row(_ message: Message) -> some View {
        Button { opened = message } label: {
            HStack(alignment: .top) {
                Image(systemName: message.category.symbol)
                    .foregroundStyle(message.category.color)
                    .accessibilityLabel(message.category.label)
                VStack(alignment: .leading, spacing: 4) {
                    Text(message.body).foregroundStyle(.primary)
                    HStack {
                        Text(message.author)
                        Text(message.postedAt, style: .time)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            // 余白を押しても開くように、行の幅いっぱいを当たり判定にする
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            Button {
                category = category == .info ? .urgent : .info
            } label: {
                Label(category.label, systemImage: category.symbol).labelStyle(.iconOnly).font(.title2)
            }
            .tint(category.color)
            .accessibilityLabel("種類: \(category.label)")
            Button("送信") {
                Task {
                    if await model.post(template: nil, text: text, category: category) {
                        text = ""
                        category = .info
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
