import XCTest

private actor RecordedRunner: Running {
    var version = 1, uploads = 0, refusing = false, offline = false
    /// Time limits of the server checks, in order.
    var waits: [TimeInterval] = []
    func change() { version += 1 }
    func refuse(_ value: Bool) { refusing = value }
    func disconnect(_ value: Bool) { offline = value }
    func run(_ cmd: Command, record: @escaping RecordSink) async throws {
        try await Task.sleep(for: .milliseconds(8))
        if cmd.path == "/usr/bin/ssh" && cmd.separator == 10 && !cmd.args.contains("-G") { waits.append(cmd.timeout) }
        if offline && cmd.path == "/usr/bin/ssh" && !cmd.args.contains("-G") {
            throw ProcessRunner.classify(255, "ssh: connect to host test.invalid port 22: Operation timed out")
        }
        if refusing && cmd.path == "/usr/bin/ssh" && !cmd.args.contains("-G") {
            throw ProcessRunner.classify(255, "sign_and_send_pubkey: signing failed for ED25519 \"Deploy\" from agent: agent refused operation")
        }
        let lines: [String]
        if cmd.args.contains("--version") { lines = ["rsync  version 3.4.1  protocol version 32"] }
        else if cmd.args.contains("-G") { lines = ["user tester", "hostname test.invalid", "port 22"] }
        else if cmd.path == "/usr/bin/ssh" {
            lines = cmd.separator == 0 ? [] : ["/srv/fixture","1:2","rsync  version 3.4.1  protocol version 32"]
        } else {
            if !cmd.args.contains("--dry-run") { uploads += 1 }
            lines = ["ARR|<f+++++++++|\(version)|2026/11/01-00:00:00||index.html"]
        }
        for line in lines { try record(Data(line.utf8)) }
    }
}
@MainActor final class CoordinatorTests: XCTestCase {
    func waitUntil(_ predicate: @escaping () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !predicate() {
            if ContinuousClock.now > deadline { throw Problem("Timed out waiting for coordinator.") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
    func testApprovalRefreshAndQueue() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let runner = RecordedRunner()
        let store = Store(directory: root.appending(path: "store"))
        var library = Library(); library.engine = "/usr/bin/true"
        try store.save(library)
        let model = Coordinator(disk: store, transfer: Transfer(connection: Connection(runner: runner)))
        try await waitUntil { model.ready }
        let path = try FolderID.physicalPath(root.path)
        var job = Job(name: "Fixture", source: path, folder: try FolderID.read(path), host: "fixture", destination: "/srv/fixture")
        job.validation = try await model.test(job)
        try model.save(job)
        model.enqueue(job)
        try await waitUntil { model.active == nil }
        let original = try XCTUnwrap(model.previews.popLast())
        await runner.change()
        model.enqueue(job, .approved(original))
        try await waitUntil { model.active == nil }
        let revised = try XCTUnwrap(model.previews.popLast())
        XCTAssertNotEqual(original.fingerprint, revised.fingerprint)
        let before = await runner.uploads; XCTAssertEqual(before,0)
        model.enqueue(job, .approved(revised))
        try await waitUntil { model.active == nil }
        let after = await runner.uploads; XCTAssertEqual(after,1)
        XCTAssertEqual(model.data.history.first?.result,"Success")
        job.schedule = .interval; job.enabled = true; job.minutes = 1
        try model.save(job)
        model.enqueue(job, .automatic)
        for _ in 0..<20 { model.enqueue(job,.automatic) }
        XCTAssertEqual(model.queue.count,1)
        model.pause()
        XCTAssertTrue(model.queue.isEmpty)
        XCTAssertNotNil(model.active)
        try await waitUntil { model.active == nil }
        model.enqueue(job, .automatic); XCTAssertNil(model.active)
        model.enqueue(job); XCTAssertNotNil(model.active)
        model.cancel(job.id)
        try await waitUntil { model.active == nil }
        XCTAssertEqual(model.data.history.first?.result,"Canceled")
        try await model.flush()
        XCTAssertEqual(try store.load().jobs.first,job)
    }
    func testFileEventsDebounceAndReconcile() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let source = base.appending(path: "source")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let store = Store(directory: base.appending(path: "config"))
        var library = Library(); library.engine = "/usr/bin/true"; try store.save(library)
        let runner = RecordedRunner()
        let model = Coordinator(disk: store, transfer: Transfer(connection: Connection(runner: runner)))
        try await waitUntil { model.ready }
        let path = try FolderID.physicalPath(source.path)
        var job = Job(name: "Watch", source: path, folder: try FolderID.read(path), host: "fixture", destination: "/srv/fixture", schedule: .changes, enabled: true)
        job.validation = try await model.test(job); try model.save(job)
        try await waitUntil { model.active == nil && model.data.history.count == 1 }
        for i in 0..<25 { try Data().write(to: source.appending(path: String(i))) }
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(model.data.history.count,1)
        try await waitUntil { model.active == nil && model.data.history.count == 2 }
        model.pause(); try await model.flush()
    }
    func testLockedAgentHoldsAutomationUntilApproved() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let runner = RecordedRunner(), notices = Notices()
        let store = Store(directory: root.appending(path: "store"))
        var library = Library(); library.engine = "/usr/bin/true"; library.automaticWait = 15; try store.save(library)
        let model = Coordinator(disk: store, transfer: Transfer(connection: Connection(runner: runner)), notify: { await notices.add($0) })
        try await waitUntil { model.ready }
        let path = try FolderID.physicalPath(root.path)
        var job = Job(name: "Held", source: path, folder: try FolderID.read(path), host: "fixture", destination: "/srv/fixture", schedule: .interval, enabled: true)
        job.validation = try await model.test(job)
        await runner.refuse(true)
        try model.save(job)
        try await waitUntil { model.active == nil && model.data.history.first?.result == "Attention" }
        XCTAssertTrue(model.held.contains(job.id))
        XCTAssertEqual(model.data.jobs.first?.enabled, true)
        XCTAssertNotNil(model.data.jobs.first?.validation)
        let sent = await notices.values
        XCTAssertEqual(sent.map(\.approval), [true])
        model.enqueue(job, .automatic)
        XCTAssertNil(model.active); XCTAssertTrue(model.queue.isEmpty)
        await runner.refuse(false)
        model.resume(job.id)
        XCTAssertFalse(model.held.contains(job.id))
        try await waitUntil { model.active == nil && model.data.history.first?.result == "Success" }
        // Connection test, then automatic runs: held, resumed preview and its pre-upload recheck use the setting.
        let waits = await runner.waits
        XCTAssertEqual(waits, [45, 15, 15, 15])
        model.enqueue(job)
        try await waitUntil { model.active == nil && model.data.history.first?.operation == "Preview" }
        let manual = await runner.waits.last
        XCTAssertEqual(manual, 45)
        model.pause(); try await model.flush()
    }
    func testNetworkChangeRetriesJobStuckOnNetworkError() async throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let source = base.appending(path: "source")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let store = Store(directory: base.appending(path: "config"))
        var library = Library(); library.engine = "/usr/bin/true"; try store.save(library)
        let runner = RecordedRunner()
        let model = Coordinator(disk: store, transfer: Transfer(connection: Connection(runner: runner)))
        try await waitUntil { model.ready }
        let scheduler = try XCTUnwrap(model.scheduler)
        scheduler.settle = 0.05; scheduler.spacing = 0
        let path = try FolderID.physicalPath(source.path)
        var job = Job(name: "Roaming", source: path, folder: try FolderID.read(path), host: "fixture", destination: "/srv/fixture", schedule: .changes, enabled: true)
        job.validation = try await model.test(job)
        // With no failed job, a network change does nothing.
        scheduler.networkChanged()
        await runner.disconnect(true)
        try model.save(job)
        try await waitUntil { model.active == nil && model.data.history.first?.result == "Failed" }
        XCTAssertEqual(model.data.jobs.first?.enabled, true)
        XCTAssertEqual(model.data.history.count, 1)
        // Back on the VPN: the change retries the job before its 30-second backoff would.
        await runner.disconnect(false)
        scheduler.networkChanged()
        try await waitUntil { model.active == nil && model.data.history.first?.result == "Success" }
        XCTAssertEqual(model.data.history.count, 2)
        let uploads = await runner.uploads; XCTAssertEqual(uploads, 1)
        // Once it succeeds, later network changes leave it alone.
        scheduler.networkChanged()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.data.history.count, 2)
        model.pause(); try await model.flush()
    }
    func testRecoveryDisablesInterruptedJob() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(directory: root)
        let job = Job(name: "Fixture", enabled: true)
        var library = Library()
        library.jobs = [job]; library.history = [Run(job: job.id, name: job.name, operation: "Automatic upload")]
        try store.save(library)
        let model = Coordinator(disk: store)
        try await waitUntil { model.ready }
        XCTAssertEqual(model.data.history.first?.result,"Interrupted")
        XCTAssertEqual(model.data.jobs.first?.enabled,false)
        try await model.flush()
    }
}

private actor Notices {
    var values: [Notice] = []
    func add(_ notice: Notice) { values.append(notice) }
}
