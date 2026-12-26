#if DEBUG
import AVFoundation
import NotewakeKit
import SwiftUI

/// Development only. `Notewake --rehearse you.wav them.wav notes.txt out/` runs two real audio lanes through the real
/// transcriber and writer, saves the meeting, and draws the window to PNG files.
@MainActor enum Rehearsal {
    /// `Notewake --live 45`: records microphone and system sound for that many seconds and prints what was heard.
    static func live(_ secs: Double) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("mic permission:", AVCaptureDevice.authorizationStatus(for: .audio).rawValue, "(3 = allowed)")
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let r = Recorder()
        do {
            try await r.start(locale: Locale(identifier: "en_US"), offset: 0, mic: mic, device: UserDefaults.standard.string(forKey: "microphone") ?? "") { who, at, text, final in if final { print("[\(clock(at))] \(who.label): \(text)") } }
            print("started", r.warnings); var top: Float = 0
            for _ in 0..<Int(secs) { try await Task.sleep(for: .seconds(1)); top = max(top, r.level()) }
            await r.stop(); print("stopped, loudest \(top)")
        } catch { print("FAILED \(error.localizedDescription)") }
        exit(0)
    }
    static func run(_ a: [String]) async {
        do {
            let model = AppModel(), names = model.terms(for: nil), en = Locale(identifier: "en_US"), t0 = Date()
            let you = try await transcribe(file: URL(fileURLWithPath: a[0]), locale: en, terms: names), them = try await transcribe(file: URL(fileURLWithPath: a[1]), locale: en, terms: names)
            print("transcribed \(Int(them.duration))s x2 in \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
            var m = Meeting(duration: max(you.duration, them.duration))
            m.lines = (you.lines.map { Line(start: $0.start, speaker: .you, text: $0.text) } + them.lines).sorted { $0.start < $1.start }
            m.levels = (0..<max(you.levels.count, them.levels.count)).map { i in max(i < you.levels.count ? you.levels[i] : 0, i < them.levels.count ? them.levels[i] : 0) }
            for l in try String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") { // "12 text": typed at 12 s
                let p = l.split(separator: " ", maxSplits: 1); m.editNotes(m.notes + (m.notes.isEmpty ? "" : "\n") + p[1], now: Double(p[0]))
            }
            let t1 = Date(), w = Writer(try model.engine())
            m.title = try await w.title(m); m.blocks = try await w.finish(m, shape: model.shape); m.writtenBy = try model.engine().name
            print("written in \(String(format: "%.1f", Date().timeIntervalSince(t1)))s\n\nTRANSCRIPT\n\(m.transcript)\n\nNOTES\n\(m.markdown)")
            print("\nASK\n" + (try await w.ask("What is still undecided?", about: [m])))
            try model.library.save(m); model.reload(); model.selected = m.id
            for (name, dark, setup) in [("finished", false, {}), ("finished-dark", true, {}), ("typed", false, { model.showRaw = true }), ("home", false, { model.selected = nil })] as [(String, Bool, () -> Void)] {
                setup(); model.focusTime = m.blocks.first { $0.at != nil && !$0.mine }?.at
                let v = NSHostingView(rootView: MainView(gate: GateModel()).environment(model).frame(width: 1240, height: 780))
                let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780), styleMask: .borderless, backing: .buffered, defer: false)
                win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); win.contentView = v; v.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(700)); v.layoutSubtreeIfNeeded()
                let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
                try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(a[3])/\(name).png"))
            }
        } catch { print("FAILED \(error)") }
        exit(0)
    }
}
#endif
