import NotewakeKit
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) var app
    let gate: GateModel
    var body: some View {
        @Bindable var app = app
        HStack(spacing: 0) {
            Sidebar().frame(width: 248)
            Rectangle().fill(Look.hair).frame(width: 1)
            Group { if let m = app.current { Page(meeting: m).id(m.id) } else { Shoreline() } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.page)
            if app.panelOpen, app.current != nil {
                Rectangle().fill(Look.hair).frame(width: 1)
                SidePanel().frame(width: 330)
            }
        }
        .foregroundStyle(Look.ink).tint(Look.deep).background(.windowBackground)
        .alert("Notewake", isPresented: Binding(get: { app.problem != nil }, set: { if !$0 { app.problem = nil } })) { Button("OK") {} } message: { Text(app.problem ?? "") }
        .onChange(of: app.payment) { _, body in
            guard let body else { return }
            Task { let r = await Publik.offerPlan(gate, body: body); if r.choice == "own_key" { app.choice = .mac }; gate.screen = nil; app.payment = nil }
        }
        .sheet(isPresented: Binding(get: { gate.screen != nil }, set: { _ in })) { GateView(gate: gate).frame(width: 460, height: 360) }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) var app
    @State private var folder: String?
    var groups: [(String, [Meeting])] {
        let list = app.visible.filter { folder == nil || $0.folder == folder }
        if !app.query.isEmpty { return [("Best matches", list)] }
        var out: [(String, [Meeting])] = []
        for m in list {
            let c = Calendar.current, d = c.isDateInToday(m.created) ? "Today" : c.isDateInYesterday(m.created) ? "Yesterday" : m.created.formatted(.dateTime.weekday(.wide).month().day())
            if out.last?.0 == d { out[out.count - 1].1.append(m) } else { out.append((d, [m])) }
        }
        return out
    }
    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("notewake").font(.system(size: 15, weight: .heavy)).fontWidth(.expanded)
                Spacer()
                Button { app.selected = nil } label: { Image(systemName: "calendar") }.help("What's next")
                Button { app.new() } label: { Image(systemName: "plus") }.help("New meeting (⌘N)")
            }.buttonStyle(.plain).padding(.top, 38)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Look.soft)
                TextField("Search everything said", text: $app.query).textFieldStyle(.plain)
            }.font(.system(size: 12.5)).padding(.horizontal, 9).frame(height: 30).background(Look.page, in: RoundedRectangle(cornerRadius: 7))
            if !app.folders.isEmpty {
                Picker("Folder", selection: $folder) { Text("All folders").tag(String?.none); ForEach(app.folders, id: \.self) { Text($0).tag(String?.some($0)) } }.labelsHidden().controlSize(.small)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(groups, id: \.0) { g in
                        Text(g.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(Look.soft).padding(.top, 12).padding(.leading, 8)
                        ForEach(g.1) { m in Row(meeting: m) }
                    }
                    if app.meetings.isEmpty { Text("Your meetings will collect here.").font(.system(size: 12)).foregroundStyle(Look.soft).padding(8) }
                }
            }.scrollIndicators(.never)
            SettingsLink { Label("Settings", systemImage: "slider.horizontal.3").font(.system(size: 12.5)) }.buttonStyle(.plain).foregroundStyle(Look.soft).padding(.bottom, 12)
        }.padding(.horizontal, 12).background(Material.ultraThin)
    }
}

struct Row: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        let on = app.selected == meeting.id
        Button { if app.selected != meeting.id { app.answers = [] }; app.selected = meeting.id; app.focusTime = nil; app.showRaw = meeting.blocks.isEmpty } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(app.recordingID == meeting.id ? Look.flare : on ? Look.deep : .clear).frame(width: 3, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(meeting.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(meeting.created.formatted(date: .omitted, time: .shortened) + (meeting.duration > 0 ? "  ·  \(clock(meeting.duration))" : "")).font(.system(size: 11)).foregroundStyle(Look.soft).monospacedDigit()
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 5).padding(.trailing, 6).background(on ? Look.page : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .contextMenu {
            Menu("Folder") {
                ForEach(app.folders, id: \.self) { f in Button(f) { app.edit(meeting.id) { $0.folder = f } } }
                Button("New folder…") { name = ""; naming = true }
                if meeting.folder != nil { Button("Remove from folder") { app.edit(meeting.id) { $0.folder = nil } } }
            }
            Button("Move to Trash", role: .destructive) { app.delete(meeting.id) }.disabled(app.recordingID == meeting.id)
        }
        .alert("New folder", isPresented: $naming) { TextField("Name", text: $name); Button("Add") { let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { app.edit(meeting.id) { $0.folder = n } } }; Button("Cancel", role: .cancel) {} }
    }
}

/// The first screen: what is next, and one way in.
struct Shoreline: View {
    @Environment(AppModel.self) var app
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.system(size: 28, weight: .bold)).fontWidth(.expanded)
            Text("Type what matters. Notewake listens to the rest, on this Mac, and fills in the gaps after.").font(.system(size: 14)).foregroundStyle(Look.soft).frame(maxWidth: 420, alignment: .leading)
            HStack { Button("Start a meeting") { app.new(); app.record() }.buttonStyle(Pill(tint: Look.flare, filled: true)); Button("Import a recording…") { app.importAudio() }.buttonStyle(Pill()) }
            if app.calendarOn {
                if app.events.isEmpty { Text("Nothing on the calendar today or tomorrow.").font(.system(size: 13)).foregroundStyle(Look.soft) }
                ForEach(app.events, id: \.eventIdentifier) { e in
                    HStack(spacing: 14) {
                        Text(e.startDate.formatted(date: .omitted, time: .shortened)).monospacedDigit().foregroundStyle(Look.soft).frame(width: 72, alignment: .leading)
                        Text(e.title ?? "Untitled").fontWeight(.medium).lineLimit(1); Spacer()
                        Button("Take notes") { app.new(title: e.title ?? ""); app.record() }.buttonStyle(Pill())
                    }.font(.system(size: 13)).frame(maxWidth: 520)
                }
            } else { Button("Show my calendar here") { app.connectCalendar() }.buttonStyle(.link) }
        }.padding(48).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct Page: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    @State private var draft = ""
    @State private var name = ""
    var live: Bool { app.recordingID == meeting.id }
    var raw: Bool { meeting.blocks.isEmpty || app.showRaw }
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                recordButton
                if !meeting.blocks.isEmpty { Picker("", selection: $app.showRaw) { Text("Finished").tag(false); Text("Typed").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize() }
                Spacer()
                if let b = app.busy { ProgressView().controlSize(.small); Text(b).font(.system(size: 12)).foregroundStyle(Look.soft).lineLimit(1); Button("Cancel") { app.cancelWork() }.buttonStyle(.link).font(.system(size: 12)) }
                else if !meeting.lines.isEmpty, !live {
                    Menu(app.shape.rawValue) { ForEach(Template.allCases) { s in Button(s.rawValue) { app.shape = s } } }.menuStyle(.borderlessButton).fixedSize()
                    Button(meeting.blocks.isEmpty ? "Finish my notes" : "Redo") { app.write(meeting.id) }.buttonStyle(Pill(tint: Look.deep, filled: meeting.blocks.isEmpty)).keyboardShortcut(.return, modifiers: .command)
                }
                Menu { Button("Copy as Markdown") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(meeting.markdown, forType: .string) }; Button("Save as Markdown…") { app.export(meeting) } } label: { Image(systemName: "square.and.arrow.up") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Button { withAnimation(.snappy) { app.panelOpen.toggle() } } label: { Image(systemName: "sidebar.right") }.buttonStyle(.plain).help("Transcript and questions")
            }.padding(.horizontal, 20).frame(height: 52)
            Ribbon(levels: meeting.levels, marks: Array(meeting.stamps.values), duration: meeting.duration, live: live, focus: app.focusTime) { jump($0) }.padding(.horizontal, 20)
            Rectangle().fill(Look.hair).frame(height: 1).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Name this meeting", text: $name).focused($naming).onAppear { name = meeting.title }
                        .onChange(of: name) { _, t in if t != meeting.title { app.edit(meeting.id) { $0.title = t } } }
                        .onChange(of: meeting.title) { _, t in if !naming, t != name { name = t } }
                        .textFieldStyle(.plain).font(.system(size: 26, weight: .bold)).fontWidth(.expanded)
                    Text(meeting.created.formatted(date: .complete, time: .shortened) + (meeting.writtenBy != nil && !raw ? "  ·  finished by \(meeting.writtenBy!)" : "")).font(.system(size: 12)).foregroundStyle(Look.soft).padding(.bottom, 14)
                    if raw { editor } else { ForEach(meeting.blocks) { BlockRow(meeting: meeting, block: $0) { jump($0) } } }
                }.frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 40).padding(.vertical, 28).frame(maxWidth: .infinity)
            }
        }
        .onAppear { if raw { typing = true } }
    }
    func jump(_ t: Double) { app.panelOpen = true; app.panel = .transcript; app.focusTime = t }
    var recordButton: some View {
        Button { app.selected = meeting.id; app.toggleRecording() } label: {
            HStack(spacing: 7) {
                if app.starting || app.stopping { ProgressView().controlSize(.mini) } else { RoundedRectangle(cornerRadius: live ? 2 : 5).frame(width: 9, height: 9) }
                Text(live ? "Stop  \(clock(app.elapsed))" : meeting.duration > 0 ? "Keep recording" : "Record").monospacedDigit()
            }
        }.buttonStyle(Pill(tint: Look.flare, filled: live || meeting.duration == 0)).disabled(app.starting || app.stopping || (app.recordingID != nil && !live)).keyboardShortcut("r", modifiers: .command)
    }
    var editor: some View {
        // The box owns its text while you type. Feeding every keystroke back through the model dropped letters during a recording.
        TextEditor(text: $draft)
            .font(.system(size: 15)).lineSpacing(6).scrollContentBackground(.hidden).scrollDisabled(true).focused($typing).frame(minHeight: 320).padding(.leading, -5)
            .overlay(alignment: .topLeading) { if draft.isEmpty { Text("A few words are enough. The transcript has the rest.").font(.system(size: 15)).foregroundStyle(Look.soft.opacity(0.7)).allowsHitTesting(false) } }
            .onAppear { draft = meeting.notes }
            .onChange(of: draft) { _, t in if t != meeting.notes { let now = live ? app.elapsed : nil; app.edit(meeting.id) { $0.editNotes(t, now: now) } } }
            .onChange(of: meeting.notes) { _, t in if !typing, t != draft { draft = t } } // changed from outside, by an assistant
    }
}

/// Your words are dark with an orange edge; what was filled in is lighter, with the time it was said.
struct BlockRow: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting, block: Block, jump: (Double) -> Void
    var body: some View {
        if block.kind == .heading { Text(block.text).font(.system(size: 16, weight: .bold)).padding(.top, 16).padding(.bottom, 2) } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if block.kind == .task {
                    Button { app.edit(meeting.id) { m in if let i = m.blocks.firstIndex(where: { $0.id == block.id }) { m.blocks[i].done.toggle() } } } label: { Image(systemName: block.done ? "checkmark.square.fill" : "square").foregroundStyle(Look.deep) }.buttonStyle(.plain).accessibilityLabel(block.done ? "Mark not done" : "Mark done")
                } else { RoundedRectangle(cornerRadius: 1).fill(block.mine ? Look.flare : Look.hair).frame(width: block.mine ? 3 : 6, height: block.mine ? 13 : 2).frame(width: 8).alignmentGuide(.firstTextBaseline) { d in block.mine ? d[.bottom] - 1 : d[.bottom] + 4 } }
                Text(block.text).font(.system(size: 14.5, weight: block.mine ? .semibold : .regular)).foregroundStyle(block.mine ? Look.ink : Look.ink.opacity(0.78)).strikethrough(block.done).textSelection(.enabled).lineSpacing(3)
                Spacer(minLength: 8)
                if let t = block.at { Button(clock(t)) { jump(t) }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Look.deep).help("See where this was said") }
            }.padding(.vertical, 3).padding(.leading, block.mine || block.kind == .task ? 0 : 14)
        }
    }
}

struct SidePanel: View {
    @Environment(AppModel.self) var app
    @State private var question = ""
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            Picker("", selection: $app.panel) { ForEach(AppModel.Panel.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).frame(height: 52)
            if app.panel == .transcript { transcript } else { ask }
        }.background(Look.shore)
    }
    var transcript: some View {
        ScrollViewReader { p in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    let lines = app.current?.lines ?? [], near = app.focusTime.flatMap { t in lines.last { $0.start <= t + 0.5 }?.id ?? lines.first?.id }
                    ForEach(lines) { l in said(l.speaker.label, l.start, l.text, mine: l.speaker == .you, lit: l.id == near).id(l.id) }
                    if app.recordingID == app.selected { ForEach([Speaker.them, .you], id: \.self) { s in if let t = app.partial[s] { said(s.label, nil, t, mine: s == .you, lit: false).opacity(0.55) } } }
                    if lines.isEmpty, app.partial.isEmpty { Text(app.recordingID == app.selected ? "Listening. Words appear here as people talk." : "Press Record and the conversation appears here, transcribed on this Mac.").font(.system(size: 13)).foregroundStyle(Look.soft) }
                    Color.clear.frame(height: 1).id("end")
                }.padding(16)
            }
            .onChange(of: app.current?.lines.count) { if app.recordingID == app.selected { withAnimation { p.scrollTo("end", anchor: .bottom) } } }
            .onChange(of: app.focusTime) { _, t in if let t, let l = app.current?.lines.last(where: { $0.start <= t + 0.5 }) { withAnimation(.snappy) { p.scrollTo(l.id, anchor: .center) } } }
        }
    }
    func said(_ who: String, _ at: Double?, _ text: String, mine: Bool, lit: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(who).fontWeight(.semibold).foregroundStyle(mine ? Look.flare : Look.deep); if let at { Text(clock(at)).monospacedDigit().foregroundStyle(Look.soft) } }.font(.system(size: 11))
            Text(text).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(lit ? 8 : 0).background(lit ? Look.wash : .clear, in: RoundedRectangle(cornerRadius: 7))
    }
    var ask: some View {
        @Bindable var app = app
        return VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if app.answers.isEmpty {
                        Text("Ask about what was said. Answers point to the moment.").font(.system(size: 13)).foregroundStyle(Look.soft)
                        ForEach(["What did we decide?", "What do I owe people?", "Draft a short follow-up email"], id: \.self) { q in Button(q) { app.ask(q) }.buttonStyle(Pill()).disabled(app.busy != nil) }
                    }
                    ForEach(Array(app.answers.enumerated()), id: \.offset) { _, x in
                        VStack(alignment: .leading, spacing: 5) { Text(x.q).font(.system(size: 13, weight: .semibold)); Text((try? AttributedString(markdown: x.a, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(x.a)).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled) }
                    }
                    if let b = app.busy { HStack { ProgressView().controlSize(.small); Text(b).font(.system(size: 12)).foregroundStyle(Look.soft) } }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("Search all meetings", isOn: $app.askEverything).toggleStyle(.checkbox).font(.system(size: 12))
            TextField("Ask a question", text: $question).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 10).frame(height: 34).background(Look.page, in: RoundedRectangle(cornerRadius: 8))
                .onSubmit { let q = question.trimmingCharacters(in: .whitespaces); if !q.isEmpty, app.busy == nil { question = ""; app.ask(q) } }
        }.padding(16)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) var app
    @State private var status: [String: String] = [:]
    var body: some View {
        @Bindable var app = app
        Form {
            Section("Who finishes your notes") {
                Picker("Writer", selection: $app.choice) { ForEach(WriterChoice.allCases) { Text($0.label).tag($0) } }
                Text(app.choice.detail).font(.callout).foregroundStyle(.secondary)
                if app.choice == .mac, let p = LocalEngine.problem { Text(p).font(.callout).foregroundStyle(Look.flare) }
            }
            Section("Microphone") { Picker("Your side", selection: $app.microphone) { Text("Same as the Mac").tag(""); ForEach(Microphones.all(), id: \.uid) { Text($0.name).tag($0.uid) } } }
            Section("Names to listen for") {
                TextField("Names", text: $app.names, prompt: Text("Marisol, Oak Street, SSO"), axis: .vertical).labelsHidden().lineLimit(2...4)
                Text("People, companies and jargon, separated by commas. Words you type during a meeting count too.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Language") { Picker("Meetings are in", selection: $app.language) { ForEach(["en_US", "en_GB", "en_IN", "es_ES", "es_MX", "fr_FR", "de_DE", "it_IT", "pt_BR", "hi_IN", "ja_JP", "ko_KR", "zh_CN"], id: \.self) { Text(Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0) }; if !["en_US"].contains(app.language) { Text("Current: \(app.language)").tag(app.language) } } }
            Section("Let Claude or Codex read your meetings") {
                ForEach([CommandEngine.Tool.claude, .codex], id: \.rawValue) { t in
                    HStack { Text(t == .claude ? "Claude Code" : "Codex"); Spacer(); if let s = status[t.rawValue] { Text(s).font(.caption).foregroundStyle(.secondary) }
                        Button("Copy command") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(AppModel.connectCommand(t), forType: .string) }
                        Button("Connect") { status[t.rawValue] = "Connecting…"; Task { status[t.rawValue] = await app.connect(t) } }.disabled(CommandEngine.find(t.rawValue) == nil) }
                }
                Text("Adds a local MCP server. It reads your meetings and can save finished notes. What it reads goes to that assistant's company.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Your data") { Button("Show my meetings in Finder") { NSWorkspace.shared.open(app.library.folder) }; Text("Audio is never saved. Notes and transcripts stay in this folder.").font(.callout).foregroundStyle(.secondary) }
        }.formStyle(.grouped).frame(width: 540, height: 560)
    }
}
