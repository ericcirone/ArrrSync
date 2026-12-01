import XCTest

final class TransferTests: XCTestCase {
    func testCopyArguments() throws {
        let job = Job(source: "/tmp/a b", host: "example", destination: "/srv/a 'b", excludes: ".git/\nwith space")
        let engine = EngineInfo(path: "/tmp/rsync", version: "3")
        let live = try Transfer().command(job, engine: engine, dry: false).args
        let dry = try Transfer().command(job, engine: engine, dry: true).args
        XCTAssertEqual(dry.filter { $0 != "--dry-run" },live.filter { $0 != "--info=progress2" })
        XCTAssertEqual(Array(live.suffix(3)), ["--","/tmp/a b/","example:/srv/a 'b/"])
        XCTAssertTrue(live.contains("--exclude=with space"))
        XCTAssertFalse(live.contains { $0.contains("delete") || $0 == "-a" || $0 == "--copy-links" })
    }
    func testRecommendedExcludes() throws {
        let fresh = Job.addingRecommended(to: "")
        XCTAssertEqual(Job.addingRecommended(to: fresh), fresh)
        var job = Job(source: "/a", host: "h", destination: "/d", excludes: fresh)
        XCTAssertEqual(job.patterns.count, Job.recommendedExcludes.reduce(0) { $0 + $1.patterns.count })
        XCTAssertFalse(job.patterns.contains { $0.hasPrefix("#") })
        XCTAssertFalse(job.patterns.contains { $0.hasControls }) // Job.check rejects control characters
        // Keeps the user's lines and adds only what's missing.
        let mine = Job.addingRecommended(to: "node_modules/\n.DS_Store")
        XCTAssertTrue(mine.hasPrefix("node_modules/\n.DS_Store\n# macOS metadata\n._*\n"))
        XCTAssertEqual(mine.components(separatedBy: "\n").filter { $0 == ".DS_Store" }.count, 1)
        // A group whose patterns are all present adds no heading either.
        XCTAssertEqual(mine.components(separatedBy: "\n").filter { $0 == "node_modules/" }.count, 1)
        XCTAssertFalse(mine.contains("# Installed dependencies"))
        XCTAssertTrue(fresh.contains("# Installed dependencies\nnode_modules/\n"))
        job.excludes = "# only a comment\n.git/"
        XCTAssertEqual(job.patterns, [".git/"])
        let args = try Transfer().command(Job(source: "/a", host: "h", destination: "/d", excludes: fresh), engine: EngineInfo(path: "/tmp/rsync", version: "3"), dry: true).args
        XCTAssertTrue(args.contains("--exclude=._*") && args.contains("--exclude=~$*") && args.contains("--exclude=node_modules/"))
        XCTAssertFalse(args.contains { $0.hasPrefix("--exclude=#") })
    }
    func testProgressRecords() {
        func bytes(_ line: String) -> Int64? { Transfer.progressBytes(Data(line.utf8)) }
        XCTAssertEqual(bytes("        524,289,092 100%  651.85MB/s    0:00:00 (xfr#302, to-chk=0/305)"), 524_289_092)
        XCTAssertEqual(bytes("     524.289.092  59%  783,65MB/s    0:00:01"), 524_289_092) // de_DE grouping
        XCTAssertEqual(bytes("     524\u{202F}289\u{202F}092  59%  783,65MB/s  0:00:01"), 524_289_092)
        XCTAssertEqual(bytes("             32,768   0%    0.00kB/s    0:00:00  "), 32_768)
        XCTAssertEqual(bytes("              0   0%    0.00kB/s    0:00:00 (xfr#0, ir-chk=1000/1000)"), 0)
        XCTAssertNil(bytes("   unexpected text"))
        XCTAssertNil(bytes(" 12 abc%"))
        XCTAssertNil(bytes("      "))
    }
    func testLogBuffer() async throws {
        let log = LogBuffer(progressInterval: 60)
        log.add(.progress, "  1,000  10%  1.00MB/s  0:00:01")
        log.add(.progress, "  2,000  20%  1.00MB/s  0:00:01") // throttled
        log.add(.output, "   ")                               // blank lines are dropped
        log.add(.warning, "bad\u{1B}[31mname\r")
        let lines = log.drain()
        XCTAssertEqual(lines.map(\.text), ["1,000  10%  1.00MB/s  0:00:01", "bad\\u{1B}[31mname"])
        XCTAssertTrue(log.drain().isEmpty)
        XCTAssertTrue(Transfer.isSummary(Data("sent 69 bytes  received 22 bytes  182.00 bytes/sec".utf8)))
        XCTAssertTrue(Transfer.isSummary(Data("total size is 209,715,200  speedup is 2,304,562.64 (DRY RUN)".utf8)))
        XCTAssertFalse(Transfer.isSummary(Data("sent.txt".utf8)))
        // stderr reaches the log line by line while the command runs.
        let errors = Lines()
        let command = Command(path: "/bin/sh", args: ["-c", "printf 'one\\ntwo\\rthree' >&2"], strictDiagnostics: false, diagnostics: { try? errors.append(Data($0.utf8)) })
        try await ProcessRunner().run(command) { _ in }
        XCTAssertEqual(errors.values, ["one", "two", "three"])
    }
    func testSymlinkModeArguments() throws {
        var job = Job(source: "/a", host: "h", destination: "/d")
        let engine = EngineInfo(path: "/tmp/rsync", version: "3")
        XCTAssertEqual(job.symlinks, .skip)
        XCTAssertFalse(try Transfer().command(job, engine: engine, dry: true).args.contains { $0 == "--links" || $0 == "--copy-links" || $0 == "-l" || $0 == "-L" })
        job.symlinks = .links
        XCTAssertTrue(try Transfer().command(job, engine: engine, dry: true).args.contains("--links"))
        job.symlinks = .follow
        XCTAssertTrue(try Transfer().command(job, engine: engine, dry: false).args.contains("--copy-links"))
        // Jobs saved before the setting existed have no key and load as Skip.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as! [String: Any]
        old.removeValue(forKey: "symlinkMode")
        XCTAssertEqual(try JSONDecoder().decode(Job.self, from: JSONSerialization.data(withJSONObject: old)).symlinks, .skip)
        job.symlinks = .skip
        XCTAssertNil(job.symlinkMode)
    }
}
