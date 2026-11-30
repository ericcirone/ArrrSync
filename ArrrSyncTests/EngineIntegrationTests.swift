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
        let newer = try await transfer.preview(job, path: engine.path) { _ in }
        XCTAssertNotEqual(first.fingerprint, newer.fingerprint)
        _ = try await transfer.upload(newer, path: engine.path) { _ in }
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
    func testCancelDrainsOwnedChild() async throws {
        let task = Task { try await ProcessRunner().run(Command(path: "/bin/sh", args: ["-c","sleep 30 & wait"])) { _ in } }
        try await Task.sleep(for: .milliseconds(200))
        let start = Date.now
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancellation was lost") } catch is CancellationError { }
        XCTAssertLessThan(Date.now.timeIntervalSince(start),4)
    }
}
