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
    var query = "" { didSet { if !query.isEmpty { selected = nil; place = .home } } }
    var folder: String?
    /// Someone's id, or a company name, when their page is open.
    var person: String?
    var place = Place.home
    enum Place { case home, chat, people, recipes, about }
    var about = "" { didSet { if about != library.about { library.about = about } } }
    var recipes: [Recipe] = []
    var shapes: [NoteShape] = []
    /// Another app just started using the microphone.
    var callSeen = false
    var pasting = false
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
    var shape: String { didSet { UserDefaults.standard.set(shape, forKey: "shape") } }
    var language: String { didSet { UserDefaults.standard.set(language, forKey: "language") } }

    var hook: String { didSet { UserDefaults.standard.set(hook, forKey: "hook") } }
    var watchCalls: Bool { didSet { UserDefaults.standard.set(watchCalls, forKey: "watchCalls"); if !watchCalls { callSeen = false } } }
    var microphone: String { didSet { UserDefaults.standard.set(microphone, forKey: "microphone") } }
    var names: String { didSet { UserDefaults.standard.set(names, forKey: "names") } }
    /// Names from Settings, plus capitalised words in this meeting's title and typed notes.
    func terms(for m: Meeting?) -> [String] {
        let own = names.components(separatedBy: CharacterSet(charactersIn: ",\n")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let seen = "\(m?.title ?? "") \(m?.notes ?? "") \(m?.attendees.map(\.name).joined(separator: " ") ?? "")".components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 && $0.first!.isUppercase }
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
        shape = d.string(forKey: "shape") ?? "General"
        language = d.string(forKey: "language") ?? Locale.current.identifier
        microphone = d.string(forKey: "microphone") ?? ""
        names = d.string(forKey: "names") ?? ""
        hook = d.string(forKey: "hook") ?? ""; watchCalls = d.object(forKey: "watchCalls") as? Bool ?? true
        try? library.prepare(); reload(); loadExtras(); about = library.about
        // Picks up notes that Claude or Codex saved through the MCP server.
        watcher = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendarOn = true; loadEvents() }
    }

    private let calls = MeetingWatch()
    private func beat() {
        reload()
        if watchCalls, calls.started(ours: recordingID != nil || starting || stopping) { callSeen = true; NSApp.requestUserAttention(.informationalRequest) }
        if place != .about, about != library.about { about = library.about } // an assistant may have rewritten it
    }
    func loadExtras() { recipes = library.recipes; shapes = library.shapes }
    func saveRecipe(_ r: Recipe, was: String?) { var o = library.own; o.recipes.removeAll { $0.name == was || $0.name == r.name }; o.recipes.insert(r, at: 0); library.own = o; loadExtras() }
    func saveShape(_ r: NoteShape, was: String?) { var o = library.own; o.shapes.removeAll { $0.name == was || $0.name == r.name }; o.shapes.insert(r, at: 0); library.own = o; loadExtras() }
    func remove(_ name: String, recipe: Bool) { var o = library.own; if recipe { o.recipes.removeAll { $0.name == name } } else { o.shapes.removeAll { $0.name == name } }; library.own = o; loadExtras() }
    func mine(_ name: String, recipe: Bool) -> Bool { recipe ? library.own.recipes.contains { $0.name == name } : library.own.shapes.contains { $0.name == name } }
    /// What a question outside a meeting covers: the open folder, the open person, or everything.
    var scope: [Meeting] { meetings.filter { (folder == nil || $0.folder == folder) && (person == nil || $0.has(person!)) } }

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
    func home(_ f: String? = nil) { if folder != f || person != nil { answers = [] }; query = ""; folder = f; person = nil; selected = nil; place = .home }
    func go(_ p: Place) { if !query.isEmpty { query = "" }; if place != p || person != nil || folder != nil { answers = [] }; selected = nil; person = nil; folder = nil; place = p }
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

    @discardableResult func new(title: String = "", people: [String]? = nil) -> UUID {
        let m = Meeting(title: title, folder: folder, people: people); meetings.insert(m, at: 0); selected = m.id; showRaw = false; answers = []; flush(m.id); return m.id
    }
    func delete(_ id: UUID) {
        guard id != recordingID else { return }
        unsaved[id]?.cancel(); unsaved[id] = nil
        do { try library.trash(id); meetings.removeAll { $0.id == id }; if selected == id { selected = nil } } catch { problem = error.localizedDescription }
    }

    // MARK: Recording
    func toggleRecording() { recordingID == nil ? record() : stop() }
    func record() {
        callSeen = false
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
                let blocks = try await w.finish(m, shape: library.shape(shape)) { p in Task { @MainActor in self.progress = p } }
                let name = m.title.isEmpty ? (try? await w.title(m)) ?? "" : m.title
                try Task.checkCancellation()
                withAnimation(.snappy) { edit(id) { $0.blocks = blocks; $0.writtenBy = e.name; if $0.title.isEmpty { $0.title = name } }; showRaw = false }
                flush(id)
            } catch { fail(error) }
        }
    }
    func cancelWork() { work?.cancel(); busy = nil }
    /// A typed question, or a recipe run by name.
    func ask(_ q: String, recipe: Recipe? = nil) {
        let here = current.flatMap { askEverything ? nil : $0 }, base = here.map { [$0] } ?? (current == nil ? scope : meetings)
        if recipe == nil, let known = Writer.owed(q, in: base) { answers.append((q, known)); return }
        var pool = base
        if here == nil {
            let ranked = recipe == nil ? Library.rank(q, in: base, limit: 6).map(\.meeting) : []
            pool = ranked.isEmpty ? Array(base.filter { !$0.lines.isEmpty || !$0.notes.isEmpty }.prefix(12)) : ranked
        }
        guard !pool.isEmpty else { answers.append((q, "There are no meetings here yet.")); return }
        let earlier = answers.map { (q: $0.q, a: $0.a) }, me = about
        busy = recipe != nil ? "Working on \(q)" : "Reading \(pool.count == 1 ? "this meeting" : "your meetings")"; progress = 0
        work = Task {
            defer { busy = nil }
            do {
                let w = Writer(try engine())
                let a = recipe == nil && earlier.isEmpty && here != nil ? try await w.ask(q, about: pool) : try await w.run(recipe?.prompt ?? "Answer this in at most five short sentences or bullets, and name the meeting: \(q)", about: pool, me: me, earlier: recipe == nil ? earlier : [])
                try Task.checkCancellation(); answers.append((q, a))
            } catch { fail(error) }
        }
    }
    func earlier(_ m: Meeting) -> [Meeting] { Library.earlier(m, in: meetings) }
    func prepare(_ m: Meeting) {
        let past = earlier(m); guard !past.isEmpty, busy == nil else { return }
        busy = "Getting you ready"; progress = 0
        work = Task { defer { busy = nil }; do { let t = try await Writer(engine()).brief(for: m, from: past); try Task.checkCancellation(); edit(m.id) { $0.brief = t } } catch { fail(error) } }
    }
    func writeAbout() {
        let pool = meetings.filter { !$0.lines.isEmpty || !$0.notes.isEmpty }; guard !pool.isEmpty, busy == nil else { return }
        busy = "Reading your meetings"; progress = 0
        work = Task { defer { busy = nil }; do { let t = try await Writer(engine()).portrait(from: Array(pool.prefix(20)), now: about); try Task.checkCancellation(); about = t } catch { fail(error) } }
    }
    func sendOut(_ m: Meeting) {
        busy = "Sending"; work = Task { defer { busy = nil }; do { try await Hook.send(hook, m) } catch { fail(error) } }
    }
    func paste(_ text: String, title: String) {
        let l = Meeting.lines(from: text); guard !l.isEmpty else { problem = "There is no text to read there."; return }
        let id = new(title: title); edit(id) { $0.lines = l; $0.duration = l.last!.start + 5 }; flush(id); write(id)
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
    static func people(_ e: EKEvent) -> [String]? {
        let l = (e.attendees ?? []).filter { !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource }.compactMap { p -> String? in
            let mail = p.url.scheme?.lowercased() == "mailto" ? String(p.url.absoluteString.dropFirst(7)).removingPercentEncoding : nil
            return Person([p.name.flatMap { $0.contains("@") ? nil : $0 } ?? "", mail.map { "<\($0)>" } ?? ""].joined(separator: " "))?.text
        }
        return l.isEmpty ? nil : l
    }
    func exportAll() {
        let p = NSSavePanel(); p.nameFieldStringValue = "Notewake.csv"
        if p.runModal() == .OK, let u = p.url { do { try Meeting.csv(meetings).write(to: u, atomically: true, encoding: .utf8) } catch { problem = error.localizedDescription } }
    }
    func export(_ m: Meeting) {
        let p = NSSavePanel(); p.nameFieldStringValue = m.displayTitle.replacingOccurrences(of: "/", with: "-") + ".md"
        if p.runModal() == .OK, let u = p.url { do { try m.markdown.write(to: u, atomically: true, encoding: .utf8) } catch { problem = error.localizedDescription } }
    }
}
