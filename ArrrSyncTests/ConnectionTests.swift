import XCTest

final class ConnectionTests: XCTestCase {
    func testDestinationAndSSHPolicy() throws {
        for path in ["/","/etc","/var/..","/home/user/../user","/srv/a\nb","//srv/test"] { XCTAssertThrowsError(try Job.checkDestination(path)) }
        try Job.checkDestination("/srv/an 'odd' üpload")
        XCTAssertEqual(Connection.shellQuote("it's"), "'it'\\''s'")
        XCTAssertEqual(Connection.transport(["x y", "a'b"]), "'x y' 'a''b'")
        let options = Connection.options(Job(agent: .onePassword))
        for option in ["-oIdentityAgent=SSH_AUTH_SOCK","-oBatchMode=yes","-oStrictHostKeyChecking=yes","-oUpdateHostKeys=no"] { XCTAssertTrue(options.contains(option)) }
    }
    func testHostKeyAndAuthFailuresRequireAttention() {
        for text in ["Host key verification failed","Permission denied (publickey)"] { XCTAssertEqual(ProcessRunner.classify(255,text).kind,.safety) }
        XCTAssertEqual(ProcessRunner.classify(24,"").kind,.partial)
    }
}
