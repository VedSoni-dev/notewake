import NotewakeKit
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) var app
    let gate: GateModel
    var body: some View {
        @Bindable var app = app
        HStack(spacing: 0) {
            Sidebar().frame(width: 216)
            Rectangle().fill(Look.hair).frame(width: 1)
            Group {
                if let m = app.current { Page(meeting: m).id(m.id) } else {
                    switch app.place { case .home: Home(); case .chat: Chat(); case .people: People(); case .recipes: Recipes(); case .about: About() }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Look.page)
            if app.panelOpen, app.current != nil {
                Rectangle().fill(Look.hair).frame(width: 1)
                SidePanel().frame(width: 330)
            }
        }
        .foregroundStyle(Look.ink).tint(Look.ink).background(Look.page)
        .overlay(alignment: .topTrailing) { if app.callSeen, app.recordingID == nil { CallSeen().padding(18).transition(.move(edge: .top).combined(with: .opacity)) } }
        .animation(.snappy, value: app.callSeen)
        .sheet(isPresented: $app.pasting) { PasteSheet() }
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
    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(Look.soft)
                TextField("Search", text: $app.query).textFieldStyle(.plain)
            }.font(.system(size: 13)).padding(.horizontal, 10).frame(height: 32).background(Look.wash, in: RoundedRectangle(cornerRadius: 9)).padding(.top, 48).padding(.bottom, 10)
            item("Home", "house", on: app.selected == nil && app.folder == nil && app.query.isEmpty && app.place == .home) { app.home() }
            item("Chat", "bubble.left", on: app.selected == nil && app.place == .chat && app.folder == nil && app.person == nil) { app.go(.chat) }
            item("People", "person.2", on: app.selected == nil && app.place == .people) { app.go(.people) }
            item("Recipes", "text.badge.star", on: app.selected == nil && app.place == .recipes) { app.go(.recipes) }
            item("About me", "person.text.rectangle", on: app.selected == nil && app.place == .about) { app.go(.about) }
            if let id = app.recordingID, let m = app.meetings.first(where: { $0.id == id }) {
                item(m.displayTitle, "waveform", tint: Look.flare, on: app.selected == id) { app.open(m); app.showRaw = true }
            }
            if !app.folders.isEmpty {
                Text("Folders").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Look.soft).padding(.top, 18).padding(.leading, 10).padding(.bottom, 4)
                ForEach(app.folders, id: \.self) { f in item(f, "folder", on: app.selected == nil && app.folder == f && app.query.isEmpty) { app.home(f) } }
            }
            Spacer()
            SettingsLink { label("Settings", "gearshape", Look.soft) }.buttonStyle(.plain).padding(.bottom, 12)
        }.padding(.horizontal, 12).background(Look.shore)
    }
    func label(_ t: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 9) { Image(systemName: icon).foregroundStyle(tint).frame(width: 17); Text(t).lineLimit(1); Spacer(minLength: 0) }
            .font(.system(size: 13)).padding(.horizontal, 10).frame(height: 31).contentShape(Rectangle())
    }
    func item(_ t: String, _ icon: String, tint: Color = Look.soft, on: Bool, go: @escaping () -> Void) -> some View {
        Button(action: go) { label(t, icon, tint).background(on ? Look.wash : .clear, in: RoundedRectangle(cornerRadius: 9)) }.buttonStyle(.plain)
    }
}

struct Row: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    @State private var naming = false
    @State private var name = ""
    @State private var over = false
    var body: some View {
        let live = app.recordingID == meeting.id
        Button { app.open(meeting) } label: {
            HStack(spacing: 13) {
                Image(systemName: live ? "waveform" : "doc.text").font(.system(size: 14)).foregroundStyle(live ? Look.flare : Look.soft).frame(width: 34, height: 34).background(Look.wash, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(meeting.displayTitle).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Text([live ? "Recording" : meeting.duration > 0 ? clock(meeting.duration) : "Notes only", meeting.folder].compactMap { $0 }.joined(separator: "  ·  ")).font(.system(size: 12)).foregroundStyle(Look.soft).monospacedDigit()
                }
                Spacer(minLength: 8)
                Text(meeting.created.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).foregroundStyle(Look.soft).monospacedDigit()
            }.padding(.horizontal, 10).padding(.vertical, 8).background(over ? Look.shore : .clear, in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }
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

/// The first screen: what is next, then everything so far.
struct Home: View {
    @Environment(AppModel.self) var app
    var groups: [(String, [Meeting])] {
        let list = app.visible.filter { app.folder == nil || !app.query.isEmpty || $0.folder == app.folder }
        if !app.query.isEmpty { return list.isEmpty ? [] : [("Best matches", list)] }
        var out: [(String, [Meeting])] = []
        for m in list {
            let c = Calendar.current, d = c.isDateInToday(m.created) ? "Today" : c.isDateInYesterday(m.created) ? "Yesterday" : m.created.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            if out.last?.0 == d { out[out.count - 1].1.append(m) } else { out.append((d, [m])) }
        }
        return out
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(app.query.isEmpty ? app.folder ?? "Coming up" : "Search").font(Look.title(30)); Spacer()
                    Menu { Button("Import a recording…") { app.importAudio() }; Button("Paste a transcript…") { app.pasting = true } } label: { Image(systemName: "square.and.arrow.down") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(Look.soft).accessibilityLabel("Import").padding(.trailing, 8)
                    Button { app.new() } label: { Label("New note", systemImage: "plus") }.buttonStyle(Pill(filled: true)).help("New meeting (⌘N)")
                }.padding(.bottom, 18)
                if app.query.isEmpty, app.folder == nil { upcoming.padding(.bottom, 14) }
                ForEach(groups, id: \.0) { g in
                    Text(g.0).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Look.soft).padding(.top, 20).padding(.bottom, 6).padding(.leading, 10)
                    ForEach(g.1) { Row(meeting: $0) }
                }
                if groups.isEmpty { Text(app.query.isEmpty ? "Your notes will collect here." : "Nothing said or typed matches that.").font(.system(size: 13)).foregroundStyle(Look.soft).padding(10).padding(.top, 14) }
            }.frame(maxWidth: 680).padding(.horizontal, 40).padding(.top, 60).padding(.bottom, 120).frame(maxWidth: .infinity)
        }.overlay(alignment: .bottom) { if app.query.isEmpty { AskDock(hint: app.folder.map { "Ask about \($0)" } ?? "Ask anything about your meetings") { app.place = .chat } } }
    }
    var upcoming: some View {
        HStack(alignment: .top, spacing: 22) {
            HStack(alignment: .top, spacing: 9) {
                Text(Date().formatted(.dateTime.day())).font(Look.title(38)).monospacedDigit()
                VStack(alignment: .leading, spacing: 1) { Text(Date().formatted(.dateTime.month(.wide))).fontWeight(.medium); Text(Date().formatted(.dateTime.weekday(.wide))).foregroundStyle(Look.soft) }.font(.system(size: 12.5)).padding(.top, 8)
            }.frame(width: 138, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                if !app.calendarOn {
                    Text("See your next meetings here.").foregroundStyle(Look.soft)
                    Button("Connect calendar") { app.connectCalendar() }.buttonStyle(Pill())
                } else if app.events.isEmpty { Text("Nothing on the calendar today or tomorrow.").foregroundStyle(Look.soft).padding(.vertical, 12) }
                ForEach(app.events, id: \.eventIdentifier) { e in
                    HStack(spacing: 11) {
                        Capsule().fill(Look.deep.opacity(0.6)).frame(width: 3, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title ?? "Untitled").fontWeight(.medium).lineLimit(1)
                            Text((Calendar.current.isDateInToday(e.startDate) ? "" : "Tomorrow, ") + e.startDate.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).foregroundStyle(Look.soft).monospacedDigit()
                        }
                        Spacer(); if let p = AppModel.people(e), !app.earlier(Meeting(people: p)).isEmpty { Button("Prepare") { let id = app.new(title: e.title ?? "", people: p); if let m = app.meetings.first(where: { $0.id == id }) { app.prepare(m) } }.buttonStyle(Pill()) }
                        Button("Take notes") { app.new(title: e.title ?? "", people: AppModel.people(e)); app.record() }.buttonStyle(Pill()).disabled(app.recordingID != nil || app.starting)
                    }
                }
            }.font(.system(size: 13.5)).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
        }.padding(20).background(Look.card, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Look.hair))
    }
}

struct Page: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    @State private var draft = ""
    @State private var name = ""
    @State private var question = ""
    var live: Bool { app.recordingID == meeting.id }
    var raw: Bool { meeting.blocks.isEmpty || app.showRaw }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { app.selected = nil } label: { Label(app.folder ?? "Home", systemImage: "chevron.left") }.help("Back to your notes")
                Spacer()
                Menu { Button("Copy as Markdown") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(meeting.markdown, forType: .string) }; Button("Save as Markdown…") { app.export(meeting) }; Divider(); Button("Draft follow-up email") { follow() }.disabled(meeting.lines.isEmpty || app.busy != nil); Button(app.hook.contains("hooks.slack.com") ? "Send to Slack" : "Send to webhook") { app.sendOut(meeting) }.disabled(app.hook.isEmpty || meeting.blocks.isEmpty || app.busy != nil) } label: { Image(systemName: "square.and.arrow.up") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Share")
                Button { withAnimation(.snappy) { app.panelOpen.toggle() } } label: { Image(systemName: "sidebar.right") }.help("Transcript and questions").accessibilityLabel("Transcript and questions")
            }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Look.soft).padding(.horizontal, 20).frame(height: 48)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("New note", text: $name, axis: .vertical).focused($naming).onAppear { name = meeting.title }
                        .onChange(of: name) { _, t in if t.contains("\n") { name = t.replacingOccurrences(of: "\n", with: ""); typing = true } else if t != meeting.title { app.edit(meeting.id) { $0.title = t } } }
                        .onChange(of: meeting.title) { _, t in if !naming, t != name { name = t } }
                        .textFieldStyle(.plain).font(Look.title(32))
                    HStack(spacing: 7) {
                        Chip(icon: "calendar", text: Calendar.current.isDateInToday(meeting.created) ? "Today" : meeting.created.formatted(.dateTime.month(.abbreviated).day()))
                        if meeting.duration > 0 { Chip(icon: "clock", text: clock(meeting.duration)) }
                        PeopleChip(meeting: meeting)
                        if let f = meeting.folder { Chip(icon: "folder", text: f) }
                        if let w = meeting.writtenBy, !raw { Chip(icon: "sparkle", text: w) }
                        Spacer(minLength: 0)
                        if !meeting.blocks.isEmpty { versions }
                    }.padding(.top, 6).padding(.bottom, 20)
                    if meeting.lines.isEmpty { Brief(meeting: meeting) }
                    if raw { editor } else { ForEach(meeting.blocks) { BlockRow(meeting: meeting, block: $0) { jump($0) } } }
                }.frame(maxWidth: 660, alignment: .leading).padding(.horizontal, 40).padding(.top, 22).padding(.bottom, 130).frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .bottom) { dock }
        .onAppear { if raw { typing = true } }
    }
    func jump(_ t: Double) { withAnimation(.snappy) { app.panelOpen = true }; app.panel = .transcript; app.focusTime = t }

    /// Finished notes, or exactly what you typed.
    var versions: some View {
        HStack(spacing: 2) {
            ForEach([(false, "sparkle", "Finished notes"), (true, "pencil", "What you typed")], id: \.1) { r, icon, tip in
                Button { app.showRaw = r } label: { Image(systemName: icon).font(.system(size: 11.5)).frame(width: 28, height: 22).foregroundStyle(app.showRaw == r ? Look.ink : Look.soft).background(app.showRaw == r ? Look.card : .clear, in: Capsule()).contentShape(Rectangle()) }.help(tip).accessibilityLabel(tip)
            }
        }.buttonStyle(.plain).padding(2).background(Look.wash, in: Capsule())
    }
    var dock: some View {
        VStack(spacing: 12) {
            if let b = app.busy {
                HStack(spacing: 9) { ProgressView().controlSize(.small); Text(b).lineLimit(1); Button("Cancel") { app.cancelWork() }.buttonStyle(.plain).foregroundStyle(Look.soft) }.font(.system(size: 12.5)).padding(.horizontal, 16).modifier(Floating())
            } else if !meeting.lines.isEmpty, !live, raw || meeting.blocks.isEmpty {
                Button { app.write(meeting.id) } label: { Label(meeting.blocks.isEmpty ? "Finish my notes" : "Finish them again", systemImage: "sparkle").padding(.horizontal, 6) }.buttonStyle(Pill(filled: true)).keyboardShortcut(.return, modifiers: .command)
            }
            if question.hasPrefix("/") { RecipeList(typed: question, many: false, pick: run).frame(maxWidth: 600) }
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    recordButton
                    Button { withAnimation(.snappy) { app.panelOpen = !(app.panelOpen && app.panel == .transcript); app.panel = .transcript } } label: { Image(systemName: "text.quote").font(.system(size: 12.5)).foregroundStyle(Look.soft).frame(width: 34, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).help("Show the transcript").accessibilityLabel("Show the transcript")
                }.padding(.leading, 16).padding(.trailing, 6).modifier(Floating())
                HStack(spacing: 8) {
                    TextField("Ask about this meeting, or / for recipes", text: $question).textFieldStyle(.plain).font(.system(size: 13.5)).onSubmit(send)
                    if !meeting.lines.isEmpty, !live {
                        Menu(app.library.shape(app.shape).name) { ForEach(app.shapes) { s in Button(s.name) { app.shape = s.name; app.write(meeting.id) } }; Divider(); Button("Make your own…") { app.go(.recipes) } }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12.5)).foregroundStyle(Look.soft).help("Rewrite the notes in another shape").disabled(app.busy != nil)
                    }
                    Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(Look.page).frame(width: 28, height: 28).background(question.isEmpty ? Look.soft.opacity(0.45) : Look.ink, in: Circle()) }.buttonStyle(.plain).disabled(question.isEmpty || app.busy != nil).accessibilityLabel("Ask")
                }.padding(.leading, 18).padding(.trailing, 9).modifier(Floating())
            }.frame(maxWidth: 600)
        }.padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 20).frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Look.page.opacity(0), Look.page], startPoint: .top, endPoint: .center).allowsHitTesting(false))
    }
    func follow() { if let r = app.recipes.first(where: { $0.name == "Follow-up email" }) { run(r) } }
    func run(_ r: Recipe) { guard app.busy == nil else { return }; question = ""; app.askEverything = false; withAnimation(.snappy) { app.panelOpen = true }; app.panel = .ask; app.ask(r.name, recipe: r) }
    func send() {
        let q = question.trimmingCharacters(in: .whitespaces); guard !q.isEmpty, app.busy == nil else { return }
        if q.hasPrefix("/") { if let r = RecipeList.match(q, app.recipes, many: false).first { run(r) }; return }
        question = ""; withAnimation(.snappy) { app.panelOpen = true }; app.panel = .ask; app.ask(q)
    }
    var recordButton: some View {
        Button { app.selected = meeting.id; app.toggleRecording() } label: {
            HStack(spacing: 9) {
                if app.starting || app.stopping { ProgressView().controlSize(.mini) } else { Bars(levels: meeting.levels, live: live).foregroundStyle(Look.flare) }
                Text(live ? clock(app.elapsed) : meeting.duration > 0 ? "Resume" : "Record").monospacedDigit()
                if live { RoundedRectangle(cornerRadius: 2.5).fill(Look.flare).frame(width: 11, height: 11) }
            }.font(.system(size: 13, weight: .medium)).fixedSize().frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(app.starting || app.stopping || (app.recordingID != nil && !live)).keyboardShortcut("r", modifiers: .command)
        .help(live ? "Stop (⌘R)" : "Record (⌘R)").accessibilityLabel(live ? "Stop recording" : meeting.duration > 0 ? "Resume recording" : "Record")
    }
    var editor: some View {
        // The box owns its text while you type. Feeding every keystroke back through the model dropped letters during a recording.
        TextEditor(text: $draft)
            .font(.system(size: 15.5)).lineSpacing(6).scrollContentBackground(.hidden).scrollDisabled(true).focused($typing).frame(minHeight: 320).padding(.leading, -5)
            .overlay(alignment: .topLeading) { if draft.isEmpty { Text("Write notes…").font(.system(size: 15.5)).foregroundStyle(Look.soft.opacity(0.7)).allowsHitTesting(false) } }
            .onAppear { draft = meeting.notes }
            .onChange(of: draft) { _, t in if t != meeting.notes { let now = live ? app.elapsed : nil; app.edit(meeting.id) { $0.editNotes(t, now: now) } } }
            .onChange(of: meeting.notes) { _, t in if !typing, t != draft { draft = t } } // changed from outside, by an assistant
    }
}

/// Your words are in full ink; what was filled in is grey. Point at a line for the time it was said.
struct BlockRow: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting, block: Block, jump: (Double) -> Void
    @State private var over = false
    var body: some View {
        if block.kind == .heading { Text(block.text).font(.system(size: 17, weight: .semibold)).padding(.top, 18).padding(.bottom, 2) } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if block.kind == .task {
                    Button { app.edit(meeting.id) { m in if let i = m.blocks.firstIndex(where: { $0.id == block.id }) { m.blocks[i].done.toggle() } } } label: { Image(systemName: block.done ? "checkmark.circle.fill" : "circle").foregroundStyle(block.done ? Look.deep : Look.soft) }.buttonStyle(.plain).accessibilityLabel(block.done ? "Mark not done" : "Mark done")
                } else { Text("•").foregroundStyle(block.mine ? Look.ink : Look.soft).frame(width: 10) }
                Text(block.text).foregroundStyle(block.mine ? Look.ink : Look.soft).strikethrough(block.done).textSelection(.enabled).lineSpacing(4)
                Spacer(minLength: 8)
                if let t = block.at { Button { jump(t) } label: { HStack(spacing: 4) { Image(systemName: "magnifyingglass"); Text(clock(t)).monospacedDigit() } }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Look.soft).opacity(over ? 1 : 0.45).help("See where this was said") }
            }.font(.system(size: 15)).padding(.vertical, 3).padding(.leading, block.mine || block.kind == .task ? 0 : 18).contentShape(Rectangle()).onHover { over = $0 }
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
            if app.panel == .transcript {
                if let m = app.current, !m.levels.isEmpty { Ribbon(levels: m.levels, marks: Array(m.stamps.values), duration: m.duration, live: app.recordingID == m.id, focus: app.focusTime) { app.focusTime = $0 }.padding(.horizontal, 16) }
                transcript
            } else { ask }
        }.background(Look.shore)
    }
    var transcript: some View {
        ScrollViewReader { p in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    let lines = app.current?.lines ?? [], near = app.focusTime.flatMap { t in lines.last { $0.start <= t + 0.5 }?.id ?? lines.first?.id }
                    ForEach(lines) { l in said(l.speaker.label, l.start, l.text, mine: l.speaker == .you, lit: l.id == near).id(l.id) }
                    if app.recordingID == app.selected { ForEach([Speaker.them, .you], id: \.self) { s in if let t = app.partial[s] { said(s.label, nil, t, mine: s == .you, lit: false).opacity(0.55) } } }
                    if lines.isEmpty, app.partial.isEmpty { Text(app.recordingID == app.selected ? "Listening. Words appear here as people talk." : "Record, and the conversation appears here, transcribed on this Mac.").font(.system(size: 13)).foregroundStyle(Look.soft) }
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
                        ForEach(app.recipes.filter { !$0.many }.prefix(6)) { r in Button(r.name) { app.askEverything = false; app.ask(r.name, recipe: r) }.buttonStyle(Pill()).disabled(app.busy != nil) }
                    }
                    Answers(people: app.current?.attendees ?? [])
                    if let b = app.busy { HStack { ProgressView().controlSize(.small); Text(b).font(.system(size: 12)).foregroundStyle(Look.soft) } }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("Search all meetings", isOn: $app.askEverything).toggleStyle(.checkbox).font(.system(size: 12))
            TextField("Ask a question", text: $question).textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 10).frame(height: 34).background(Look.card, in: Capsule())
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
                Text("Adds a local MCP server. It reads your meetings and, when you ask, renames, files, imports and writes notes. What it reads goes to that assistant's company.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Calls") { Toggle("Offer to take notes when a call starts", isOn: $app.watchCalls); Text("Notewake checks whether another app is using the microphone. It hears nothing until you press Record.").font(.callout).foregroundStyle(.secondary) }
            Section("Send notes to Slack, Zapier or your own tools") {
                SecureField("Webhook", text: $app.hook, prompt: Text("https://hooks.slack.com/…")).labelsHidden()
                Text("Paste an incoming webhook address. Nothing is sent until you pick Send from a meeting's share menu.").font(.callout).foregroundStyle(.secondary)
            }
            Section("Your data") { Button("Export everything as a spreadsheet…") { app.exportAll() }; Button("Show my meetings in Finder") { NSWorkspace.shared.open(app.library.folder) }; Text("Audio is never saved. Notes and transcripts stay in this folder.").font(.callout).foregroundStyle(.secondary) }
        }.formStyle(.grouped).frame(width: 540, height: 560)
    }
}
