import AppKit
import EventKit
import NotewakeKit
import SwiftUI

enum WriterChoice: String, CaseIterable, Identifiable {
    case mac, claude, codex, publik
    var id: String { rawValue }
    var label: String { ["mac": "This Mac", "claude": "Claude", "codex": "Codex", "publik": "publik"][rawValue]! }
    var detail: String {
        switch self {
        case .mac: "Apple's on-device model. Free, private, nothing leaves this Mac."
        case .claude: "Your own Claude Code sign-in. The transcript is sent to Anthropic."
        case .codex: "Your own Codex sign-in. The transcript is sent to OpenAI."
        case .publik: "Your publik plan. The transcript is sent to publik."
        }
    }
}

@MainActor @Observable final class AppModel {
    let library = Library()
    var meetings: [Meeting] = []
    var selected: UUID?
    var query = "" { didSet { if !query.isEmpty { selected = nil } } }
    var folder: String?
    var recordingID: UUID?
    var starting = false
    var stopping = false
    var elapsed: Double = 0
    var partial: [Speaker: String] = [:]
    var busy: String?
    var progress: Double = 0
    var problem: String?
    var focusTime: Double?
    var showRaw = false
    var panel = Panel.transcript
    var panelOpen = false
    var answers: [(q: String, a: String)] = []
    var askEverything = false
    var events: [EKEvent] = []
    var calendarOn = false
    var payment: Data?
    enum Panel: String, CaseIterable { case transcript = "Transcript", ask = "Ask" }

    var choice: WriterChoice { didSet { UserDefaults.standard.set(choice.rawValue, forKey: "writer") } }
    var shape: Template { didSet { UserDefaults.standard.set(shape.rawValue, forKey: "shape") } }
    var language: String { didSet { UserDefaults.standard.set(language, forKey: "language") } }

    var microphone: String { didSet { UserDefaults.standard.set(microphone, forKey: "microphone") } }
    var names: String { didSet { UserDefaults.standard.set(names, forKey: "names") } }
    /// Names from Settings, plus capitalised words in this meeting's title and typed notes.
    func terms(for m: Meeting?) -> [String] {
        let own = names.components(separatedBy: CharacterSet(charactersIn: ",\n")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let seen = "\(m?.title ?? "") \(m?.notes ?? "")".components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 && $0.first!.isUppercase }
        return Array(NSOrderedSet(array: own + seen).array as! [String]).prefix(100).map { $0 }
    }

    private var recorder: Recorder?
    private var began = Date()
    private var base: Double = 0
    private var ticker: Timer?
    private var watcher: Timer?
    private var unsaved: [UUID: Task<Void, Never>] = [:]
    private var seen: Date?
    private var work: Task<Void, Never>?
    private let calendar = EKEventStore()

    init() {
        let d = UserDefaults.standard
        choice = WriterChoice(rawValue: d.string(forKey: "writer") ?? "") ?? .mac
        shape = Template(rawValue: d.string(forKey: "shape") ?? "") ?? .general
        language = d.string(forKey: "language") ?? Locale.current.identifier
        microphone = d.string(forKey: "microphone") ?? ""
        names = d.string(forKey: "names") ?? ""
        try? library.prepare(); reload()
        // Picks up notes that Claude or Codex saved through the MCP server.
        watcher = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendarOn = true; loadEvents() }
    }

    func reload() {
        let stamp = (try? FileManager.default.attributesOfItem(atPath: library.folder.path))?[.modificationDate] as? Date
        guard stamp != seen else { return }
        seen = stamp
        let mine = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, $0) })
        meetings = library.all().map { unsaved[$0.id] != nil || $0.id == recordingID ? mine[$0.id] ?? $0 : $0 }
        if let s = selected, !meetings.contains(where: { $0.id == s }) { selected = nil }
    }

    var current: Meeting? { selected.flatMap { id in meetings.first { $0.id == id } } }
    var visible: [Meeting] { query.trimmingCharacters(in: .whitespaces).isEmpty ? meetings : Library.rank(query, in: meetings, limit: 50).map(\.meeting) }
    func open(_ m: Meeting) { if selected != m.id { answers = [] }; selected = m.id; focusTime = nil; showRaw = m.blocks.isEmpty }
    func home(_ f: String? = nil) { query = ""; folder = f; selected = nil }
    var folders: [String] { Array(Set(meetings.compactMap(\.folder))).sorted() }

    func edit(_ id: UUID, _ change: (inout Meeting) -> Void) {
        guard let i = meetings.firstIndex(where: { $0.id == id }) else { return }
        change(&meetings[i])
        unsaved[id]?.cancel()
        unsaved[id] = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { flush(id) } }
    }
    func flush(_ id: UUID) {
        unsaved[id]?.cancel(); unsaved[id] = nil
        if let m = meetings.first(where: { $0.id == id }) { do { try library.save(m) } catch { problem = "Could not save: \(error.localizedDescription)" } }
    }
    func flushAll() { for id in Array(unsaved.keys) { flush(id) } }

    @discardableResult func new(title: String = "") -> UUID {
        let m = Meeting(title: title); meetings.insert(m, at: 0); selected = m.id; showRaw = false; answers = []; flush(m.id); return m.id
    }
    func delete(_ id: UUID) {
        guard id != recordingID else { return }
        unsaved[id]?.cancel(); unsaved[id] = nil
        do { try library.trash(id); meetings.removeAll { $0.id == id }; if selected == id { selected = nil } } catch { problem = error.localizedDescription }
    }

    // MARK: Recording
    func toggleRecording() { recordingID == nil ? record() : stop() }
    func record() {
        guard recordingID == nil, !starting else { return }
        let id = selected ?? new(); starting = true; panel = .transcript; showRaw = true
        base = current?.duration ?? 0
        let r = Recorder(); recorder = r
        Task {
            do {
                try await r.start(locale: Locale(identifier: language), offset: base, terms: terms(for: current), mic: true, device: microphone) { [weak self] who, at, text, final in
                    Task { @MainActor in self?.heard(id, who, at, text, final) }
                }
                began = Date(); elapsed = base; recordingID = id
                if !r.warnings.isEmpty { problem = r.warnings.joined(separator: "\n") }
                ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            } catch { problem = error.localizedDescription; recorder = nil }
            starting = false
        }
    }
    private func tick() {
        guard let id = recordingID, let r = recorder, !stopping else { return }
        elapsed = base + Date().timeIntervalSince(began)
        let l = r.level(); edit(id) { $0.duration = elapsed; $0.levels.append(l) }
        if Int(elapsed) % 10 == 0 { flush(id) } // a crash loses at most ten seconds
    }
    private func heard(_ id: UUID, _ who: Speaker, _ at: Double, _ text: String, _ final: Bool) {
        guard final else { partial[who] = text; return }
        partial[who] = nil
        guard let m = meetings.first(where: { $0.id == id }) else { return }
        // On speakers the microphone also hears the other side: keep only the clean copy.
        let new = Line(start: at, speaker: who, text: text)
        if who == .you, m.lines.contains(where: { $0.echoes(new) }) { return }
        edit(id) { if who == .them { $0.lines.removeAll { $0.echoes(new) } }; $0.lines.append(new); $0.lines.sort { $0.start < $1.start } }
    }
    func stop(then finish: Bool = true) {
        guard let id = recordingID, let r = recorder, !stopping else { return }
        stopping = true; ticker?.invalidate(); elapsed = base + Date().timeIntervalSince(began)
        Task {
            await r.stop(); try? await Task.sleep(for: .milliseconds(150))
            edit(id) { $0.duration = elapsed }; flush(id)
            recorder = nil; recordingID = nil; stopping = false; partial = [:]
            if finish, meetings.first(where: { $0.id == id })?.lines.isEmpty == false { write(id) }
        }
    }
    func importAudio() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio, .movie]; p.prompt = "Transcribe"
        guard p.runModal() == .OK, let url = p.url else { return }
        let id = new(title: url.deletingPathExtension().lastPathComponent); busy = "Transcribing on this Mac"
        work = Task {
            defer { busy = nil }
            do { let r = try await transcribe(file: url, locale: Locale(identifier: language), terms: terms(for: nil)); edit(id) { $0.lines = r.lines; $0.duration = r.duration; $0.levels = r.levels }; flush(id); write(id) }
            catch { problem = error.localizedDescription }
        }
    }

    // MARK: Writing
    func engine() throws -> any Engine {
        switch choice {
        case .mac: return LocalEngine()
        case .claude: if let e = CommandEngine(.claude) { return e }; throw EngineError("Claude Code is not installed on this Mac. Install it and sign in, or pick another writer.")
        case .codex: if let e = CommandEngine(.codex) { return e }; throw EngineError("Codex is not installed on this Mac. Install it and sign in, or pick another writer.")
        case .publik:
            guard let c = Publik.readCredential() else { throw EngineError("Sign in with publik first.") }
            return HTTPEngine(name: "publik", base: c.base_url, key: c.key, model: Publik.models.balanced)
        }
    }
    private func fail(_ e: Error) {
        if let p = e as? HTTPEngine.PaymentNeeded { payment = p.body } else if !(e is CancellationError) { problem = e.localizedDescription }
    }
    func write(_ id: UUID) {
        guard let m = meetings.first(where: { $0.id == id }) else { return }
        busy = "Finishing your notes with \(choice.label)"; progress = 0
        work = Task {
            defer { busy = nil }
            do {
                let e = try engine(), w = Writer(e)
                let blocks = try await w.finish(m, shape: shape) { p in Task { @MainActor in self.progress = p } }
                let name = m.title.isEmpty ? (try? await w.title(m)) ?? "" : m.title
                try Task.checkCancellation()
                withAnimation(.snappy) { edit(id) { $0.blocks = blocks; $0.writtenBy = e.name; if $0.title.isEmpty { $0.title = name } }; showRaw = false }
                flush(id)
            } catch { fail(error) }
        }
    }
    func cancelWork() { work?.cancel(); busy = nil }
    func ask(_ q: String) {
        if askEverything, let known = Writer.owed(q, in: meetings) { answers.append((q, known)); return }
        let pool: [Meeting] = askEverything ? Library.rank(q, in: meetings, limit: 4).map(\.meeting) : current.map { [$0] } ?? []
        guard !pool.isEmpty else { answers.append((q, "None of your meetings mention that.")); return }
        busy = "Reading \(pool.count == 1 ? "this meeting" : "\(pool.count) meetings")"; progress = 0
        work = Task {
            defer { busy = nil }
            do { answers.append((q, try await Writer(engine()).ask(q, about: pool))) } catch { fail(error) }
        }
    }

    // MARK: Claude and Codex
    static var serverPath: String { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/notewake-mcp").path }
    static func connectCommand(_ t: CommandEngine.Tool) -> String { "\(t.rawValue) mcp add \(t == .claude ? "--scope user " : "")notewake -- \"\(serverPath)\"" }
    func connect(_ t: CommandEngine.Tool) async -> String {
        guard let p = CommandEngine.find(t.rawValue) else { return "Not installed on this Mac." }
        let scope = t == .claude ? ["--scope", "user"] : []
        _ = try? await Shell.run(p, ["mcp", "remove"] + scope + ["notewake"])
        guard let r = try? await Shell.run(p, ["mcp", "add"] + scope + ["notewake", "--", AppModel.serverPath]) else { return "Could not run \(t.rawValue)." }
        return r.status == 0 ? "Connected. Start a new session and ask about your meetings." : String((r.err + r.out).suffix(200))
    }

    // MARK: Calendar
    func connectCalendar() { Task { do { calendarOn = try await calendar.requestFullAccessToEvents(); loadEvents() } catch { problem = error.localizedDescription } } }
    func loadEvents() {
        guard calendarOn else { return }
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: Date()))!
        events = calendar.events(matching: calendar.predicateForEvents(withStart: Date(), end: end, calendars: nil)).filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }.prefix(5).map { $0 }
    }
    func export(_ m: Meeting) {
        let p = NSSavePanel(); p.nameFieldStringValue = m.displayTitle.replacingOccurrences(of: "/", with: "-") + ".md"
        if p.runModal() == .OK, let u = p.url { do { try m.markdown.write(to: u, atomically: true, encoding: .utf8) } catch { problem = error.localizedDescription } }
    }
}
