import Foundation
import Darwin

struct Command: Sendable {
    var path: String, args: [String]
    var environment: [String: String] = [:]
    var timeout: TimeInterval = 45
    var separator: UInt8 = 10
    var progressRecords = false
    /// Bytes written to the child's stdin, which is otherwise /dev/null.
    var input: Data? = nil
    /// When false, stderr output from a successful (exit 0) command is not treated as a failure.
    var strictDiagnostics = true
    /// Receives each stderr line as it arrives, for the live job log.
    var diagnostics: (@Sendable (String) -> Void)? = nil
}
typealias RecordSink = @Sendable (Data) throws -> Void
protocol Running: Sendable {
    func run(_ command: Command, record: @escaping RecordSink) async throws
}
/// Spawn a private process group so cancel also reaches rsync's OpenSSH child.
struct ProcessRunner: Running {
    func run(_ command: Command, record: @escaping RecordSink) async throws {
        let worker = Task.detached { try execute(command, record) }
        try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
    private func execute(_ command: Command, _ record: RecordSink) throws {
        try Task.checkCancellation()
        let stdout = Pipe(), stderr = Pipe(), stdin = command.input.map { _ in Pipe() }
        var attrs: posix_spawnattr_t?, files: posix_spawn_file_actions_t?
        posix_spawnattr_init(&attrs); posix_spawn_file_actions_init(&files)
        defer { posix_spawnattr_destroy(&attrs); posix_spawn_file_actions_destroy(&files) }
        posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
        posix_spawnattr_setpgroup(&attrs, 0)
        if let stdin { posix_spawn_file_actions_adddup2(&files, stdin.fileHandleForReading.fileDescriptor, 0) }
        else { posix_spawn_file_actions_addopen(&files, 0, "/dev/null", O_RDONLY, 0) }
        posix_spawn_file_actions_adddup2(&files, stdout.fileHandleForWriting.fileDescriptor, 1)
        posix_spawn_file_actions_adddup2(&files, stderr.fileHandleForWriting.fileDescriptor, 2)
        var env = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "LOGNAME", "SSH_AUTH_SOCK", "TMPDIR"].contains($0.key) }
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"; env["LC_ALL"] = "C"
        env.merge(command.environment) { _, new in new }
        let argv = ([command.path] + command.args).map { strdup($0) } + [nil]
        let envp = env.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, command.path, &files, &attrs, argv, envp)
        guard rc == 0 else { throw Problem("Could not start \(command.path): \(String(cString: strerror(rc)))") }
        stdout.fileHandleForWriting.closeFile(); stderr.fileHandleForWriting.closeFile()
        if let stdin, let input = command.input {
            stdin.fileHandleForReading.closeFile()
            let fd = stdin.fileHandleForWriting.fileDescriptor
            _ = fcntl(fd, F_SETNOSIGPIPE, 1)
            // Small scripts fit in the pipe buffer; a child that exits early surfaces through its exit status.
            input.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count {
                    let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
                    if n > 0 { offset += n } else if n < 0 && errno == EINTR { continue } else { break }
                }
            }
            stdin.fileHandleForWriting.closeFile()
        }
        var descriptors = [stdout, stderr].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var buffer = [UInt8](repeating: 0, count: 65536)
        var pending = Data(), diagnostic = Data(), errorLine = Data(), failure: Error?, stopping: TimeInterval?
        let start = ProcessInfo.processInfo.systemUptime
        var status: Int32 = 0
        while true {
            let now = ProcessInfo.processInfo.systemUptime
            if Task.isCancelled { failure = CancellationError() }
            if command.timeout > 0 && now - start > command.timeout && failure == nil {
                var timeout = Problem("Connection timed out. Check the network and try again.", .network); timeout.timedOut = true
                failure = timeout
            }
            if failure != nil {
                if stopping == nil { stopping = now; kill(-pid, SIGTERM) }
                else if now - stopping! > 1 { kill(-pid, SIGKILL) }
            }
            let ready = poll(&descriptors, 2, 100)
            if ready > 0 {
                for i in descriptors.indices where descriptors[i].revents != 0 {
                    let n = read(descriptors[i].fd, &buffer, buffer.count)
                    if n <= 0 { if n == 0 || errno != EINTR { descriptors[i].fd = -1 }; continue }
                    if i == 1 {
                        if let sink = command.diagnostics {
                            for byte in buffer[..<n] {
                                if byte == 10 || byte == 13 {
                                    if !errorLine.isEmpty { sink(String(decoding: errorLine, as: UTF8.self)); errorLine.removeAll(keepingCapacity: true) }
                                } else if errorLine.count < 4096 { errorLine.append(byte) }
                            }
                        }
                        diagnostic.append(contentsOf: buffer[..<n])
                        if diagnostic.count > 8192 { diagnostic = Data(diagnostic.suffix(8192)) }
                    } else if failure == nil {
                        do {
                            var begin = 0
                            for end in 0..<n where buffer[end] == command.separator || (command.progressRecords && buffer[end] == 13) {
                                pending.append(contentsOf: buffer[begin..<end]); try record(pending)
                                pending.removeAll(keepingCapacity: true); begin = end + 1
                            }
                            pending.append(contentsOf: buffer[begin..<n])
                            if pending.count > 65536 { throw Problem("Unexpectedly long engine output.") }
                        } catch { failure = error }
                    }
                }
            }
            if descriptors.allSatisfy({ $0.fd < 0 }), waitpid(pid, &status, WNOHANG) == pid { break }
        }
        if !errorLine.isEmpty { command.diagnostics?(String(decoding: errorLine, as: UTF8.self)) }
        if let failure { throw failure }
        let code = status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        if code != 0 { throw Self.classify(code, String(decoding: diagnostic, as: UTF8.self)) }
        if !pending.isEmpty { try record(pending) }
        if command.strictDiagnostics && !diagnostic.isEmpty { throw Problem("The engine reported a diagnostic. Check permissions and engine configuration before retrying.", .partial, code) }
    }
    static func classify(_ code: Int32, _ diagnostic: String) -> Problem {
        let text = diagnostic.lowercased()
        // Only retain known messages. Remote banners, environment and key paths can contain secrets.
        // OpenSSH: "No ED25519 host key is known for x and you have requested strict checking."
        if text.contains("host key is known for") && !text.contains("has changed") && !text.contains("identification has changed") {
            return Problem("This Mac doesn’t recognize the server’s host key yet. Select Review Server Key to compare its fingerprint with the one your server or hosting provider shows, then trust it.", .safety, code, recovery: .trustHost)
        }
        if text.contains("host key") || text.contains("identification has changed") {
            return Problem("Host key verification failed. Investigate changes and verify the fingerprint through a trusted channel before enrolling the host in Terminal.", .safety, code)
        }
        if text.contains("too many authentication failures") {
            return Problem("The server rejected the connection after too many keys were offered. Add a Host entry for this server in ~/.ssh/config with IdentityFile set to the key’s public key file and IdentitiesOnly yes, then test again.", .safety, code)
        }
        if text.contains("could not resolve hostname") {
            return Problem("Couldn’t find the server. Check the host name or SSH alias.", .network, code)
        }
        // OpenSSH: "sign_and_send_pubkey: signing failed for ED25519 "key" from agent: agent refused operation".
        // The agent (for example a locked 1Password) declined, not the server, so the job itself is still sound.
        if text.contains("agent refused") || text.contains("signing failed") || text.contains("communication with agent failed") {
            var problem = Problem.agentApproval; problem.code = code
            return problem
        }
        if text.contains("permission denied (") {
            return Problem("SSH authentication failed. Check your SSH alias, unlock the agent and approve its request.", .safety, code)
        }
        if [23,24].contains(code) { return Problem("Partial transfer. Some files could not be read or changed during scanning. Preview again.", .partial, code) }
        if [10,12,30,35].contains(code) || ["timed out","connection reset","network is unreachable","connection refused","no route to host","broken pipe"].contains(where: text.contains) {
            return Problem("Connection interrupted. Check the network and server, then preview again.", .network, code)
        }
        if text.contains("no space left") { return Problem("Destination is out of space. Some files may have transferred.", .partial, code) }
        if text.contains("permission denied") { return Problem("Access denied. Check folder permissions on both endpoints.", .safety, code) }
        return Problem("Operation failed (exit \(code)). Check server access, rsync availability and folder permissions.", .failure, code)
    }
}
/// Written only by the runner's serial stdout callback, read after it returns.
final class Lines: @unchecked Sendable {
    var values: [String] = []
    func append(_ data: Data) throws {
        guard values.count < 4096, let value = String(data: data, encoding: .utf8) else { throw Problem("Unexpected command response.") }
        values.append(value)
    }
}
