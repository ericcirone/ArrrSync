import Foundation
import Observation

/// Lines produced while a job runs. rsync's reader threads write here; the UI drains it on the main actor.
final class LogBuffer: @unchecked Sendable {
    enum Kind: Sendable { case status, command, output, progress, warning }
    struct Line: Sendable, Identifiable {
        let id: Int, time: Date, kind: Kind, text: String
    }
    static let limit = 20_000
    private let lock = NSLock()
    private var pending: [Line] = []
    private var next = 0
    private var lastProgress = Date.distantPast
    /// Progress records arrive many times a second; the log keeps one every `progressInterval`.
    let progressInterval: TimeInterval
    init(progressInterval: TimeInterval = 2) { self.progressInterval = progressInterval }
    func add(_ kind: Kind, _ text: String) {
        let now = Date.now, text = Self.printable(text)
        guard !text.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        if kind == .progress {
            guard now.timeIntervalSince(lastProgress) >= progressInterval else { return }
            lastProgress = now
        }
        pending.append(Line(id: next, time: now, kind: kind, text: text))
        next += 1
        if pending.count > Self.limit { pending.removeFirst(pending.count - Self.limit) }
    }
    func drain() -> [Line] {
        lock.lock(); defer { lock.unlock() }
        defer { pending = [] }
        return pending
    }
    /// Show control characters as escapes so a file name or server message can't garble the view.
    static func printable(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = trimmed.count > 2000 ? String(trimmed.prefix(2000)) + "…" : trimmed
        return clipped.unicodeScalars.map { $0 != "\t" && CharacterSet.controlCharacters.contains($0) ? String(format: "\\u{%X}", $0.value) : String($0) }.joined()
    }
}

/// The live log of the current (or most recent) operation. Kept in memory only.
@MainActor @Observable final class JobLog {
    let job: UUID, name: String, started: Date
    var operation: String
    var lines: [LogBuffer.Line] = []
    var trimmed = 0
    var finished: Date?
    var result = ""
    init(job: UUID, name: String, operation: String, started: Date = .now) {
        self.job = job; self.name = name; self.operation = operation; self.started = started
    }
    func append(_ new: [LogBuffer.Line]) {
        guard !new.isEmpty else { return }
        lines += new
        if lines.count > LogBuffer.limit { trimmed += lines.count - LogBuffer.limit; lines.removeFirst(lines.count - LogBuffer.limit) }
    }
    var text: String {
        let time = Date.FormatStyle(date: .omitted, time: .standard)
        return lines.map { $0.time.formatted(time) + "  " + $0.text }.joined(separator: "\n") + "\n"
    }
}
