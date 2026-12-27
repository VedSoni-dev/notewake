import SwiftUI

@main struct NotewakeApp: App {
    @State private var app = AppModel()
    @StateObject private var gate = GateModel()
    @State private var open = false
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some Scene {
        Window("Notewake", id: "main") {
            Group { if open { MainView(gate: gate).environment(app) } else { GateView(gate: gate) } }
                .frame(minWidth: 980, minHeight: 620)
                .task {
                    delegate.app = app
                    #if DEBUG
                    if let i = CommandLine.arguments.firstIndex(of: "--live") { return await Rehearsal.live(Double(CommandLine.arguments[i + 1]) ?? 30) }
                    if let i = CommandLine.arguments.firstIndex(of: "--draw") { return await Rehearsal.redraw(CommandLine.arguments[i + 1]) }
                    if let i = CommandLine.arguments.firstIndex(of: "--tour") { return await Rehearsal.tour(CommandLine.arguments[i + 1]) }
                    if let i = CommandLine.arguments.firstIndex(of: "--rehearse") { return await Rehearsal.run(Array(CommandLine.arguments[(i + 1)...])) }
                    if ProcessInfo.processInfo.environment["PUBLIK_SELF_TEST"] == nil { open = true; return } // a source build for development has no app token
                    #endif
                    if !open { _ = await Publik.ensureSignedIn(gate); gate.screen = nil; open = true }
                }
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) { Button("New Meeting") { app.new() }.keyboardShortcut("n"); Button("Import Recording…") { app.importAudio() }.keyboardShortcut("i", modifiers: [.command, .shift]); Button("Paste Transcript…") { app.pasting = true }; Button("Ask Your Meetings") { app.go(.chat) }.keyboardShortcut("j") }
        }
        Settings { SettingsView().environment(app) }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    var app: AppModel?
    func applicationWillTerminate(_ n: Notification) { app?.flushAll() }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { app?.recordingID == nil }
}
