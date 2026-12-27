import AppKit
import NotewakeKit
import SwiftUI

/// The list that opens when you type "/" in a question box.
struct RecipeList: View {
    @Environment(AppModel.self) var app
    let typed: String, many: Bool, pick: (Recipe) -> Void
    static func match(_ typed: String, _ all: [Recipe], many: Bool) -> [Recipe] {
        let q = typed.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
        return all.filter { $0.many == many && (q.isEmpty || $0.name.lowercased().contains(q)) }
    }
    var body: some View {
        let list = RecipeList.match(typed, app.recipes, many: many)
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(list) { r in HoverRow { pick(r) } content: { Text(r.name).fontWeight(.medium).layoutPriority(1); Text(r.prompt).foregroundStyle(Look.soft).lineLimit(1); Spacer(minLength: 0) } }
                if list.isEmpty { Text("No recipe with that name.").foregroundStyle(Look.soft).padding(10) }
            }.font(.system(size: 13)).padding(6)
        }.frame(height: min(250, CGFloat(max(1, list.count)) * 34 + 14)).background(Look.card, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.hair)).shadow(color: .black.opacity(0.09), radius: 14, y: 5)
    }
}
struct HoverRow<C: View>: View {
    let go: () -> Void; @ViewBuilder let content: () -> C
    @State private var over = false
    var body: some View { Button(action: go) { HStack(spacing: 10) { content() }.padding(.horizontal, 10).frame(minHeight: 33).background(over ? Look.wash : .clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { over = $0 } }
}

/// The question bar at the bottom of every page that is not a meeting.
struct AskDock: View {
    @Environment(AppModel.self) var app
    let hint: String; var asked: () -> Void = {}
    @State private var question = ""
    var body: some View {
        VStack(spacing: 10) {
            if question.hasPrefix("/") { RecipeList(typed: question, many: true, pick: run) }
            HStack(spacing: 8) {
                TextField(hint + ", or / for recipes", text: $question).textFieldStyle(.plain).font(.system(size: 13.5)).onSubmit(send)
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(Look.page).frame(width: 28, height: 28).background(question.isEmpty ? Look.soft.opacity(0.45) : Look.ink, in: Circle()) }.buttonStyle(.plain).disabled(question.isEmpty || app.busy != nil).accessibilityLabel("Ask")
            }.padding(.leading, 18).padding(.trailing, 9).modifier(Floating())
        }.frame(maxWidth: 600).padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 20).frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Look.page.opacity(0), Look.page], startPoint: .top, endPoint: .center).allowsHitTesting(false))
    }
    func run(_ r: Recipe) { guard app.busy == nil else { return }; question = ""; asked(); app.ask(r.name, recipe: r) }
    func send() {
        let q = question.trimmingCharacters(in: .whitespaces); guard !q.isEmpty, app.busy == nil else { return }
        if q.hasPrefix("/") { if let r = RecipeList.match(q, app.recipes, many: true).first { run(r) }; return }
        question = ""; asked(); app.ask(q)
    }
}

/// Questions and answers so far, with a way to take each one somewhere.
struct Answers: View {
    @Environment(AppModel.self) var app
    var size: CGFloat = 13, people: [Person] = []
    var body: some View {
        ForEach(Array(app.answers.enumerated()), id: \.offset) { _, x in
            VStack(alignment: .leading, spacing: 6) {
                Text(x.q).font(.system(size: size, weight: .semibold))
                Text((try? AttributedString(markdown: x.a, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(x.a)).font(.system(size: size)).lineSpacing(3).textSelection(.enabled)
                HStack(spacing: 14) {
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(x.a, forType: .string) }
                    if let u = mailLink(x.a, to: people) { Button("Open in Mail") { NSWorkspace.shared.open(u) } }
                }.buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Look.soft)
            }
        }
    }
}

struct Sheet<C: View>: View {
    var bottom: CGFloat = 40; @ViewBuilder let content: () -> C
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 0) { content() }.frame(maxWidth: 680, alignment: .leading).padding(.horizontal, 40).padding(.top, 60).padding(.bottom, bottom).frame(maxWidth: .infinity) } }
}
struct Working: View {
    @Environment(AppModel.self) var app
    var body: some View { if let b = app.busy { HStack(spacing: 9) { ProgressView().controlSize(.small); Text(b); Button("Cancel") { app.cancelWork() }.buttonStyle(.plain).foregroundStyle(Look.soft) }.font(.system(size: 13)) } }
}

/// Ask across every meeting, a folder, or one person.
struct Chat: View {
    @Environment(AppModel.self) var app
    var about: String { app.folder ?? app.person.map { id in contacts(in: app.meetings).first { $0.id == id }?.person.name ?? id } ?? "your meetings" }
    var body: some View {
        ScrollViewReader { p in
            Sheet(bottom: 130) {
                HStack(alignment: .firstTextBaseline) { Text("Chat").font(Look.title(30)); Spacer(); if !app.answers.isEmpty { Button("Clear") { app.answers = [] }.buttonStyle(Pill()) } }.padding(.bottom, 18)
                VStack(alignment: .leading, spacing: 24) {
                    if app.answers.isEmpty, app.busy == nil {
                        Text("Ask about \(about), or start with one of these.").font(.system(size: 14)).foregroundStyle(Look.soft)
                        VStack(alignment: .leading, spacing: 8) { ForEach(app.recipes.filter(\.many).prefix(7)) { r in Button(r.name) { app.ask(r.name, recipe: r) }.buttonStyle(Pill()) } }
                    }
                    Answers(size: 14.5); Working(); Color.clear.frame(height: 1).id("end")
                }
            }.onChange(of: app.answers.count) { withAnimation { p.scrollTo("end", anchor: .bottom) } }
        }.overlay(alignment: .bottom) { AskDock(hint: "Ask about \(about)") }
    }
}

/// Everyone from your meetings, or one person's history.
struct People: View {
    @Environment(AppModel.self) var app
    @State private var companies = false
    var body: some View {
        let all = contacts(in: app.meetings)
        if let id = app.person {
            let c = all.first { $0.id == id }
            Sheet(bottom: 130) {
                Button { app.person = nil; app.answers = [] } label: { Label("People", systemImage: "chevron.left") }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Look.soft).padding(.bottom, 16)
                Text(c?.person.name ?? id).font(Look.title(30))
                if let p = c?.person { Text([p.email, p.company].compactMap { $0 }.joined(separator: "  ·  ")).font(.system(size: 13)).foregroundStyle(Look.soft).padding(.top, 5).textSelection(.enabled) }
                let tasks = app.scope.flatMap { m in m.blocks.filter { $0.kind == .task && !$0.done }.map { (m, $0) } }
                if !tasks.isEmpty { head("Still open"); ForEach(tasks, id: \.1.id) { m, b in BlockRow(meeting: m, block: b) { t in app.open(m); app.panelOpen = true; app.panel = .transcript; app.focusTime = t }.padding(.horizontal, 10) } }
                head("Meetings"); ForEach(app.scope) { Row(meeting: $0) }
            }.overlay(alignment: .bottom) { AskDock(hint: "Ask about \(c?.person.name ?? id)") { app.place = .chat } }
        } else {
            Sheet {
                HStack { Text("People").font(Look.title(30)); Spacer(); Picker("", selection: $companies) { Text("People").tag(false); Text("Companies").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize() }.padding(.bottom, 18)
                if all.isEmpty { Text("People appear here from your calendar, or when you add them to a meeting.").font(.system(size: 13.5)).foregroundStyle(Look.soft) }
                if companies {
                    let by = Dictionary(grouping: all.filter { $0.person.company != nil }) { $0.person.company! }
                    ForEach(by.keys.sorted(), id: \.self) { k in row(k, by[k]!.map(\.person.name).joined(separator: ", "), Set(by[k]!.flatMap { $0.meetings.map(\.id) }).count, k) }
                } else { ForEach(all) { c in row(c.person.name, c.person.company ?? c.person.email ?? "", c.meetings.count, c.id) } }
            }
        }
    }
    func head(_ t: String) -> some View { Text(t).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Look.soft).padding(.top, 26).padding(.bottom, 6).padding(.leading, 10) }
    func row(_ name: String, _ sub: String, _ n: Int, _ id: String) -> some View {
        HoverRow { app.answers = []; app.person = id } content: {
            Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()).font(.system(size: 12, weight: .medium)).foregroundStyle(Look.soft).frame(width: 34, height: 34).background(Look.wash, in: Circle())
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 14, weight: .medium)); if !sub.isEmpty { Text(sub).font(.system(size: 12)).foregroundStyle(Look.soft).lineLimit(1) } }.padding(.vertical, 8)
            Spacer(); Text("\(n) meeting\(n == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Look.soft).monospacedDigit()
        }
    }
}

/// Saved questions and note templates, yours first.
struct Recipes: View {
    @Environment(AppModel.self) var app
    struct Draft: Identifiable { var id = UUID(); var recipe: Bool; var was: String?; var name = "", text = "", many = false }
    @State private var draft: Draft?
    var body: some View {
        Sheet {
            Text("Recipes").font(Look.title(30))
            Text("Questions you ask often. Type / in any question box to use one.").font(.system(size: 13.5)).foregroundStyle(Look.soft).padding(.top, 6)
            head("For one meeting") { draft = Draft(recipe: true) }
            ForEach(app.recipes.filter { !$0.many }) { r in item(r.name, r.prompt) { draft = Draft(recipe: true, was: r.name, name: r.name, text: r.prompt) } }
            head("Across meetings") { draft = Draft(recipe: true, many: true) }
            ForEach(app.recipes.filter(\.many)) { r in item(r.name, r.prompt) { draft = Draft(recipe: true, was: r.name, name: r.name, text: r.prompt, many: true) } }
            head("Note templates") { draft = Draft(recipe: false) }
            ForEach(app.shapes) { r in item(r.name, r.guide) { draft = Draft(recipe: false, was: r.name, name: r.name, text: r.guide) } }
        }.sheet(item: $draft) { Editor(draft: $0) }
    }
    func head(_ t: String, add: @escaping () -> Void) -> some View { HStack { Text(t).font(.system(size: 15, weight: .semibold)); Spacer(); Button("New", action: add).buttonStyle(Pill()) }.padding(.top, 30).padding(.bottom, 8).padding(.leading, 10) }
    func item(_ n: String, _ t: String, go: @escaping () -> Void) -> some View {
        HoverRow(go: go) { VStack(alignment: .leading, spacing: 3) { Text(n).font(.system(size: 14, weight: .medium)); Text(t).font(.system(size: 12.5)).foregroundStyle(Look.soft).lineLimit(1) }.padding(.vertical, 8); Spacer(minLength: 0) }
    }
    struct Editor: View {
        @Environment(AppModel.self) var app
        @Environment(\.dismiss) var dismiss
        @State var draft: Draft
        var body: some View {
            let own = draft.was.map { app.mine($0, recipe: draft.recipe) } ?? false
            VStack(alignment: .leading, spacing: 14) {
                Text(draft.was == nil ? (draft.recipe ? "New recipe" : "New template") : draft.name).font(Look.title(22))
                TextField("Name", text: $draft.name).textFieldStyle(.roundedBorder)
                Text(draft.recipe ? "What should it do?" : "How should the notes be grouped?").font(.system(size: 12.5)).foregroundStyle(Look.soft)
                TextEditor(text: $draft.text).font(.system(size: 13.5)).frame(height: 150).padding(6).background(Look.card, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Look.hair)).scrollContentBackground(.hidden)
                if draft.recipe { Picker("Reads", selection: $draft.many) { Text("One meeting").tag(false); Text("Many meetings").tag(true) }.pickerStyle(.segmented).fixedSize() }
                HStack {
                    if own { Button("Delete") { app.remove(draft.was!, recipe: draft.recipe); dismiss() }.buttonStyle(Pill(tint: Look.flare)) }
                    Spacer(); Button("Cancel") { dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
                    Button(draft.was == nil || own ? "Save" : "Save my version") {
                        let n = draft.name.trimmingCharacters(in: .whitespacesAndNewlines), t = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if draft.recipe { app.saveRecipe(Recipe(name: n, prompt: t, many: draft.many), was: draft.was) } else { app.saveShape(NoteShape(name: n, guide: t), was: draft.was) }
                        dismiss()
                    }.buttonStyle(Pill(filled: true)).keyboardShortcut(.defaultAction).disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || draft.text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }.padding(24).frame(width: 480).foregroundStyle(Look.ink).background(Look.page)
        }
    }
}

/// What Claude and Codex should know about you. Written from your meetings, corrected by you.
struct About: View {
    @Environment(AppModel.self) var app
    var body: some View {
        @Bindable var app = app
        Sheet {
            HStack(alignment: .firstTextBaseline) { Text("About me").font(Look.title(30)); Spacer(); if app.busy == nil { Button(app.about.isEmpty ? "Write it from my meetings" : "Update from my meetings") { app.writeAbout() }.buttonStyle(Pill(filled: true)).disabled(app.meetings.allSatisfy { $0.lines.isEmpty && $0.notes.isEmpty }) } }
            Text("Your role, projects, people and shorthand. Answers here use it, and so do Claude and Codex when they are connected. Edit anything.").font(.system(size: 13.5)).foregroundStyle(Look.soft).padding(.top, 6).padding(.bottom, 18)
            Working().padding(.bottom, 12)
            TextEditor(text: $app.about).font(.system(size: 14.5)).lineSpacing(5).scrollContentBackground(.hidden).scrollDisabled(true).frame(minHeight: 380).padding(14).background(Look.card, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.hair)).disabled(app.busy != nil)
        }
    }
}

struct PeopleChip: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    @State private var open = false
    @State private var text = ""
    var body: some View {
        let p = meeting.attendees
        Button { text = (meeting.people ?? []).joined(separator: "\n"); open = true } label: { Chip(icon: p.isEmpty ? "person.badge.plus" : "person.2", text: p.isEmpty ? "Add people" : p.count > 2 ? "\(p[0].name) +\(p.count - 1)" : p.map(\.name).joined(separator: ", ")) }.buttonStyle(.plain).help("Who was there")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Who was there").font(.system(size: 13, weight: .semibold)); Text("One per line. Add an email to group people by company.").font(.system(size: 12)).foregroundStyle(Look.soft)
                TextEditor(text: $text).font(.system(size: 13)).frame(width: 290, height: 110).padding(5).background(Look.wash, in: RoundedRectangle(cornerRadius: 8)).scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) { if text.isEmpty { Text("Ana Ruiz <ana@northwind.com>").font(.system(size: 13)).foregroundStyle(Look.soft.opacity(0.7)).padding(.leading, 10).padding(.top, 5).allowsHitTesting(false) } }
                HStack { Spacer(); Button("Done") { open = false }.buttonStyle(Pill(filled: true)) }
            }.padding(16)
        }.onChange(of: open) { _, o in if !o { let l = Person.list(text); app.edit(meeting.id) { $0.people = l.isEmpty ? nil : l } } }
    }
}

/// Shown before a meeting starts, when you have met these people before.
struct Brief: View {
    @Environment(AppModel.self) var app
    let meeting: Meeting
    var body: some View {
        let past = app.earlier(meeting)
        if meeting.brief != nil || !past.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Label("Before you walk in", systemImage: "sparkle").font(.system(size: 13, weight: .semibold)); Spacer(); if !past.isEmpty, app.busy == nil { Button(meeting.brief == nil ? "Prepare me" : "Again") { app.prepare(meeting) }.buttonStyle(Pill()) } }
                if let b = meeting.brief { Text((try? AttributedString(markdown: b, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(b)).font(.system(size: 13.5)).lineSpacing(4).textSelection(.enabled) }
                ForEach(past.prefix(3)) { m in Button { app.open(m) } label: { HStack(spacing: 7) { Image(systemName: "doc.text"); Text(m.displayTitle).lineLimit(1); Text(m.created.formatted(.dateTime.month(.abbreviated).day())) }.font(.system(size: 12)).foregroundStyle(Look.soft).contentShape(Rectangle()) }.buttonStyle(.plain) }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Look.card, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.hair)).padding(.bottom, 18)
        }
    }
}

struct CallSeen: View {
    @Environment(AppModel.self) var app
    var body: some View {
        HStack(spacing: 14) {
            Bars(levels: [], live: false).foregroundStyle(Look.flare)
            VStack(alignment: .leading, spacing: 2) { Text("In a call?").fontWeight(.semibold); Text("Another app is using the microphone.").foregroundStyle(Look.soft) }.font(.system(size: 13))
            Button("Take notes") { app.home(); app.new(); app.record() }.buttonStyle(Pill(filled: true)).disabled(app.starting)
            Button { app.callSeen = false } label: { Image(systemName: "xmark").foregroundStyle(Look.soft) }.buttonStyle(.plain).accessibilityLabel("Not now")
        }.padding(14).background(Look.card, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.hair)).shadow(color: .black.opacity(0.12), radius: 18, y: 6)
    }
}

struct PasteSheet: View {
    @Environment(AppModel.self) var app
    @Environment(\.dismiss) var dismiss
    @State private var text = ""
    @State private var title = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Paste a transcript").font(Look.title(22)); Text("From Zoom, Meet, Teams or a subtitle file. Times and names are kept when they are there.").font(.system(size: 13)).foregroundStyle(Look.soft)
            TextField("Meeting name (optional)", text: $title).textFieldStyle(.roundedBorder)
            TextEditor(text: $text).font(.system(size: 13)).frame(height: 240).padding(6).background(Look.card, in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Look.hair)).scrollContentBackground(.hidden)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction); Button("Make notes") { dismiss(); app.paste(text, title: title) }.buttonStyle(Pill(filled: true)).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || app.busy != nil) }
        }.padding(24).frame(width: 560).foregroundStyle(Look.ink).background(Look.page)
    }
}
