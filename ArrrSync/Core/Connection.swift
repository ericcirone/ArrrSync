import Foundation
import Darwin

struct EngineInfo: Equatable, Sendable { var path: String, version: String }
/// A server key captured for the user to review before ArrrSync trusts it.
struct HostKey: Sendable, Equatable {
    var entries: [String], fingerprints: [String], file: String
}

struct Connection: Sendable {
    var runner: any Running = ProcessRunner()
    func output(_ command: Command) async throws -> [String] {
        let lines = Lines()
        try await runner.run(command, record: lines.append)
        return lines.values
    }
    static func version(_ lines: [String]) throws -> String {
        guard let line = lines.first, let range = line.range(of: #"^rsync\s+version\s+3\.\d+\.\d+"#, options: .regularExpression) else {
            throw Problem("A compatible upstream rsync 3.x is required on both computers.")
        }
        return String(line[range]).split(separator: " ").last.map(String.init) ?? line
    }
    func locate(_ custom: String) async throws -> EngineInfo {
        let paths = custom.isEmpty ? ["/opt/homebrew/bin/rsync", "/usr/local/bin/rsync", "/usr/bin/rsync"] : [custom]
        for path in paths where path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) {
            do {
                let version = try Self.version(await output(Command(path: path, args: ["--version"])))
                _ = try await output(Command(path: path, args: ["--protect-args", "--itemize-changes", "--outbuf=L", "--version"]))
                return EngineInfo(path: path, version: version)
            } catch is CancellationError { throw CancellationError() } catch { continue }
        }
        throw Problem("Install current rsync (brew install rsync), or select a compatible executable in Settings.")
    }
    static func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    // rsync's -e parser uses doubled matching quotes inside a quoted word.
    static func transport(_ words: [String]) -> String {
        words.map { "'" + $0.replacingOccurrences(of: "'", with: "''") + "'" }.joined(separator: " ")
    }
    static func socket(_ job: Job) throws -> String? {
        guard job.agent != .system else { return nil }
        let input = job.agent == .onePassword ? "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock" : job.socket
        let path = (input as NSString).expandingTildeInPath
        var s = stat()
        let unavailable = job.agent == .onePassword
            ? "The 1Password SSH agent socket is unavailable. Open 1Password → Settings → Developer, enable Use the SSH Agent, then test again."
            : "The custom SSH agent socket is unavailable. Enter the path to a running agent’s socket, then test again."
        guard path.hasPrefix("/"), !path.hasControls else { throw Problem(unavailable) }
        if job.agent == .onePassword {
            // Open the protected directory so macOS can ask for app data access.
            let directory = (path as NSString).deletingLastPathComponent
            guard let handle = opendir(directory) else {
                if errno == EPERM || errno == EACCES { throw socketAccessDenied() }
                throw Problem(unavailable)
            }
            closedir(handle)
        }
        guard stat(path, &s) == 0 else {
            if errno == EPERM || errno == EACCES { throw socketAccessDenied() }
            throw Problem(unavailable)
        }
        guard s.st_mode & S_IFMT == S_IFSOCK else { throw Problem(unavailable) }
        guard access(path, W_OK) == 0 else {
            if errno == EPERM || errno == EACCES { throw socketAccessDenied() }
            throw Problem(unavailable)
        }
        return path
    }
    private static func socketAccessDenied() -> Problem {
        Problem("macOS blocked ArrrSync from the SSH agent socket. If macOS asks to let ArrrSync access data from other apps, click Allow, then test again. If you denied access earlier, turn on ArrrSync in Privacy & Security → Full Disk Access.", recovery: .privacySettings)
    }
    static func options(_ job: Job) -> [String] {
        var args = ["-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "-oUpdateHostKeys=no", "-oForwardAgent=no", "-oClearAllForwardings=yes", "-oControlMaster=no", "-oControlPath=none", "-oRequestTTY=no", "-oConnectTimeout=12", "-oServerAliveInterval=15", "-oServerAliveCountMax=3","-oPreferredAuthentications=publickey","-oPermitLocalCommand=no",
                    // OpenSSH 10.1+ logs post-quantum key exchange warnings to stderr, which would fail otherwise-successful runs.
                    "-oLogLevel=ERROR"]
        // Servers trusted in ArrrSync live in its own file, consulted alongside the system list. This works whatever
        // UserKnownHostsFile says (including /dev/null) and leaves ~/.ssh untouched. A changed key in any file still fails.
        if let trusted = trustedHostsOption { args.append(trusted) }
        if job.agent != .system { args.append("-oIdentityAgent=SSH_AUTH_SOCK") }
        if !job.user.isEmpty { args += ["-l", job.user] }
        if !job.port.isEmpty { args += ["-p", job.port] }
        return args
    }
    func ssh(_ job: Job, _ args: [String], separator: UInt8 = 10, timeout: TimeInterval = 45) throws -> Command {
        let socket = try Self.socket(job)
        // Remote shell startup files may write to stderr; callers validate stdout instead.
        return Command(path: "/usr/bin/ssh", args: Self.options(job) + args, environment: socket.map { ["SSH_AUTH_SOCK": $0] } ?? [:], timeout: timeout, separator: separator, strictDiagnostics: false)
    }
    /// Run a POSIX sh script on the server regardless of the account's login shell (e.g. fish).
    func script(_ job: Job, _ body: String, separator: UInt8 = 10, timeout: TimeInterval = 45) throws -> Command {
        var command = try ssh(job, [job.host, "sh", "-s"], separator: separator, timeout: timeout)
        command.input = Data(body.utf8)
        return command
    }
    /// Ask the selected agent for its keys so access and empty-agent problems get specific guidance.
    func checkAgent(_ job: Job, wait: TimeInterval = TimeInterval(Library.defaultWait)) async throws {
        guard let socket = try Self.socket(job) else { return }
        let name = job.agent == .onePassword ? "1Password SSH agent" : "SSH agent"
        do {
            _ = try await output(Command(path: "/usr/bin/ssh-add", args: ["-l"], environment: ["SSH_AUTH_SOCK": socket], timeout: wait, strictDiagnostics: false))
        } catch let error as Problem where error.code == 1 {
            throw Problem(job.agent == .onePassword
                ? "The 1Password SSH agent has no keys available. Unlock 1Password and check that your SSH key is in a vault the agent uses (Settings → Developer → SSH Agent), then test again."
                : "The SSH agent has no keys. Add your key to the agent, then test again.")
        } catch let error as Problem where error.timedOut {
            // A locked 1Password holds the request until someone unlocks it.
            throw Problem.agentApproval
        } catch let error as Problem where error.code == 2 {
            throw Problem("ArrrSync couldn’t connect to the \(name). Make sure it’s running and unlocked. If macOS asks to let ArrrSync access data from other apps, click Allow. If you denied access earlier, turn on ArrrSync in Privacy & Security → Full Disk Access.", recovery: .privacySettings)
        }
    }
    /// After a command times out, tell a stalled SSH agent from a network problem: connect again without the agent.
    /// If the server is reachable and its host key checks out, the earlier connection was most likely waiting for
    /// the agent, for example 1Password waiting for the user to unlock it or approve the request.
    func agentStalled(_ job: Job) async -> Bool {
        let refused = Lines()
        // ssh uses the first value it sees for each option, so these overrides precede the job options.
        // Authentication is expected to fail; BatchMode keeps password authentication from prompting.
        let probe = ["-oIdentityAgent=none", "-oIdentitiesOnly=yes", "-oPreferredAuthentications=password", "-oKbdInteractiveAuthentication=no"]
        var command = Command(path: "/usr/bin/ssh", args: probe + Self.options(job) + [job.host, "true"], timeout: 20, strictDiagnostics: false)
        // Only checked for one known phrase, never stored or shown.
        command.diagnostics = { line in if line.lowercased().contains("permission denied (") { try? refused.append(Data("denied".utf8)) } }
        do { try await runner.run(command, record: { _ in }); return true }
        catch { return !refused.values.isEmpty }
    }
    /// Host keys the user trusted from ArrrSync.
    static let trustedHostsFile = URL.applicationSupportDirectory.appending(path: "ArrrSync/known_hosts").path
    static var trustedHostsOption: String? {
        let file = trustedHostsFile
        guard file.hasPrefix("/"), !file.contains("\""), !file.contains("%"), !file.hasControls else { return nil }
        return "-oGlobalKnownHostsFile=/etc/ssh/ssh_known_hosts /etc/ssh/ssh_known_hosts2 \"" + file + "\""
    }
    /// Fetch the key the server presents, as ssh itself would record it (aliases, HostKeyAlias,
    /// ports, ProxyJump, hashing), without authenticating or touching any known_hosts file.
    func scanHostKey(_ job: Job) async throws -> HostKey {
        try job.check()
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "ArrrSync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let scratch = directory.appending(path: "known_hosts").path
        // ssh uses the first value it sees for each option, so these overrides precede the job options.
        let probe = ["-oStrictHostKeyChecking=accept-new", "-oUserKnownHostsFile=\"\(scratch)\"", "-oGlobalKnownHostsFile=/dev/null",
                     "-oIdentityAgent=none", "-oIdentitiesOnly=yes", "-oPreferredAuthentications=password", "-oKbdInteractiveAuthentication=no"]
        var failure: Error?
        // Authentication is expected to fail; only the key exchange matters.
        do { try await runner.run(Command(path: "/usr/bin/ssh", args: probe + Self.options(job) + [job.host, "true"], timeout: 30), record: { _ in }) }
        catch is CancellationError { throw CancellationError() } catch { failure = error }
        let lines = ((try? String(contentsOfFile: scratch, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard !lines.isEmpty else {
            if let problem = failure as? Problem, problem.kind == .network { throw problem }
            throw Problem("ArrrSync couldn’t read the server’s host key. Check the host, port and network, then try again.", .network)
        }
        let prints = try await output(Command(path: "/usr/bin/ssh-keygen", args: ["-l", "-E", "sha256", "-f", scratch], timeout: 15))
        let fingerprints: [String] = prints.compactMap { line in
            let words = line.split(separator: " ")
            guard let print = words.first(where: { $0.hasPrefix("SHA256:") }) else { return nil }
            let type = words.last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "()")) } ?? "Key"
            return type + " " + print
        }
        guard !fingerprints.isEmpty else { throw Problem("ArrrSync couldn’t read the server’s host key fingerprint.") }
        return HostKey(entries: lines, fingerprints: fingerprints, file: Self.trustedHostsFile)
    }
    /// Append a reviewed key to ArrrSync's trusted hosts file.
    static func trust(_ key: HostKey) throws {
        let url = URL(fileURLWithPath: key.file), fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !fm.fileExists(atPath: url.path) { guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw Problem("Couldn’t create \(key.file).") } }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        var text = key.entries.joined(separator: "\n") + "\n"
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            if handle.readData(ofLength: 1) != Data("\n".utf8) { text = "\n" + text }
            try handle.seekToEnd()
        }
        try handle.write(contentsOf: Data(text.utf8))
    }
    /// `wait` limits each step that may wait for the SSH agent: the agent check and the server check.
    func identity(_ job: Job, engine: EngineInfo, wait: TimeInterval = TimeInterval(Library.defaultWait)) async throws -> EndpointID {
        try job.check()
        let effective = try await output(ssh(job, ["-G", job.host])).filter { $0.hasPrefix("hostname ") || $0.hasPrefix("port ") || $0.hasPrefix("user ") }.joined(separator: "\n")
        // Verify physical path and device/inode on GNU/Linux and Darwin. No remote writes.
        let script = """
        set -e
        export LC_ALL=C
        p=\(Self.shellQuote(job.destination))
        cd -P "$p" && test -r . && test -w . && test -x . || exit 71
        actual=$(pwd -P) && home=$(cd -P "$HOME" && pwd -P) || exit 71
        test "$actual" = "$p" && test "$actual" != "$home" || exit 72
        case "$(uname -s)" in
          Linux) ident=$(stat -c '%d:%i' .) ;;
          Darwin) ident=$(stat -f '%d:%i' .) ;;
          *) exit 73 ;;
        esac
        printf '%s\\n' "$actual" "$ident"
        rsync --protect-args --itemize-changes --outbuf=L --version
        """
        try await checkAgent(job, wait: wait)
        let reply: [String]
        do { reply = try await output(self.script(job, script, timeout: wait)) }
        catch let error as Problem {
            switch error.code {
            case 71: throw Problem("The server directory must exist and allow reading, writing and traversal.", .safety, 71)
            case 72: throw Problem("Use the physical server directory. Home and symlink aliases are blocked.", .safety, 72)
            case 73: throw Problem("Directory identity requires a GNU/Linux or macOS server.", .safety, 73)
            case 127: throw Problem("Install upstream rsync 3.x on the server's SSH command path.", .safety, 127)
            default: throw error
            }
        }
        guard reply.count >= 3, reply[0] == job.destination, reply[1].range(of: #"\A[0-9]+:[0-9]+\z"#, options: .regularExpression) != nil else { throw Problem("Unexpected server identity response. Check shell startup output.") }
        let remoteVersion = try Self.version(Array(reply.dropFirst(2)))
        return EndpointID(canonical: reply[0], identity: reply[1], effectiveHost: effective, engine: engine.path + " " + engine.version + " / " + remoteVersion)
    }
}
