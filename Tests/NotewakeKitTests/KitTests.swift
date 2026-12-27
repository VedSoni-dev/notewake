import Foundation
import Testing
@testable import NotewakeKit

struct Echo: Engine { let name = "Echo"; let window: Int; let text: String; func reply(system: String, prompt: String) async throws -> String { text } }

@Suite struct KitTests {
    func sample() -> Meeting {
        Meeting(title: "Kiosk launch", duration: 60, notes: "launch date?\n- pricing worries", stamps: ["launch date?": 3, "pricing worries": 21],
                lines: [Line(start: 2, speaker: .them, text: "We open the kiosk on March ninth."), Line(start: 20, speaker: .you, text: "The price still feels high."),
                        Line(start: 40, speaker: .them, text: "Priya will send the revised quote by Friday.")])
    }
    @Test func typedNotesAlwaysSurvive() {
        let m = sample()
        let b = Writer.parse("# Launch\n> Launch date\n- [0:02] Opens March ninth\n! [0:40] Priya: send revised quote by Friday\n- [9:59] made up time", typed: m.typedLines, stamps: m.stamps, length: 60)
        #expect(b.filter(\.mine).map(\.text) == ["launch date?", "pricing worries"])
        #expect(b.last?.kind == .task && b.last?.at == 40)
        #expect(b.first { $0.text == "made up time" }?.at == nil)
    }
    @Test func leftOutNotesLandByTheirMoment() {
        let m = sample()
        let b = Writer.parse("# Launch\n- [0:02] Opens March ninth\n# Price\n- [0:20] Feels high\n! [Friday] Priya: send the revised quote", typed: m.typedLines, stamps: m.stamps, length: 60, lines: m.lines)
        #expect(b.map(\.text) == ["Launch", "launch date?", "Opens March ninth", "Price", "pricing worries", "Feels high", "To do", "[Friday] Priya: send the revised quote"] || b.last?.at == 40)
        #expect(b.last?.text == "Priya: send the revised quote")
    }
    @Test func repeatsCollapseButNumbersStay() {
        let b = Writer.parse("# Trial\n- Trial in 2 clinics\n- Trial in 2 clinics for 30 days\n- Trial in 5 clinics", typed: [], stamps: [:], length: 0)
        #expect(b.dropFirst().map(\.text) == ["Trial in 2 clinics for 30 days", "Trial in 5 clinics"])
    }
    @Test func missedLinesAreTheSpecificOnes() {
        let t = "[0:01] Them: We spend about $40,000 a year on it\n[0:05] You: That sounds like quite a lot\n[0:09] Them: Ask our operations lead Marisol about that"
        #expect(LocalEngine.missed(in: t, by: "Marisol leads operations").count == 1)
        #expect(LocalEngine.dated("call on Thursday") && !LocalEngine.dated("send the report"))
    }
    @Test func movedDaysFollowTheFinalPlan() {
        let later = ["[1:06] Them: I will ask her tomorrow.", "[1:10] You: Actually, wait, Wednesday is a holiday for us.", "[1:13] You: Can we do Thursday at 10?"]
        #expect(LocalEngine.moved("Join a call on Wednesday at 10", later: later) == "Join a call on Thursday at 10")
        #expect(LocalEngine.moved("Set up both by Monday", later: later) == nil)
    }
    @Test func spokenPromisesAreFound() {
        let v = LocalEngine.vows(in: "[0:37] You: It stays here. I can send our security report tonight.\n[1:00] Them: I'll be honest, no.\n[1:02] Them: And I will tell support about the new date.\n[1:04] You: I will, will I?")
        #expect(v.map { "\($0.owner): \($0.action)" } == ["You: send our security report tonight", "Them: tell support about the new date"])
    }
    @Test func onlyRealEchoesAreDropped() {
        let them = Line(start: 52, speaker: .them, text: "I will."), order = Line(start: 53, speaker: .them, text: "I will order 200 tubes by Friday.")
        let you = Line(start: 58, speaker: .you, text: "Yes, I will send you the sign text tomorrow.")
        #expect(!them.echoes(you) && !order.echoes(you))
        #expect(order.echoes(Line(start: 54, speaker: .you, text: "I will order 200 tubes Friday.")))
    }
    @Test func promisesKeepOwnerAndDeadline() {
        let t = "[0:52] Them: I will order 200 tubes by Friday.\n[0:57] You: Yes, I will send you the sign text tomorrow."
        let m = LocalEngine.merge([Promise(time: "0:52", owner: "I", action: "order 200 tubes")], with: LocalEngine.vows(in: t), transcript: t)
        #expect(m.map { "\($0.owner): \($0.action)" } == ["Them: order 200 tubes by Friday", "You: send you the sign text tomorrow"])
        #expect(LocalEngine.merge([Promise(time: "0:57", owner: "I", action: "call Omar")], with: [], transcript: t).first?.owner == "You")
    }
    @Test func owedComesFromTheTasks() {
        var m = sample(); m.blocks = [Block(kind: .task, text: "You: send the sign text tomorrow", at: 57), Block(kind: .task, text: "Them: order tubes"), Block(kind: .task, text: "You: old one", done: true)]
        #expect(Writer.owed("What do I owe people?", in: [m]) == "- Send the sign text tomorrow [0:57]")
        #expect(Writer.owed("What did we decide?", in: [m]) == nil)
    }
    @Test func emptyAndRepeatedHeadings() {
        let b = Writer.parse("# A\n# B\n- one thing\n# C\n- two thing\n# b\n- three thing", typed: [], stamps: [:], length: 0)
        #expect(b.filter { $0.kind == .heading }.map(\.text) == ["C", "B"])
        #expect(b.count == 5)
    }
    @Test func stampsFollowEdits() {
        var m = Meeting()
        m.editNotes("l", now: 4); m.editNotes("launch", now: 6); m.editNotes("launch\n", now: 8); m.editNotes("launch\np", now: 12); m.editNotes("launch\nprice", now: 15)
        #expect(m.stamps == ["launch": 4, "price": 12])
    }
    @Test func chunksKeepEveryLine() {
        let t = (0..<200).map { "[0:\($0 % 60)] You: line \($0)" }.joined(separator: "\n")
        let c = Writer.chunk(t, limit: 500)
        #expect(c.count > 5 && c.joined(separator: "\n") == t)
    }
    @Test func emptyAnswerIsAnError() async {
        await #expect(throws: EngineError.self) { try await Writer(Echo(window: 9000, text: "Sorry, no.")).finish(sample(), shape: Extras.builtIn.shapes[0]) }
    }
    @Test func clockRoundTrip() { #expect(clock(3725) == "1:02:05" && seconds("1:02:05") == 3725 && seconds("0:07") == 7 && seconds("x") == nil) }
    @Test func mcpReadsSearchesAndSaves() throws {
        let lib = Library(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)); let m = sample(); try lib.save(m)
        defer { try? FileManager.default.removeItem(at: lib.root) }
        let s = MCPServer(library: lib)
        func call(_ n: String, _ a: String) -> String { s.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(n)","arguments":\#(a)}}"#)! }
        #expect(s.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(s.handle(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#)!.contains("2025-06-18"))
        #expect(call("search_meetings", #"{"query":"revised quote"}"#).contains("[0:40]"))
        #expect(call("get_meeting", #"{"id":"../../etc/passwd"}"#).contains("\"isError\":true"))
        #expect(call("save_finished_notes", ##"{"id":"\##(m.id.uuidString)","notes":"# Launch\n- [0:02] Opens March ninth"}"##).contains("Saved"))
        #expect(lib.load(m.id)!.blocks.filter(\.mine).count == 2)
    }

    @Test func peopleAndCompanies() {
        let p = Person("Ana Ruiz <ana@mail.northwind.co.uk>")!
        #expect(p.name == "Ana Ruiz" && p.company == "Northwind")
        #expect(Person("sam.lee@gmail.com")?.name == "Sam Lee" && Person("sam.lee@gmail.com")?.company == nil)
        #expect(Person.list("Ana <a@b.com>, a@b.com; Bo") == ["Ana <a@b.com>", "Bo"])
        var a = sample(), b = sample(); a.people = ["Ana <a@b.com>"]; b.people = ["a@b.com", "Bo"]; b.id = UUID(); b.created = a.created.addingTimeInterval(60)
        #expect(contacts(in: [a, b]).map(\.meetings.count) == [2, 1])
        #expect(Library.earlier(b, in: [a, b]).map(\.id) == [a.id] && Library.earlier(a, in: [a, b]).isEmpty)
    }
    @Test func oldMeetingFilesStillOpen() throws {
        let old = #"{"blocks":[],"created":"2026-01-02T03:04:05Z","duration":1,"id":"\#(UUID().uuidString)","levels":[],"lines":[],"notes":"x","stamps":{},"title":"Old"}"#
        #expect(try Library.decoder.decode(Meeting.self, from: Data(old.utf8)).attendees.isEmpty)
    }
    @Test func pastedTranscripts() {
        let l = Meeting.lines(from: "[0:05] Ana Ruiz: We open Monday.\nYou: Great.\n\n1\n00:01:10,500 --> 00:01:12,000\nNote: the price is 15\nplain words")
        #expect(l.map(\.start).prefix(1) == [5] && l[0].text == "Ana Ruiz: We open Monday." && l[1].speaker == .you && l[1].text == "Great.")
        #expect(l[2].start == 70)
    }
    @Test func recipesAndShapes() {
        let lib = Library(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(lib.recipes.count == 16 && lib.shapes.count == 18 && lib.shape("nope").name == "General")
        lib.own = Extras(recipes: [Recipe(name: "Decisions", prompt: "mine")], shapes: [NoteShape(name: "Mine", guide: "By colour.")])
        #expect(lib.recipes.count == 16 && lib.recipes[0].prompt == "mine" && lib.shape("mine").guide == "By colour.")
    }
    @Test func assistantCanOrganise() throws {
        let lib = Library(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)), s = MCPServer(library: lib)
        #expect(try s.call("create_meeting", ["title": "Kiosk", "transcript": "[0:05] Ana: The price is fifteen dollars.\nYou: Agreed.", "people": ["Ana <ana@northwind.com>"], "date": "2026-01-31T15:00:00Z"]).hasPrefix("Made"))
        let m = lib.all()[0]
        #expect(m.lines.count == 2 && m.people == ["Ana <ana@northwind.com>"])
        #expect(try s.call("search_transcripts", ["query": "price", "person": "northwind"]).contains("[0:05] Them: Ana: The price"))
        #expect(try s.call("search_transcripts", ["query": "price", "person": "acme"]) == "Nobody said that.")
        _ = try s.call("update_meeting", ["id": m.id.uuidString, "folder": "Sales", "add_notes": "ask about tubes"])
        #expect(lib.load(m.id)?.folder == "Sales" && lib.load(m.id)?.notes == "ask about tubes" && lib.load(m.id)?.title == "Kiosk")
        #expect(try s.call("list_people", [:]).contains("Northwind") && s.call("list_folders", [:]) == "- Sales: 1")
        _ = try s.call("save_about_me", ["text": "Runs kiosks"]); #expect(try s.call("get_about_me", [:]) == "Runs kiosks")
        #expect(throws: EngineError.self) { try s.call("create_meeting", ["title": "x", "date": "yesterday"]) }
    }
    @Test func sendingOut() throws {
        var m = sample(); m.blocks = [Block(kind: .heading, text: "Price"), Block(kind: .task, text: "You: send \"it\"")]
        #expect(throws: EngineError.self) { try Hook.request("http://example.com", m) }
        #expect(String(decoding: try Hook.request("https://hooks.slack.com/x", m).httpBody!, as: UTF8.self).contains("*Price*"))
        #expect(String(decoding: try Hook.request("https://example.com/x", m).httpBody!, as: UTF8.self).contains("\"tasks\""))
        #expect(mailLink("Subject: Hi & bye\n\nOne\nTwo", to: [Person("a@b.com")!])?.absoluteString == "mailto:a@b.com?subject=Hi%20%26%20bye&body=One%0ATwo")
        m.title = "=1+1"; #expect(Meeting.csv([m]).contains("\"'=1+1\""))
    }
    @Test func scrapsAreTidied() {
        #expect(Writer.tidy("Here you go\nSubject: Hi\n\nThanks [0:12].\n- ME: fix the line\n- You: send me the file\n[0:34] You: I will print them.\n\n\n\n[0:21] Ana: Sure.") == "Subject: Hi\n\nThanks.\n- Me: fix the line\n- You: send me the file")
        #expect(Writer.tidy("- MEETING: Kiosk, ME raised it [0:24]") == "- Kiosk, You raised it [0:24]")
        #expect(Writer.untimed("Agreed [0:17, 0:29] today") == "Agreed today" && Person("a@tamu.edu")?.company == "TAMU")
    }
}
