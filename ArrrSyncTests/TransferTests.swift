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
        job.excludes = "# only a comment\n.git/"
        XCTAssertEqual(job.patterns, [".git/"])
        let args = try Transfer().command(Job(source: "/a", host: "h", destination: "/d", excludes: fresh), engine: EngineInfo(path: "/tmp/rsync", version: "3"), dry: true).args
        XCTAssertTrue(args.contains("--exclude=._*") && args.contains("--exclude=~$*"))
        XCTAssertFalse(args.contains { $0.hasPrefix("--exclude=#") })
    }
}
