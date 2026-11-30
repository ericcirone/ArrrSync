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
