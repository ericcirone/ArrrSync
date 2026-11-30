import Foundation
import Darwin

enum Recovery: Sendable, Equatable {
    /// macOS denied file or app data access. Full Disk Access can't be granted programmatically.
    case privacySettings
    /// The server's host key isn't in known_hosts yet.
    case trustHost
}

struct Problem: LocalizedError, Sendable {
    enum Kind: Sendable { case safety, network, partial, failure }
    var message: String
    var kind: Kind = .safety
    var code: Int32? = nil
    /// A step the user can take from the UI to resolve the problem.
    var recovery: Recovery? = nil
    init(_ message: String, _ kind: Kind = .safety, _ code: Int32? = nil, recovery: Recovery? = nil) {
        self.message = message; self.kind = kind; self.code = code; self.recovery = recovery
    }
    var errorDescription: String? { message }
}

enum Agent: String, Codable, CaseIterable { case system = "SSH configuration", onePassword = "1Password", custom = "Custom socket" }
enum Schedule: String, Codable, CaseIterable { case manual = "Manual", changes = "On local changes", interval = "Every N minutes" }

struct FolderID: Codable, Equatable {
    let device: UInt64
    let inode: UInt64
    static func physicalPath(_ path: String) throws -> String {
        guard !path.hasControls else { throw Problem("The selected directory is unavailable.") }
        guard let resolved = realpath(path, nil) else {
            if errno == EPERM || errno == EACCES { throw accessDenied() }
            throw Problem("The selected directory is unavailable.")
        }
        defer { free(resolved) }
        return String(cString: resolved)
    }
    static func read(_ path: String) throws -> Self {
        let physical = try physicalPath(path)
        var info = stat()
        guard path.hasPrefix("/"), path != "/", physical == path,
              !path.hasControls else { throw Problem("Choose an accessible local directory on its original volume.") }
        // Opening the folder lets macOS request access to protected locations.
        guard let handle = opendir(path) else {
            if errno == EPERM || errno == EACCES { throw accessDenied() }
            throw Problem("The selected directory is unavailable.")
        }
        defer { closedir(handle) }
        guard fstat(dirfd(handle), &info) == 0 else { throw Problem("The selected directory is unavailable.") }
        guard access(path, R_OK | X_OK) == 0 else { throw accessDenied() }
        return Self(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: info.st_ino)
    }
    private static func accessDenied() -> Problem {
        Problem("macOS blocked access to this folder. Choose the folder again and allow access if macOS asks. If you denied access earlier, turn on ArrrSync in Privacy & Security → Full Disk Access.", recovery: .privacySettings)
    }
}

extension String {
    var hasControls: Bool { unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
}

struct Job: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var source = ""
    var folder: FolderID?
    var host = "", user = "", port = "", destination = ""
    var agent = Agent.system
    var socket = ""
    var permissions = false, compression = false, checksum = false
    var excludes = ""
    var schedule = Schedule.manual
    var minutes = 15
    var enabled = false
    var validation: EndpointID?
    var address: String { (user.isEmpty ? "" : user + "@") + host + ":" + destination }
    var patterns: [String] { excludes.components(separatedBy: "\n").filter { !$0.isEmpty } }
    func check() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Problem("Enter a job name.") }
        guard try FolderID.read(source) == folder else { throw Problem("The source folder or volume changed. Select the folder again.") }
        func safeName(_ value: String) -> Bool {
            value.range(of: #"\A[A-Za-z0-9_][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil
        }
        guard safeName(host), user.isEmpty || safeName(user) else { throw Problem("Enter a DNS name, IPv4 address or SSH alias and a valid username.") }
        guard port.isEmpty || (UInt16(port).map { $0 > 0 && String($0) == port } == true) else { throw Problem("Enter a port from 1 to 65535.") }
        try Self.checkDestination(destination)
        guard !patterns.contains(where: { $0.hasControls }), (1...10080).contains(minutes) else { throw Problem("Check exclude rules and interval (1–10080 minutes).") }
    }
    static func checkDestination(_ path: String) throws {
        let parts = path.split(separator: "/")
        guard path.hasPrefix("/"), parts.count >= 2, path == "/" + parts.joined(separator: "/"),
              !parts.contains("."), !parts.contains(".."), !path.hasControls else {
            throw Problem("Choose a specific absolute server directory below a top-level folder, without a trailing slash.")
        }
    }
}
struct EndpointID: Codable, Equatable {
    var canonical: String, identity: String, effectiveHost: String, engine: String
    var server: String { effectiveHost.components(separatedBy: "\n").filter { !$0.hasPrefix("user ") }.joined(separator: "\n") }
}
struct Run: Identifiable, Codable, Equatable {
    var id = UUID(), job: UUID
    var name: String, operation: String
    var start = Date(), end: Date?
    var result = "Running", detail = ""
    var count: Int?, exit: Int32?
}
struct Library: Codable {
    var schemaVersion = 1
    var jobs: [Job] = [], history: [Run] = []
    var engine = "", defaultAgent = Agent.system, paused = false, notifications = false
    var retention = 30
}
