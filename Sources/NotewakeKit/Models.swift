import Foundation

public enum Speaker: String, Codable, Sendable {
    case you, them
    public var label: String { self == .you ? "You" : "Them" }
}

/// One finished stretch of speech. `start` is seconds from the beginning of the recording.
public struct Line: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var start: Double
    public var speaker: Speaker
    public var text: String
    public init(id: UUID = UUID(), start: Double, speaker: Speaker, text: String) {
        self.id = id; self.start = start; self.speaker = speaker; self.text = text
    }
}

extension Line {
    /// "Them: hello", or "Ana: hello" when a pasted transcript said who it was.
    public var spoken: String { speaker == .them && text.range(of: #"^\p{L}[\p{L}\p{M}'’. \-]{0,39}: "#, options: .regularExpression) != nil ? text : "\(speaker.label): \(text)" }
    /// The same words picked up by the other lane a moment apart. Short replies ("I will.") are never judged: too little to go on.
    public func echoes(_ o: Line) -> Bool {
        func bag(_ s: String) -> Set<String> { Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }) }
        let a = bag(text), b = bag(o.text)
        guard speaker != o.speaker, abs(start - o.start) < 8, min(a.count, b.count) >= 4 else { return false }
        return Double(a.intersection(b).count) / Double(max(a.count, b.count)) > 0.65
    }
}

/// One row of finished notes. `mine` rows are the person's own words, never rewritten.
public struct Block: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case heading, point, task }
    public var id: UUID
    public var kind: Kind
    public var text: String
    public var mine: Bool
    public var at: Double?
    public var done: Bool
    public init(id: UUID = UUID(), kind: Kind, text: String, mine: Bool = false, at: Double? = nil, done: Bool = false) {
        self.id = id; self.kind = kind; self.text = text; self.mine = mine; self.at = at; self.done = done
    }
}

public struct Meeting: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var created: Date
    public var duration: Double
    public var folder: String?
    public var notes: String
    /// When each typed line was started, keyed by the line's text.
    public var stamps: [String: Double]
    public var lines: [Line]
    public var blocks: [Block]
    /// Loudness, one value a second, 0...1. Drawn as the ribbon above the page.
    public var levels: [Float]
    public var writtenBy: String?
    /// Who was there: "Name <email>", an email or a name.
    public var people: [String]?
    /// What to know before walking in.
    public var brief: String?

    public init(id: UUID = UUID(), title: String = "", created: Date = Date(), duration: Double = 0, folder: String? = nil,
                notes: String = "", stamps: [String: Double] = [:], lines: [Line] = [], blocks: [Block] = [],
                levels: [Float] = [], writtenBy: String? = nil, people: [String]? = nil) {
        self.id = id; self.title = title; self.created = created; self.duration = duration; self.folder = folder
        self.notes = notes; self.stamps = stamps; self.lines = lines; self.blocks = blocks; self.levels = levels; self.writtenBy = writtenBy; self.people = people
    }

    public var displayTitle: String { title.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled meeting" : title }

    public var transcript: String {
        lines.sorted { $0.start < $1.start }.map { "[\(clock($0.start))] \($0.spoken)" }.joined(separator: "\n")
    }

    public var markdown: String {
        var out = ["# \(displayTitle)", "", created.formatted(date: .long, time: .shortened), ""]
        if blocks.isEmpty { if !notes.isEmpty { out.append(notes) } } else {
            for b in blocks {
                switch b.kind {
                case .heading: out += ["", "## \(b.text)"]
                case .point: out.append("- \(b.text)")
                case .task: out.append("- [\(b.done ? "x" : " ")] \(b.text)")
                }
            }
        }
        return out.joined(separator: "\n")
    }

    /// Keeps the time a line was started while its text is being edited.
    public mutating func editNotes(_ new: String, now: Double?) {
        let old = Meeting.split(notes), fresh = Meeting.split(new)
        var kept: [String: Double] = [:]
        for (i, line) in fresh.enumerated() {
            let key = Meeting.key(line)
            guard !key.isEmpty else { continue }
            if let s = stamps[key] { kept[key] = s }
            else if old.count == fresh.count, let s = stamps[Meeting.key(old[i])] { kept[key] = s }
            else if let now { kept[key] = now }
        }
        notes = new; stamps = kept
    }
    static func split(_ s: String) -> [String] { s.components(separatedBy: "\n") }
    public static func key(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: " \t-*•#>"))
    }
    /// The person's own non-empty lines, bullets stripped, in order.
    public var typedLines: [String] { Meeting.split(notes).map(Meeting.key).filter { !$0.isEmpty } }
}

public func clock(_ s: Double) -> String {
    let t = max(0, Int(s)), h = t / 3600
    return h > 0 ? String(format: "%d:%02d:%02d", h, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}
public func seconds(_ s: String) -> Double? {
    let p = s.split(separator: ":").map { Double($0) }
    guard (2...3).contains(p.count), !p.contains(where: { $0 == nil }) else { return nil }
    return p.reduce(0) { $0 * 60 + $1! }
}
