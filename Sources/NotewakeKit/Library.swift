import Foundation

/// Every meeting is one JSON file in ~/Library/Application Support/Notewake/meetings. The app and the MCP server share it.
public struct Library: Sendable {
    public let root: URL
    public init(root: URL? = nil) {
        if let root { self.root = root }
        else if let p = ProcessInfo.processInfo.environment["NOTEWAKE_HOME"], !p.isEmpty { self.root = URL(fileURLWithPath: p) }
        else { self.root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Notewake") }
    }
    public var folder: URL { root.appendingPathComponent("meetings") }
    func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    public func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    public func save(_ m: Meeting) throws {
        try prepare()
        try Library.encoder.encode(m).write(to: file(m.id), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(m.id).path)
    }
    public func load(_ id: UUID) -> Meeting? {
        (try? Data(contentsOf: file(id))).flatMap { try? Library.decoder.decode(Meeting.self, from: $0) }
    }
    public func all() -> [Meeting] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? Library.decoder.decode(Meeting.self, from: $0) } }
            .sorted { $0.created > $1.created }
    }
    /// Moves the file to the Trash, so a wrong click can be undone in Finder.
    public func trash(_ id: UUID) throws { try FileManager.default.trashItem(at: file(id), resultingItemURL: nil) }

    public struct Hit: Sendable { public let meeting: Meeting; public let score: Double; public let excerpts: [Line] }

    public static func words(_ s: String) -> [String] {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { ($0.count > 1 || $0.first?.isNumber == true) && !stop.contains($0) }
    }
    static let stop: Set<String> = ["the", "and", "for", "that", "this", "with", "was", "were", "are", "did", "does", "what", "when", "who", "how",
                                    "we", "you", "it", "is", "to", "of", "in", "on", "at", "an", "about", "say", "said", "my", "our", "me", "do", "be"]

    public func search(_ query: String, limit: Int = 8) -> [Hit] { Library.rank(query, in: all(), limit: limit) }

    public static func rank(_ query: String, in meetings: [Meeting], limit: Int = 8) -> [Hit] {
        let q = Set(words(query)); guard !q.isEmpty else { return [] }
        func hits(_ s: String) -> Double {
            let w = Set(words(s)); return Double(q.filter { t in w.contains(t) || w.contains { $0.count > 3 && t.count > 3 && ($0.hasPrefix(t) || t.hasPrefix($0)) } }.count)
        }
        return meetings.compactMap { m in
            let scored = m.lines.map { ($0, hits($0.text)) }.filter { $0.1 > 0 }.sorted { ($0.1, $1.0.start) > ($1.1, $0.0.start) }
            let score = hits(m.title) * 4 + hits(m.notes) * 3 + hits((m.people ?? []).joined(separator: " ")) * 3 + m.blocks.map { hits($0.text) }.reduce(0, +) * 1.5 + scored.prefix(8).map(\.1).reduce(0, +)
            return score > 0 ? Hit(meeting: m, score: score, excerpts: scored.prefix(5).map(\.0)) : nil
        }.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }
}
