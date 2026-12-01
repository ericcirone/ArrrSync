import XCTest

/// In loopback mode the production ssh and rsync binaries use only the fixture's
/// config and keys. The offline variant replaces the transport with a local pipe.
private struct FixtureRunner: Running {
    let config: String?, transport: String, engine: String
    func run(_ command: Command, record: @escaping RecordSink) async throws {
        var call = command
        if call.path == "/usr/bin/ssh" {
            if let config { call.args = ["-F", config] + call.args }
            else if call.args.contains("-G") {
                for line in ["hostname fixture","port 22","user fixture"] { try record(Data(line.utf8)) }
                return
            } else {
                call.path = "/bin/sh"; call.args = call.input == nil ? ["-c", call.args.last!] : ["-s"]
                call.environment["PATH"] = (engine as NSString).deletingLastPathComponent + ":/usr/bin:/bin"
            }
        } else if let i = call.args.firstIndex(of: "-e") {
            if let config {
                call.args[i+1] = call.args[i+1].replacingOccurrences(of: "'/usr/bin/ssh'", with: Connection.transport(["/usr/bin/ssh","-F",config]))
            } else { call.args[i+1] = Connection.transport([transport]) }
        }
        try await ProcessRunner().run(call, record: record)
    }
}

final class EngineIntegrationTests: XCTestCase {
    func testRsyncCopyAndSafety() async throws { try await exercise(config: nil) }
    func testDisposableOpenSSH() async throws {
        guard let config = ProcessInfo.processInfo.environment["ARRRSYNC_FIXTURE_CONFIG"] else { throw XCTSkip("Run script/test_loopback.py for the disposable SSH server.") }
        try await exercise(config: config)
    }
    private func exercise(config: String?) async throws {
        let engine = try await Connection().locate("")
        let fm = FileManager.default
        let root = URL(fileURLWithPath: try FolderID.physicalPath(fm.temporaryDirectory.path)).appending(path: UUID().uuidString)
        let source = root.appending(path: "source"), dest = root.appending(path: "server 'ü' $collection")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let pipe = root.appending(path: "test 'transport").path
        try ("#!/bin/sh\nshift 2\nexec " + Connection.shellQuote(engine.path) + " \"$@\"\n").write(toFile: pipe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pipe)
        let connection = Connection(runner: FixtureRunner(config: config, transport: pipe, engine: engine.path))
        let transfer = Transfer(connection: connection)
        var job = Job(name: "Fixture", source: source.path, folder: try FolderID.read(source.path), host: "arrrsync-fixture", destination: dest.path, excludes: "*.skip")
        if config != nil, let socket = ProcessInfo.processInfo.environment["ARRRSYNC_FIXTURE_SOCKET"] {
            job.agent = .custom; job.socket = socket
        }
        if config != nil {
            // The fixture's known_hosts already trusts the server; scanning must capture that same key.
            let key = try await connection.scanHostKey(job)
            XCTAssertFalse(key.entries.isEmpty)
            XCTAssertTrue(key.fingerprints.allSatisfy { $0.contains("SHA256:") })
            // Without the agent the server is still reached and refuses authentication, which marks a stalled agent.
            let stalled = await connection.agentStalled(job)
            XCTAssertTrue(stalled)
        }
        job.validation = try await connection.identity(job, engine: engine)
        let filename = "-sail '雪'\n\t|.txt"
        try Data("one".utf8).write(to: source.appending(path: filename))
        try Data("ignored".utf8).write(to: source.appending(path: "local.skip"))
        try Data("retain".utf8).write(to: dest.appending(path: "remote-only"))
        try fm.createDirectory(at: source.appending(path: "nested/empty"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: source.appending(path: "link"), withDestinationURL: dest)
        let first = try await transfer.preview(job, path: engine.path) { _ in }
        XCTAssertGreaterThanOrEqual(first.count,3)
        XCTAssertGreaterThan(first.skipped,0)
        XCTAssertFalse(fm.fileExists(atPath: dest.appending(path: filename).path))
        try Data("longer version".utf8).write(to: source.appending(path: filename))
        let log = LogBuffer(progressInterval: 0)
        let newer = try await transfer.preview(job, path: engine.path, log: log) { _ in }
        XCTAssertNotEqual(first.fingerprint, newer.fingerprint)
        _ = try await transfer.upload(newer, path: engine.path, log: log) { _ in }
        let lines = log.drain()
        XCTAssertTrue(lines.contains { $0.kind == .command && $0.text.hasPrefix("$ " + engine.path) && $0.text.contains("--dry-run") })
        XCTAssertTrue(lines.contains { $0.kind == .output && $0.text.hasPrefix("<f") && $0.text.contains("sail") }, lines.map(\.text).joined(separator: "\n"))
        XCTAssertTrue(lines.contains { $0.kind == .output && $0.text.hasPrefix("sent ") })
        XCTAssertTrue(lines.contains { $0.kind == .output && $0.text.contains("speedup is") && !$0.text.contains("DRY RUN") })
        XCTAssertTrue(lines.contains { $0.kind == .status && $0.text.hasPrefix("Preview: ") })
        XCTAssertEqual(try Data(contentsOf: dest.appending(path: filename)), Data("longer version".utf8))
        XCTAssertTrue(fm.fileExists(atPath: dest.appending(path: "nested/empty").path))
        XCTAssertFalse(fm.fileExists(atPath: dest.appending(path: "local.skip").path))
        XCTAssertFalse(fm.fileExists(atPath: dest.appending(path: "link").path))
        XCTAssertEqual(try Data(contentsOf: dest.appending(path: "remote-only")), Data("retain".utf8))
        let unchanged = try await transfer.preview(job, path: engine.path) { _ in }
        XCTAssertEqual(unchanged.count,0)
        try fm.createSymbolicLink(at: dest.appending(path: "conflict"), withDestinationURL: dest.appending(path: "remote-only"))
        try Data("do not overwrite".utf8).write(to: source.appending(path: "conflict"))
        do { _ = try await transfer.preview(job, path: engine.path) { _ in }; XCTFail("Accepted a symlink conflict") }
        catch let error as Problem { XCTAssertTrue(error.message.contains("conflict"), error.message) }
        try fm.moveItem(at: dest, to: root.appending(path: "old"))
        try fm.createDirectory(at: dest, withIntermediateDirectories: false)
        do { _ = try await transfer.preview(job, path: engine.path) { _ in }; XCTFail("Accepted a replaced destination") }
        catch let error as Problem { XCTAssertTrue(error.message.contains("identity"), error.message) }
    }
    func testLargePreview() async throws {
        guard ProcessInfo.processInfo.environment["ARRRSYNC_LARGE_FIXTURE"] == "1" else { throw XCTSkip("Set ARRRSYNC_LARGE_FIXTURE=1 for the 100k-file benchmark.") }
        let fm = FileManager.default
        let root = URL(fileURLWithPath: try FolderID.physicalPath(fm.temporaryDirectory.path)).appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appending(path: "source"), dest = root.appending(path: "destination")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        for i in 0..<100 {
            let dir = source.appending(path: String(i))
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            for j in 0..<1000 {
                let fd = Darwin.open(dir.appending(path: String(j)).path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
                guard fd >= 0 else { throw POSIXError(.EIO) }
                close(fd)
            }
        }
        let engine = try await Connection().locate("")
        let pipe = root.appending(path: "transport")
        try ("#!/bin/sh\nshift 2\nexec " + Connection.shellQuote(engine.path) + " \"$@\"\n").write(to: pipe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pipe.path)
        let connection = Connection(runner: FixtureRunner(config: nil, transport: pipe.path, engine: engine.path))
        var job = Job(name: "Scale", source: source.path, folder: try FolderID.read(source.path), host: "fixture", destination: dest.path)
        job.validation = try await connection.identity(job, engine: engine)
        let start = ContinuousClock.now
        let preview = try await Transfer(connection: connection).preview(job, path: engine.path) { _ in }
        XCTAssertGreaterThanOrEqual(preview.count,100_100)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dest.path),[])
        print("100k-file preview: \(start.duration(to: .now)), \(preview.count) rows")
    }
    func testCancelLargeFileDuringTransfer() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: try FolderID.physicalPath(fm.temporaryDirectory.path)).appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appending(path: "source"), dest = root.appending(path: "server")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let file = source.appending(path: "large")
        try Data().write(to: file)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 10 * 1024 * 1024 * 1024); try handle.close()
        let engine = try await Connection().locate("")
        let pipe = root.appending(path: "transport")
        try ("#!/bin/sh\nshift 2\nexec " + Connection.shellQuote(engine.path) + " \"$@\"\n").write(to: pipe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pipe.path)
        let connection = Connection(runner: FixtureRunner(config: nil, transport: pipe.path, engine: engine.path))
        let transfer = Transfer(connection: connection)
        var job = Job(name: "Large", source: source.path, folder: try FolderID.read(source.path), host: "fixture", destination: dest.path)
        job.validation = try await connection.identity(job, engine: engine)
        let plan = try await transfer.preview(job, path: engine.path) { _ in }
        XCTAssertEqual(plan.bytes, 10 * 1024 * 1024 * 1024)
        let (updates, continuation) = AsyncStream<String>.makeStream()
        let task = Task {
            defer { continuation.finish() }
            return try await transfer.upload(plan, path: engine.path) { continuation.yield($0) }
        }
        let watchdog = Task { try await Task.sleep(for: .seconds(8)); task.cancel() }
        defer { watchdog.cancel() }
        var progressed = false
        for await update in updates where update.contains("processed") { progressed = true; task.cancel(); break }
        do { _ = try await task.value; XCTFail("Large transfer completed before cancellation") } catch is CancellationError {}
        XCTAssertTrue(progressed)
        XCTAssertFalse(fm.fileExists(atPath: dest.appending(path: "large").path))
    }
    func testSymlinkModes() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: try FolderID.physicalPath(fm.temporaryDirectory.path)).appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appending(path: "source")
        try fm.createDirectory(at: source.appending(path: "sub"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: source.appending(path: "a.txt"))
        try Data("b".utf8).write(to: source.appending(path: "sub/b.txt"))
        try fm.createSymbolicLink(atPath: source.appending(path: "link-file").path, withDestinationPath: "a.txt")
        try fm.createSymbolicLink(atPath: source.appending(path: "link-dir").path, withDestinationPath: "sub")
        let engine = try await Connection().locate("")
        let pipe = root.appending(path: "transport")
        try ("#!/bin/sh\nshift 2\nexec " + Connection.shellQuote(engine.path) + " \"$@\"\n").write(to: pipe, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pipe.path)
        let connection = Connection(runner: FixtureRunner(config: nil, transport: pipe.path, engine: engine.path))
        let transfer = Transfer(connection: connection)
        func run(_ mode: Symlinks, into name: String) async throws -> (Preview, URL) {
            let dest = root.appending(path: name)
            if !fm.fileExists(atPath: dest.path) { try fm.createDirectory(at: dest, withIntermediateDirectories: false) }
            var job = Job(name: name, source: source.path, folder: try FolderID.read(source.path), host: "fixture", destination: dest.path)
            job.symlinks = mode
            job.validation = try await connection.identity(job, engine: engine)
            let plan = try await transfer.preview(job, path: engine.path) { _ in }
            if plan.count > 0 { _ = try await transfer.upload(plan, path: engine.path) { _ in } }
            return (plan, dest)
        }
        // Skip: links are listed as Skipped and never reach the server.
        let (skipped, plain) = try await run(.skip, into: "skip")
        XCTAssertEqual(skipped.skipped, 2)
        XCTAssertFalse(fm.fileExists(atPath: plain.appending(path: "link-file").path))
        // Upload as links: the server gets symlinks with the same targets, and a second preview is clean.
        let (linked, links) = try await run(.links, into: "links")
        XCTAssertEqual(linked.skipped, 0)
        XCTAssertTrue(linked.rows.contains { $0.path == "link-file" && $0.action == .new })
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: links.appending(path: "link-file").path), "a.txt")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: links.appending(path: "link-dir").path), "sub")
        let again = try await run(.links, into: "links").0
        XCTAssertEqual(again.count, 0)
        // Follow links: the targets' contents are uploaded as a regular file and folder.
        let (_, followed) = try await run(.follow, into: "follow")
        XCTAssertEqual(try fm.attributesOfItem(atPath: followed.appending(path: "link-file").path)[.type] as? FileAttributeType, .typeRegular)
        XCTAssertEqual(try Data(contentsOf: followed.appending(path: "link-dir/b.txt")), Data("b".utf8))
        // A regular server file where a link would go is a type conflict, not an overwrite.
        let blocked = root.appending(path: "blocked")
        try fm.createDirectory(at: blocked, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: blocked.appending(path: "link-file"))
        do { _ = try await run(.links, into: "blocked"); XCTFail("Replaced a server file with a symlink") }
        catch let error as Problem { XCTAssertTrue(error.message.contains("conflict"), error.message) }
        XCTAssertEqual(try Data(contentsOf: blocked.appending(path: "link-file")), Data("keep".utf8))
    }
    func testCancelDrainsOwnedChild() async throws {
        let task = Task { try await ProcessRunner().run(Command(path: "/bin/sh", args: ["-c","sleep 30 & wait"])) { _ in } }
        try await Task.sleep(for: .milliseconds(200))
        let start = Date.now
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancellation was lost") } catch is CancellationError { }
        XCTAssertLessThan(Date.now.timeIntervalSince(start),4)
    }
}
