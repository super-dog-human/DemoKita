import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView {
            MapTab().tabItem { Label("マップ", systemImage: "map") }
            TimelineTab().tabItem { Label("タイムライン", systemImage: "list.bullet") }
            RecordTab().tabItem { Label("参加記録", systemImage: "checkmark.circle") }
        }
        .alert("お知らせ", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
