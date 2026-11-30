import Foundation
import Darwin

struct EngineInfo: Equatable, Sendable { var path: String, version: String }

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
        Problem("ArrrSync couldn’t access the SSH agent socket. If macOS asks to let ArrrSync access data from other apps, click Allow, then test again. Otherwise check that your user account can access the socket.")
    }
    static func options(_ job: Job) -> [String] {
        var args = ["-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "-oUpdateHostKeys=no", "-oForwardAgent=no", "-oClearAllForwardings=yes", "-oControlMaster=no", "-oControlPath=none", "-oRequestTTY=no", "-oConnectTimeout=12", "-oServerAliveInterval=15", "-oServerAliveCountMax=3","-oPreferredAuthentications=publickey","-oPermitLocalCommand=no",
                    // OpenSSH 10.1+ logs post-quantum key exchange warnings to stderr, which would fail otherwise-successful runs.
                    "-oLogLevel=ERROR"]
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
    func checkAgent(_ job: Job) async throws {
        guard let socket = try Self.socket(job) else { return }
        let name = job.agent == .onePassword ? "1Password SSH agent" : "SSH agent"
        do {
            _ = try await output(Command(path: "/usr/bin/ssh-add", args: ["-l"], environment: ["SSH_AUTH_SOCK": socket], timeout: 45, strictDiagnostics: false))
        } catch let error as Problem where error.code == 1 {
            throw Problem(job.agent == .onePassword
                ? "The 1Password SSH agent has no keys available. Unlock 1Password and check that your SSH key is in a vault the agent uses (Settings → Developer → SSH Agent), then test again."
                : "The SSH agent has no keys. Add your key to the agent, then test again.")
        } catch let error as Problem where error.code == 2 {
            throw Problem("ArrrSync couldn’t connect to the \(name). Make sure it’s running and unlocked. If macOS asks to let ArrrSync access data from other apps, click Allow, then test again.")
        }
    }
    func identity(_ job: Job, engine: EngineInfo) async throws -> EndpointID {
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
        try await checkAgent(job)
        let reply: [String]
        do { reply = try await output(self.script(job, script)) }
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
