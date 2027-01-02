import DemoKitaKit
import DeviceCheck
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// ブラウザなどの共有シートから、デモの告知の URL を受け取る画面
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let state = ShareState()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(state: state) { [weak self] send in
            guard let self else { return }
            if send { self.send() } else { self.extensionContext?.completeRequest(returningItems: nil) }
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await load() }
    }

    private func load() async {
        let type = UTType.url.identifier
        let providers = (extensionContext?.inputItems as? [NSExtensionItem])?.flatMap { $0.attachments ?? [] } ?? []
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type) }) else {
            state.message = String(localized: "このページは送れません。")
            return
        }
        state.url = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
        if state.url == nil {
            state.message = String(localized: "このページは送れません。")
        } else if let host = state.url?.host?.lowercased(), host == "democalendar.jp" || host.hasSuffix(".democalendar.jp") {
            // 共有シートの項目はサイトごとに隠せないので、送るボタンを出さない
            state.message = String(localized: "このサイトは掲載の許可がないため、送れません。")
            state.done = true
        }
    }

    private func send() {
        guard let url = state.url, let info = Bundle.main.infoDictionary,
              let base = (info["APIBaseURL"] as? String).flatMap(URL.init),
              let service = info["AppBundleId"] as? String else { return }
        let key = info["DevAccessKey"] as? String
        let submitter = Submitter(
            baseURL: base, store: KeychainStore(service: service),
            appVersion: info["CFBundleShortVersionString"] as? String ?? "0",
            devAccessKey: key?.isEmpty == false ? key : nil,
            deviceToken: { DCDevice.current.isSupported ? try? await DCDevice.current.generateToken() : nil })
        state.sending = true
        Task {
            let result = await submitter.submit(url)
            state.sending = false
            state.done = result != .failed
            state.message = switch result {
            case .published: String(localized: "掲載しました。ありがとうございます。")
            case .review: String(localized: "受け付けました。運営者が確認します。")
            case .rejected: String(localized: "このページは掲載できません。")
            case .signInNeeded: String(localized: "デモきたを一度開いてから、もう一度共有してください。")
            case .tooMany: String(localized: "今日はこれ以上送れません。")
            case .failed: String(localized: "送れませんでした。時間をおいて、もう一度お試しください。")
            }
        }
    }
}

@MainActor
private final class ShareState: ObservableObject {
    @Published var url: URL?
    @Published var sending = false
    @Published var done = false
    @Published var message: String?
}

private struct ShareView: View {
    @ObservedObject var state: ShareState
    /// true は送る、false は閉じる
    let action: (Bool) -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("デモの掲載を依頼する").font(.headline)
            if let url = state.url {
                Text(url.absoluteString).font(.footnote).foregroundColor(.secondary).lineLimit(3)
            }
            if let message = state.message {
                Text(message).multilineTextAlignment(.center)
            } else {
                Text("このページの内容を確認して、デモきたに掲載します。確認には AI（Google の Gemini）を使います。")
                    .font(.subheadline).multilineTextAlignment(.center)
            }
            Spacer()
            if state.sending {
                ProgressView()
            } else if !state.done {
                Button { action(true) } label: { Text("送る").bold().frame(maxWidth: .infinity, minHeight: 44) }
                    .disabled(state.url == nil)
            }
            Button { action(false) } label: { Text("閉じる").frame(maxWidth: .infinity, minHeight: 44) }
        }
        .padding(24)
        .accentColor(Color(red: 0.18, green: 0.44, blue: 0.35))
    }
}
