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
    /// `Notewake --draw out/`: draws the newest saved meeting, with no recording or writing.
    static func redraw(_ dir: String) async {
        let model = AppModel()
        if let m = model.meetings.first { model.selected = m.id; do {
            try await draw(model, m, to: dir)
            model.open(m); model.panelOpen = true; model.panel = .ask; model.ask("What do I owe people?")
            while model.busy != nil { try await Task.sleep(for: .milliseconds(200)) }
            try await shot(model, "asked", dark: false, to: dir)
            model.panel = .transcript; model.showRaw = true; model.recordingID = m.id; model.elapsed = m.duration; model.partial[.them] = "And one more thing before we go"
            try await shot(model, "live", dark: false, to: dir)
            model.recordingID = nil; model.partial = [:]; model.query = "tubes"
            try await shot(model, "search", dark: false, to: dir)
            model.home(); model.panelOpen = false; model.new()
            try await shot(model, "new", dark: false, to: dir)
        } catch { print("FAILED \(error)") } }
        exit(0)
    }
    /// `Notewake --tour out/`: finishes every unfinished meeting for real, runs recipes, a brief and a profile, and draws each screen.
    static func tour(_ dir: String) async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let model = AppModel(); model.watchCalls = false
        func rest() async throws { while model.busy != nil { try await Task.sleep(for: .milliseconds(200)) }; if let p = model.problem { print("PROBLEM", p); model.problem = nil } }
        do {
            for m in model.meetings where m.blocks.isEmpty && !m.lines.isEmpty { model.open(m); model.write(m.id); try await rest() }
            let done = model.meetings.first { !$0.lines.isEmpty }!, next = model.meetings.first { $0.lines.isEmpty }!
            model.home(); try await shot(model, "1-home", dark: false, to: dir)
            model.go(.chat); try await shot(model, "2-chat", dark: false, to: dir)
            model.ask("Weekly recap", recipe: model.recipes.first { $0.name == "Weekly recap" }); try await rest(); model.ask("Who thought the price was too high?"); try await rest()
            for x in model.answers { print("## \(x.q)\n\(x.a)\n") }; try await shot(model, "3-chat-answer", dark: false, to: dir)
            model.go(.people); try await shot(model, "4-people", dark: false, to: dir)
            model.person = contacts(in: model.meetings)[0].id; try await shot(model, "5-person", dark: false, to: dir)
            model.go(.recipes); try await shot(model, "6-recipes", dark: false, to: dir)
            model.go(.about); if model.about.isEmpty { model.writeAbout(); try await rest() }; print("## ABOUT\n\(model.about)\n"); try await shot(model, "7-about", dark: true, to: dir)
            model.open(next); model.prepare(next); try await rest(); print("## BRIEF\n\(model.current?.brief ?? "none")\n"); try await shot(model, "8-brief", dark: false, to: dir)
            model.open(done); model.panelOpen = true; model.panel = .ask; model.ask("Follow-up email", recipe: model.recipes.first { $0.name == "Follow-up email" }); try await rest()
            print("## EMAIL\n\(model.answers.last?.a ?? "none")\nmail link: \(mailLink(model.answers.last?.a ?? "", to: done.attendees)?.absoluteString.prefix(120) ?? "none")"); model.callSeen = true; try await shot(model, "9-email", dark: false, to: dir)
            model.flushAll()
        } catch { print("FAILED \(error)") }
        exit(0)
    }
    static func shot(_ model: AppModel, _ name: String, dark: Bool, to dir: String) async throws {
        let v = NSHostingView(rootView: MainView(gate: GateModel()).environment(model).frame(width: 1240, height: 780))
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780), styleMask: .borderless, backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); win.contentView = v; v.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700)); v.layoutSubtreeIfNeeded()
        let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r)
        try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    static func draw(_ model: AppModel, _ m: Meeting, to dir: String) async throws {
            for (name, dark, setup) in [("finished", false, {}), ("finished-dark", true, {}), ("panel", false, { model.panelOpen = true }), ("typed", false, { model.panelOpen = false; model.showRaw = true }), ("home", false, { model.selected = nil }), ("home-dark", true, {})] as [(String, Bool, () -> Void)] {
                setup(); model.focusTime = m.blocks.first { $0.at != nil && !$0.mine }?.at
                try await shot(model, name, dark: dark, to: dir)
            }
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
            m.title = try await w.title(m); m.blocks = try await w.finish(m, shape: model.library.shape(model.shape)); m.writtenBy = try model.engine().name
            print("written in \(String(format: "%.1f", Date().timeIntervalSince(t1)))s\n\nTRANSCRIPT\n\(m.transcript)\n\nNOTES\n\(m.markdown)")
            print("\nASK\n" + (try await w.ask("What is still undecided?", about: [m])))
            try model.library.save(m); model.reload(); model.selected = m.id
            try await draw(model, m, to: a[3])
        } catch { print("FAILED \(error)") }
        exit(0)
    }
}
#endif
