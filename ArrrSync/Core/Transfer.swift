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
              let type = fields[1].dropFirst().first, [100,102].contains(type) else { throw Problem("Unsupported itemized change. Upload blocked.") }
        let name = try Self.filename(fields[5])
        if name != Data(".".utf8) {
            if let other = types[try lookupKey(name)], other != type { throw Problem("File type conflict at \(String(decoding: fields[5], as: UTF8.self)). Resolve it on the server first.") }
            var ancestor = name
            while let slash = ancestor.lastIndex(of: 47) {
                ancestor.removeSubrange(slash...)
                if let other = types[try lookupKey(ancestor)], other != 100 { throw Problem("A server path component is not a directory. Upload blocked.") }
            }
        }
        let flags = String(decoding: fields[1], as: UTF8.self)
        let action: Action = flags.hasSuffix("+++++++++") ? .new : (flags.hasPrefix("<") || flags.hasPrefix(">") ? .updated : .metadata)
        let display = String(decoding: name, as: UTF8.self).unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? String(format: "\\u{%X}", $0.value) : String($0) }.joined()
        return Change(action: action, path: display, bytes: type == 102 && action != .metadata ? size : 0, raw: data)
    }
}

struct Transfer: Sendable {
    var connection = Connection()
    func verified(_ job: Job, path: String) async throws -> EngineInfo {
        guard let saved = job.validation else { throw Problem("Test and save the connection first.") }
        let engine = try await connection.locate(path)
        guard try await connection.identity(job, engine: engine) == saved else { throw Problem("The endpoint, directory identity or rsync version changed. Review and retest this job.") }
        return engine
    }
    func command(_ job: Job, engine: EngineInfo, dry: Bool) throws -> Command {
        var args = ["-rt", "--protect-args", "--itemize-changes", "--timeout=90", "--outbuf=L",
                    "--out-format=ARR|%i|%l|%M|" + (job.checksum ? "%C" : "") + "|%n"]
        if job.permissions { args.append("--perms") }
        if job.compression { args.append("--compress") }
        if job.checksum { args.append("--checksum") }
        if dry { args.append("--dry-run") } else { args.append("--info=progress2") }
        args += job.patterns.map { "--exclude=" + $0 }
        args += ["-e", Connection.transport(["/usr/bin/ssh"] + Connection.options(job)), "--", job.source + "/", job.host + ":" + job.destination + "/"]
        let socket = try Connection.socket(job)
        return Command(path: engine.path, args: args, environment: socket.map { ["SSH_AUTH_SOCK": $0] } ?? [:], timeout: 0, progressRecords: !dry)
    }
    func preview(_ job: Job, path: String, progress: @escaping @Sendable (String) -> Void) async throws -> Preview {
        let engine = try await verified(job, path: path)
        progress("Scanning folders")
        let scan = Scan()
        // rsync itemization alone does not distinguish a new file from a replaced symlink.
        let listing = "cd -P " + Connection.shellQuote(job.destination) +
            #" && find . ! -path . \( -type d -exec printf 'd%s\0' {} + -o -type f -exec printf 'f%s\0' {} + -o -exec printf 's%s\0' {} + \)"#
        try await connection.runner.run(connection.script(job, listing, separator: 0, timeout: 600), record: scan.inventory)
        try await connection.runner.run(command(job, engine: engine, dry: true)) { data in
            if let change = try scan.parse(data) { scan.rows.append(change) }
        }
        var hash = SHA256()
        for row in scan.rows.map(\.raw).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            hash.update(data: row); hash.update(data: Data([0]))
        }
        return Preview(job: job, rows: scan.rows, fingerprint: Data(hash.finalize()))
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
    func upload(_ plan: Preview, path: String, progress: @escaping @Sendable (String) -> Void) async throws -> Int {
        let engine = try await verified(plan.job, path: path)
        let scan = Scan()
        progress("Uploading")
        try await connection.runner.run(command(plan.job, engine: engine, dry: false)) { data in
            if data.first == 32 || data.first.map({ (48...57).contains($0) }) == true {
                // Progress only feeds the status text. An unreadable record must not stop a transfer;
                // rsync's exit status and itemized lines decide the outcome.
                guard let bytes = Self.progressBytes(data) else { return }
                if scan.lastUpdate.duration(to: .now) >= .milliseconds(180) {
                    let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    progress("Uploading · " + scan.currentFile + " · " + size + " processed")
                    scan.lastUpdate = .now
                }
            } else if let change = try scan.parse(data), change.action != .skipped {
                scan.liveCount += 1; scan.currentFile = change.path
                if scan.liveCount == 1 { progress("Uploading · " + change.path) }
            }
        }
        return scan.liveCount
    }
}
