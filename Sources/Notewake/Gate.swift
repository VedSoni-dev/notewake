import AppKit
import SwiftUI
import WebKit
@MainActor final class GateModel: ObservableObject, PublikSignInUI {
    @Published var screen: Publik.Screen?
    @Published var signInURL: URL? // set: the launch view shows SignInSheet in a sheet on its window
    private var pick: CheckedContinuation<String?, Never>?
    private var signInEnd: CheckedContinuation<String, Never>?
    func show(_ s: Publik.Screen) async -> String? {
        await withTaskCancellationHandler { await withCheckedContinuation { c in pick?.resume(returning: nil); screen = s; pick = c } }
        onCancel: { Task { @MainActor in self.press(nil) } }
    }
    func press(_ action: String?) { pick?.resume(returning: action); pick = nil; if action == nil { screen = nil } }
    func signIn(_ embedURL: URL) async -> String {
        await withCheckedContinuation { c in signInEnd?.resume(returning: "closed"); signInEnd = c; signInURL = embedURL }
    }
    func endSignIn(_ result: String) { signInEnd?.resume(returning: result); signInEnd = nil; signInURL = nil }
}

/// The sign-in in a sheet: a web view with a data store that keeps nothing, and no new window.
struct SignInSheet: NSViewRepresentable {
    let url: URL
    let end: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(end: end) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent() // nothing is kept after the sheet closes
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let end: (String) -> Void
        private var reachedDone = false
        init(end: @escaping (String) -> Void) { self.end = end }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            let url = action.request.url
            if action.targetFrame?.isMainFrame == true, url?.path.hasPrefix("/embed/done") == true { reachedDone = true }
            return ["https", "http", "about", "blob", "data"].contains(url?.scheme ?? "") ? .allow : .cancel // no link goes to another app
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if reachedDone { end("done") } // after the done page loaded, so its server work (a payment's return) is over
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? { nil } // no new window, and never the system browser
    }
}

struct GateView: View {
    @ObservedObject var gate: GateModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("notewake").font(.system(size: 20, weight: .heavy)).fontWidth(.expanded).foregroundStyle(Look.ink)
            Spacer()
            if let s = gate.screen {
                Text(s.title).font(.system(size: 22, weight: .bold))
                Text(s.body).font(.system(size: 14)).foregroundStyle(Look.soft).fixedSize(horizontal: false, vertical: true)
                if let n = s.note { Text(n).font(.system(size: 12)).foregroundStyle(Look.soft) }
                HStack { ForEach(Array(s.buttons.enumerated()), id: \.offset) { i, b in Button(b.label) { gate.press(b.action) }.buttonStyle(Pill(tint: Look.deep, filled: i == 0)) } }
            } else { ProgressView().controlSize(.small) }
            Spacer()
        }.padding(40).frame(maxWidth: 480, maxHeight: .infinity, alignment: .leading).frame(maxWidth: .infinity).background(Look.page)
        .sheet(isPresented: Binding(get: { gate.signInURL != nil }, set: { if !$0 { gate.endSignIn("closed") } })) {
            if let u = gate.signInURL { VStack(spacing: 0) { SignInSheet(url: u, end: gate.endSignIn); HStack { Spacer(); Button("Cancel") { gate.endSignIn("closed") } }.padding(10) }.frame(width: 480, height: 720) }
        }
    }
}
