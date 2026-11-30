import Foundation

struct Store: Sendable {
    var directory: URL
    var file: URL { directory.appendingPathComponent("library.json") }
    var backup: URL { directory.appendingPathComponent("library.previous.json") }
    func load() throws -> Library {
        guard FileManager.default.fileExists(atPath: file.path) else { return Library() }
        let value = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
        guard value.schemaVersion == 1, Set(value.jobs.map(\.id)).count == value.jobs.count else {
            throw Problem("Unsupported or inconsistent job library. Restore a verified backup.")
        }
        return value
    }
    func save(_ library: Library) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try load()
            try Data(contentsOf: file).write(to: backup, options: .atomic)
        }
        try JSONEncoder().encode(library).write(to: file, options: .atomic)
    }
}
