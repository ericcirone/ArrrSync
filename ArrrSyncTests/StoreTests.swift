import XCTest

final class StoreTests: XCTestCase {
    func testDraftRoundTripAndCorruptLibraryIsPreserved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(directory: folder)
        var library = Library()
        library.jobs = [Job(name: "Website")]
        try store.save(library)
        XCTAssertEqual(try store.load().jobs, library.jobs)
        try Data("broken".utf8).write(to: store.file)
        XCTAssertThrowsError(try store.save(Library()))
        XCTAssertEqual(try String(contentsOf: store.file, encoding: .utf8), "broken")
    }
    func testAutomaticWaitDefaultsForOlderLibraries() throws {
        var library = Library()
        XCTAssertNil(library.agentWait); XCTAssertEqual(library.automaticWait, 45)
        let old = try JSONEncoder().encode(library)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("agentWait"))
        XCTAssertEqual(try JSONDecoder().decode(Library.self, from: old).automaticWait, 45)
        library.automaticWait = 15
        XCTAssertEqual(try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library)).automaticWait, 15)
        library.automaticWait = 45
        XCTAssertNil(library.agentWait)
    }
}
