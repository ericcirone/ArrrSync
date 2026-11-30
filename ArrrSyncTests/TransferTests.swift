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
}
