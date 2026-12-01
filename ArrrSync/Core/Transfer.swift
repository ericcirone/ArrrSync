import Foundation
import CryptoKit

enum Action: String, CaseIterable, Sendable { case new = "New", updated = "Updated", metadata = "Metadata", skipped = "Skipped" }
struct Change: Sendable, Identifiable {
    let action: Action, path: String, bytes: Int64, raw: Data
    var id: Data { raw }
}
struct Preview: Identifiable, Sendable {
    let id = UUID()
    let job: Job, rows: [Change], fingerprint: Data
    var count: Int { rows.count { $0.action != .skipped } }
    var bytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    var skipped: Int { rows.count - count }
}
private final class Scan: @unchecked Sendable {
    // Each scan is owned by one operation. stdout records arrive serially.
    var types: [String: UInt8] = [:], rows: [Change] = []
    /// Whether rsync itemizes symlinks (type L) because the job uploads them as links.
    let links: Bool
    init(links: Bool = false) { self.links = links }
    func lookupKey(_ path: Data) throws -> String {
        guard let string = String(data: path, encoding: .utf8) else { throw Problem("This directory contains a non-UTF-8 path. Upload blocked.") }
        return string.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    var liveCount = 0, currentFile = ""
    var lastUpdate = ContinuousClock.now
    func inventory(_ record: Data) throws {
        guard record.count >= 4, record[1] == 46, record[2] == 47 else { throw Problem("Unrecognized server directory listing.") }
        let key = try lookupKey(Data(record.dropFirst(3)))
        guard types.updateValue(record[0], forKey: key) == nil else { throw Problem("Server paths differ only in case or normalization. Resolve the ambiguity before uploading.") }
    }
    static func filename(_ encoded: ArraySlice<UInt8>) throws -> Data {
        var data = Data(), i = encoded.startIndex
        while i < encoded.endIndex {
            if encoded[i] == 92, i + 4 < encoded.endIndex, encoded[i+1] == 35,
               let number = UInt8(String(decoding: encoded[i+2...i+4], as: UTF8.self), radix: 8) {
                data.append(number); i += 5
            } else { data.append(encoded[i]); i += 1 }
        }
        while data.last == 47 { data.removeLast() }
        guard !data.isEmpty, data.first != 47, !data.contains(0), !data.split(separator: 47).contains(Data("..".utf8)) else {
            throw Problem("Unexpected path in transfer output.")
        }
        return data
    }
    func parse(_ data: Data) throws -> Change? {
        let line = String(decoding: data, as: UTF8.self)
        guard line.hasPrefix("ARR|") else {
            if line.hasPrefix("skipping non-regular file ") || line.hasPrefix("skipping non-regular ") {
                return Change(action: .skipped, path: String(line.dropFirst("skipping non-regular ".count)), bytes: 0, raw: data)
            }
            if data.isEmpty { return nil }
            throw Problem("Unexpected rsync output. Review folder types, permissions and shell startup messages.")
        }
        let fields = [UInt8](data).split(separator: 124, maxSplits: 5, omittingEmptySubsequences: false)
        guard fields.count == 6, (11...12).contains(fields[1].count),
              let size = Int64(String(decoding: fields[2], as: UTF8.self)), size >= 0,
              let type = fields[1].dropFirst().first, [100,102].contains(type) || (links && type == 76) else { throw Problem("Unsupported itemized change. Upload blocked.") }
        // The server listing marks symlinks "l"; rsync itemizes them as "L".
        let serverType: UInt8 = type == 76 ? 108 : type
        let name = try Self.filename(fields[5])
        if name != Data(".".utf8) {
            if let other = types[try lookupKey(name)], other != serverType { throw Problem("File type conflict at \(String(decoding: fields[5], as: UTF8.self)). Resolve it on the server first.") }
            var ancestor = name
            while let slash = ancestor.lastIndex(of: 47) {
                ancestor.removeSubrange(slash...)
                if let other = types[try lookupKey(ancestor)], other != 100 { throw Problem("A server path component is not a directory. Upload blocked.") }
            }
        }
        let flags = String(decoding: fields[1], as: UTF8.self)
        // A symlink whose target changed is recreated, which rsync reports as "cL".
        let action: Action = flags.hasSuffix("+++++++++") ? .new : (flags.hasPrefix("<") || flags.hasPrefix(">") || (type == 76 && flags.hasPrefix("c")) ? .updated : .metadata)
        let display = String(decoding: name, as: UTF8.self).unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? String(format: "\\u{%X}", $0.value) : String($0) }.joined()
        return Change(action: action, path: display, bytes: type == 102 && action != .metadata ? size : 0, raw: data)
    }
}

struct Transfer: Sendable {
    var connection = Connection()
    func verified(_ job: Job, path: String, wait: TimeInterval) async throws -> EngineInfo {
        guard let saved = job.validation else { throw Problem("Test and save the connection first.") }
        let engine = try await connection.locate(path)
        guard try await connection.identity(job, engine: engine, wait: wait) == saved else { throw Problem("The endpoint, directory identity or rsync version changed. Review and retest this job.") }
        return engine
    }
    func command(_ job: Job, engine: EngineInfo, dry: Bool) throws -> Command {
        var args = ["-rt", "--protect-args", "--itemize-changes", "--timeout=90", "--outbuf=L", "--info=stats1",
                    "--out-format=ARR|%i|%l|%M|" + (job.checksum ? "%C" : "") + "|%n"]
        if job.permissions { args.append("--perms") }
        if job.compression { args.append("--compress") }
        if job.checksum { args.append("--checksum") }
        switch job.symlinks {
        case .skip: break
        case .links: args.append("--links")
        case .follow: args.append("--copy-links")
        }
        if dry { args.append("--dry-run") } else { args.append("--info=progress2") }
        args += job.patterns.map { "--exclude=" + $0 }
        args += ["-e", Connection.transport(["/usr/bin/ssh"] + Connection.options(job)), "--", job.source + "/", job.host + ":" + job.destination + "/"]
        let socket = try Connection.socket(job)
        return Command(path: engine.path, args: args, environment: socket.map { ["SSH_AUTH_SOCK": $0] } ?? [:], timeout: 0, progressRecords: !dry)
    }
    /// Report a time-out caused by a stalled SSH agent as an approval problem rather than a network one.
    private func diagnosed<T>(_ job: Job, log: LogBuffer?, _ body: () async throws -> T) async throws -> T {
        do { return try await body() }
        catch let error as Problem where error.timedOut {
            log?.add(.status, "Timed out. Checking whether the server is reachable without the SSH agent")
            if await connection.agentStalled(job) { throw Problem.agentApproval }
            throw error
        }
    }
    /// `wait` limits the server check, the step where a locked SSH agent holds the connection.
    func preview(_ job: Job, path: String, log: LogBuffer? = nil, wait: TimeInterval = TimeInterval(Library.defaultWait),
                 progress: @escaping @Sendable (String) -> Void) async throws -> Preview {
        try await diagnosed(job, log: log) { try await dryRun(job, path: path, log: log, wait: wait, progress: progress) }
    }
    private func dryRun(_ job: Job, path: String, log: LogBuffer?, wait: TimeInterval, progress: @escaping @Sendable (String) -> Void) async throws -> Preview {
        log?.add(.status, "Checking the server folder and rsync on " + job.address)
        let engine = try await verified(job, path: path, wait: wait)
        progress("Scanning folders")
        log?.add(.status, "Scanning folders (dry run, nothing is uploaded)")
        let scan = Scan(links: job.symlinks == .links)
        // rsync itemization alone does not distinguish a new file from a replaced symlink.
        let listing = "cd -P " + Connection.shellQuote(job.destination) +
            #" && find . ! -path . \( -type d -exec printf 'd%s\0' {} + -o -type f -exec printf 'f%s\0' {} + -o -type l -exec printf 'l%s\0' {} + -o -exec printf 's%s\0' {} + \)"#
        try await connection.runner.run(connection.script(job, listing, separator: 0, timeout: 600), record: scan.inventory)
        log?.add(.status, "Server folder has \(scan.types.count) entries")
        try await connection.runner.run(logged(command(job, engine: engine, dry: true), log)) { data in
            if Self.isSummary(data) { log?.add(.output, String(decoding: data, as: UTF8.self)); return }
            if let change = try scan.parse(data) { scan.rows.append(change); log?.add(.output, Self.describe(change)) }
        }
        var hash = SHA256()
        for row in scan.rows.map(\.raw).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            hash.update(data: row); hash.update(data: Data([0]))
        }
        let plan = Preview(job: job, rows: scan.rows, fingerprint: Data(hash.finalize()))
        log?.add(.status, "Preview: \(plan.count) changes, \(ByteCountFormatter.string(fromByteCount: plan.bytes, countStyle: .file)), \(plan.skipped) skipped")
        return plan
    }
    /// Echo the command into the log and stream its stderr there too.
    private func logged(_ command: Command, _ log: LogBuffer?) -> Command {
        guard let log else { return command }
        var command = command
        log.add(.command, "$ " + ([command.path] + command.args).map(Self.displayQuote).joined(separator: " "))
        command.diagnostics = { log.add(.warning, $0) }
        return command
    }
    private static func displayQuote(_ word: String) -> String {
        word.allSatisfy({ $0.isLetter || $0.isNumber || "-_=./:,+@%".contains($0) }) && !word.isEmpty ? word : Connection.shellQuote(word)
    }
    /// rsync's --info=stats1 summary: "sent … bytes  received … bytes …" and "total size is … speedup is …".
    static func isSummary(_ data: Data) -> Bool {
        let line = String(decoding: data, as: UTF8.self)
        return (line.hasPrefix("sent ") && line.contains(" bytes  received ")) || line.hasPrefix("total size is ")
    }
    /// One itemized change the way rsync -i shows it: flags, path and size for file transfers.
    static func describe(_ change: Change) -> String {
        if change.action == .skipped { return String(decoding: change.raw, as: UTF8.self) }
        let fields = change.raw.split(separator: 124, maxSplits: 5, omittingEmptySubsequences: false)
        let flags = fields.count > 1 ? String(decoding: fields[1], as: UTF8.self) : change.action.rawValue
        let size = change.bytes > 0 ? "  (" + ByteCountFormatter.string(fromByteCount: change.bytes, countStyle: .file) + ")" : ""
        return flags + " " + change.path + size
    }
    /// Bytes processed from an rsync --info=progress2 record such as "  1,234,567  45%  1.2MB/s  0:00:01".
    /// rsync groups digits with "," or "." depending on locale, so any of the usual separators is accepted.
    static func progressBytes(_ data: Data) -> Int64? {
        let line = String(decoding: data, as: UTF8.self)
        guard let percent = line.firstIndex(of: "%") else { return nil }
        let head = line[..<percent].trimmingCharacters(in: .whitespaces)
        guard let gap = head.lastIndex(of: " ") else { return nil }
        let number = head[..<gap].trimmingCharacters(in: .whitespaces), ratio = head[head.index(after: gap)...]
        let digit: (Character) -> Bool = { $0.isASCII && $0.isNumber }
        guard !ratio.isEmpty, ratio.allSatisfy(digit), let first = number.first, digit(first),
              number.allSatisfy({ digit($0) || ",.' \u{A0}\u{202F}".contains($0) }) else { return nil }
        return Int64(number.filter(digit))
    }
    /// Call only with the fresh dry run produced by the serial coordinator.
    func upload(_ plan: Preview, path: String, log: LogBuffer? = nil, wait: TimeInterval = TimeInterval(Library.defaultWait),
                progress: @escaping @Sendable (String) -> Void) async throws -> Int {
        log?.add(.status, "Checking the server folder again before uploading")
        let engine = try await diagnosed(plan.job, log: log) { try await verified(plan.job, path: path, wait: wait) }
        let scan = Scan(links: plan.job.symlinks == .links)
        progress("Uploading")
        log?.add(.status, "Uploading \(plan.count) changes")
        try await connection.runner.run(logged(command(plan.job, engine: engine, dry: false), log)) { data in
            if Self.isSummary(data) { log?.add(.output, String(decoding: data, as: UTF8.self)); return }
            if data.first == 32 || data.first.map({ (48...57).contains($0) }) == true {
                log?.add(.progress, String(decoding: data, as: UTF8.self))
                // Progress only feeds the status text. An unreadable record must not stop a transfer;
                // rsync's exit status and itemized lines decide the outcome.
                guard let bytes = Self.progressBytes(data) else { return }
                if scan.lastUpdate.duration(to: .now) >= .milliseconds(180) {
                    let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    progress("Uploading · " + scan.currentFile + " · " + size + " processed")
                    scan.lastUpdate = .now
                }
            } else if let change = try scan.parse(data) {
                log?.add(.output, Self.describe(change))
                guard change.action != .skipped else { return }
                scan.liveCount += 1; scan.currentFile = change.path
                if scan.liveCount == 1 { progress("Uploading · " + change.path) }
            }
        }
        return scan.liveCount
    }
}
