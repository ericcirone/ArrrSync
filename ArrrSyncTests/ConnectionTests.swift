import XCTest

final class ConnectionTests: XCTestCase {
    func testDestinationAndSSHPolicy() throws {
        for path in ["/","/etc","/var/..","/home/user/../user","/srv/a\nb","//srv/test"] { XCTAssertThrowsError(try Job.checkDestination(path)) }
        try Job.checkDestination("/srv/an 'odd' üpload")
        XCTAssertEqual(Connection.shellQuote("it's"), "'it'\\''s'")
        XCTAssertEqual(Connection.transport(["x y", "a'b"]), "'x y' 'a''b'")
        let options = Connection.options(Job(agent: .onePassword))
        for option in ["-oIdentityAgent=SSH_AUTH_SOCK","-oLogLevel=ERROR","-oBatchMode=yes","-oStrictHostKeyChecking=yes","-oUpdateHostKeys=no"] { XCTAssertTrue(options.contains(option)) }
    }
    func testHostKeyAndAuthFailuresRequireAttention() {
        for text in ["Host key verification failed","Permission denied (publickey)"] { XCTAssertEqual(ProcessRunner.classify(255,text).kind,.safety) }
        XCTAssertEqual(ProcessRunner.classify(24,"").kind,.partial)
        XCTAssertTrue(ProcessRunner.classify(255,"Received disconnect from 10.0.0.2 port 22:2: Too many authentication failures").message.contains("IdentitiesOnly"))
        XCTAssertEqual(ProcessRunner.classify(255,"ssh: Could not resolve hostname nope: nodename nor servname provided").kind,.network)
    }
    func testTrustedHostsOptionParsesInSSH() async throws {
        // Application Support contains a space, so this also covers ssh's quoting.
        let job = Job(name: "x", source: "/", folder: nil, host: "h", destination: "/d")
        let config = try await Connection().output(Command(path: "/usr/bin/ssh", args: ["-F", "/dev/null"] + Connection.options(job) + ["-G", "h"], timeout: 15))
        XCTAssertEqual(config.first { $0.hasPrefix("globalknownhostsfile ") }, "globalknownhostsfile /etc/ssh/ssh_known_hosts /etc/ssh/ssh_known_hosts2 " + Connection.trustedHostsFile)
    }
    func testHostKeyRecovery() throws {
        let unknown = ProcessRunner.classify(255, "No ED25519 host key is known for example.com and you have requested strict checking.\nHost key verification failed.")
        XCTAssertEqual(unknown.recovery, .trustHost)
        let changed = ProcessRunner.classify(255, "@@@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @@@\nHost key for example.com has changed and you have requested strict checking.\nHost key verification failed.")
        XCTAssertNil(changed.recovery)
        XCTAssertEqual(changed.kind, .safety)
        XCTAssertTrue(Connection.options(Job(name: "x", source: "/", folder: nil, host: "h", destination: "/d")).contains(Connection.trustedHostsOption!))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "ssh/known_hosts").path
        let key = HostKey(entries: ["[h]:2222 ssh-ed25519 AAAA"], fingerprints: ["ED25519 SHA256:x"], file: file)
        try Connection.trust(key)
        try "a ssh-ed25519 B".write(toFile: file, atomically: true, encoding: .utf8)
        try Connection.trust(key)
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "a ssh-ed25519 B\n[h]:2222 ssh-ed25519 AAAA\n")
        XCTAssertEqual(ProcessRunner.classify(1, "").recovery, nil)
    }
    func testScriptInputAndLenientDiagnostics() async throws {
        let lines = Lines()
        let script = "set -e\np='a b'\nprintf '%s\\n' \"$p\"\necho noise >&2\n"
        try await ProcessRunner().run(Command(path: "/bin/sh", args: ["-s"], input: Data(script.utf8), strictDiagnostics: false), record: lines.append)
        XCTAssertEqual(lines.values, ["a b"])
        do {
            try await ProcessRunner().run(Command(path: "/bin/sh", args: ["-s"], input: Data(script.utf8)), record: { _ in })
            XCTFail("stderr should fail strict commands")
        } catch let error as Problem { XCTAssertEqual(error.kind, .partial) }
    }
}
