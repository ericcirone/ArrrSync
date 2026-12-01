import SwiftUI
import UserNotifications

struct Request {
    enum Mode { case preview, approved(Preview), automatic }
    let job: Job, mode: Mode
    var automatic: Bool { if case .automatic = mode { return true }; return false }
}
/// A macOS notification. `approval` adds an Upload Now button that retries the job while the user is present.
struct Notice: Sendable, Equatable {
    var job: UUID, title: String, body: String, approval = false
}
@MainActor @Observable final class Coordinator {
    var data = Library()
    var ready = false
    var problem = ""
    var phase = "Idle"
    var selection: UUID?
    var editor: Job?
    var deleting: Job?
    var previews: [Preview] = []
    var batchConfirmation = false
    var queue: [Request] = []
    var active: Request?
    var started: Date?
    /// Live log of the running operation, kept until the next one starts.
    var log: JobLog?
    var discovery = ""
    var engineAvailable = false
    private let disk: Store
    private let transfer: Transfer
    private var work: Task<Void, Never>?
    private var writing: Task<Void, Error>?
    var scheduler: Scheduler?
    private var lastNotification: [UUID: String] = [:]
    private let notify: @Sendable (Notice) async -> Void
    /// Jobs whose automatic uploads wait until the user approves the SSH agent. Kept in memory only:
    /// after a relaunch, automation tries again and asks again if the agent still needs approval.
    var held: Set<UUID> = []
    var job: Job? { data.jobs.first { $0.id == selection } }
    init(disk: Store = Store(directory: URL.applicationSupportDirectory.appending(path: "ArrrSync")), transfer: Transfer = Transfer(),
         notify: @escaping @Sendable (Notice) async -> Void = Coordinator.post) {
        self.disk = disk
        self.transfer = transfer
        self.notify = notify
        Task {
            do {
                let disk = self.disk
                data = try await Task.detached { try disk.load() }.value
                for index in data.history.indices where data.history[index].end == nil {
                    data.history[index].end = .now; data.history[index].result = "Interrupted"
                    data.history[index].detail = "ArrrSync stopped during this operation. Preview again before retrying."
                    let id = data.history[index].job
                    if let j = data.jobs.firstIndex(where: { $0.id == id }) { data.jobs[j].enabled = false }
                }
                ready = true; selection = data.jobs.first?.id
                if !data.history.isEmpty { persist() }
                scheduler = Scheduler(self); scheduler?.reload()
                await rescan()
            } catch { problem = "Cannot read the job library. Automation is stopped. \(error.localizedDescription)" }
        }
    }
    func persist() {
        guard ready else { return }
        let cutoff = Date.now.addingTimeInterval(-Double(max(1,min(365,data.retention))) * 86400)
        data.history.removeAll { $0.end.map { $0 < cutoff } ?? false }
        if data.history.count > 3000 { data.history.removeLast(data.history.count - 3000) }
        let disk = disk, snapshot = data, previous = writing
        let next = Task.detached {
            try await previous?.value
            try disk.save(snapshot)
        }
        writing = next
        Task { do { try await next.value } catch {
            ready = false; queue = []; scheduler?.stop(); work?.cancel()
            problem = "Could not save the library. Automatic uploads stopped. \(error.localizedDescription)"
        } }
    }
    func flush() async throws { try await writing?.value }
    func rescan() async {
        let path = data.engine
        do {
            let info = try await transfer.connection.locate(path)
            guard data.engine == path else { return }
            discovery = info.path + " · " + info.version; engineAvailable = true
        } catch { if data.engine == path { discovery = error.localizedDescription; engineAvailable = false } }
    }
    func test(_ job: Job) async throws -> EndpointID {
        try job.check()
        let path = data.engine
        let engine = try await transfer.connection.locate(path)
        let identity = try await transfer.connection.identity(job, engine: engine)
        guard path == data.engine else { throw Problem("Engine settings changed. Test again.") }
        try unique(identity, for: job.id)
        return identity
    }
    func scanHostKey(_ job: Job) async throws -> HostKey { try await transfer.connection.scanHostKey(job) }
    func trust(_ key: HostKey) async throws {
        try await Task.detached { try Connection.trust(key) }.value
    }
    func unique(_ value: EndpointID, for id: UUID) throws {
        for other in data.jobs where other.id != id {
            guard let endpoint = other.validation else { continue }
            if endpoint.server == value.server &&
                (value.identity == endpoint.identity || value.canonical.hasPrefix(endpoint.canonical + "/") || endpoint.canonical.hasPrefix(value.canonical + "/") || value.canonical == endpoint.canonical) {
                throw Problem("This destination overlaps the job “\(other.name)”. Choose a separate server directory.")
            }
        }
    }
    func save(_ job: Job) throws {
        guard ready, active?.job.id != job.id else { throw Problem("Wait for this operation to finish before editing.") }
        if let v = job.validation { try unique(v, for: job.id) }
        queue.removeAll { $0.job.id == job.id }; previews.removeAll { $0.job.id == job.id }; held.remove(job.id)
        if let i = data.jobs.firstIndex(where: { $0.id == job.id }) { data.jobs[i] = job } else { data.jobs.append(job) }
        selection = job.id; persist(); scheduler?.configure(job)
    }
    func remove(_ job: Job) {
        guard ready, active?.job.id != job.id else { return }
        queue.removeAll { $0.job.id == job.id }; previews.removeAll { $0.job.id == job.id }
        data.jobs.removeAll { $0.id == job.id }; data.history.removeAll { $0.job == job.id }; held.remove(job.id)
        scheduler?.remove(job.id); selection = data.jobs.first?.id; persist()
    }
    func duplicate(_ job: Job) {
        var copy = job; copy.id = UUID(); copy.name += " Copy"; copy.validation = nil; copy.enabled = false
        do { try save(copy) } catch { problem = error.localizedDescription }
    }
    func pause() {
        data.paused.toggle()
        if data.paused { queue.removeAll { $0.automatic } }
        persist(); scheduler?.reload()
    }
    func setEngine(_ path: String) {
        guard active == nil, ready, data.engine != path else { return }
        data.engine = path; queue = []; previews = []
        for i in data.jobs.indices { data.jobs[i].enabled = false; data.jobs[i].validation = nil }
        persist(); scheduler?.reload(); Task { await rescan() }
    }
    func status(_ job: Job) -> String {
        if active?.job.id == job.id { return phase }
        if queue.contains(where: { $0.job.id == job.id }) { return "Queued" }
        if job.validation == nil { return "Needs validation" }
        if job.enabled && data.paused { return "Paused" }
        return data.history.first { $0.job == job.id }?.result ?? "Ready"
    }
    func enqueue(_ job: Job, _ mode: Request.Mode = .preview) {
        let item = Request(job: job, mode: mode)
        guard ready, data.jobs.contains(job), job.validation != nil else { return }
        if item.automatic && (!job.enabled || data.paused || job.schedule == .manual || held.contains(job.id)) { return }
        if queue.contains(where: { $0.job.id == job.id && $0.automatic == item.automatic }) { return }
        queue.append(item); next()
    }
    /// Upload Now from the approval notification: resume automation and run it while the user is there to approve.
    func resume(_ id: UUID) {
        guard held.remove(id) != nil, let job = data.jobs.first(where: { $0.id == id }) else { return }
        scheduler?.configure(job); enqueue(job, .automatic)
    }
    func cancel(_ id: UUID) {
        queue.removeAll { $0.job.id == id }
        if active?.job.id == id { work?.cancel() }
    }
    func next() {
        guard active == nil, ready, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        active = item; started = .now; phase = "Connecting"
        work = Task { await execute(item) }
    }
    private func execute(_ item: Request) async {
        var run = Run(job: item.job.id, name: item.job.name, operation: item.automatic ? "Automatic upload" : "Preview")
        let id = run.id
        if case .approved = item.mode { run.operation = "Manual upload" }
        data.history.insert(run, at: 0); persist()
        let buffer = LogBuffer(), live = JobLog(job: item.job.id, name: item.job.name, operation: run.operation)
        log = live
        let drain = Task { @MainActor in
            while !Task.isCancelled { live.append(buffer.drain()); try? await Task.sleep(for: .milliseconds(250)) }
        }
        var transient = false, approval = false
        let update: @Sendable (String) -> Void = { [weak self] value in Task { @MainActor in
            if self?.data.history.first?.id == id && self?.active != nil { self?.phase = value }
        } }
        do {
            try await flush()
            let wait = TimeInterval(item.automatic ? data.automaticWait : Library.defaultWait)
            let plan = try await transfer.preview(item.job, path: data.engine, log: buffer, wait: wait, progress: update)
            try Task.checkCancellation()
            var upload = false
            switch item.mode {
            case .preview: previews.append(plan)
            case .automatic: upload = true
            case .approved(let old):
                if old.job == plan.job && old.fingerprint == plan.fingerprint { upload = true }
                else { previews.append(plan); run.detail = "The plan changed. Review the refreshed preview and approve again." }
            }
            run.count = plan.count
            if upload && plan.count > 0 {
                run.count = try await transfer.upload(plan, path: data.engine, log: buffer, wait: wait, progress: update)
                run.result = "Success"
                lastNotification[item.job.id] = nil
            } else { run.result = plan.count == 0 ? "No changes" : "Preview ready" }
            if plan.skipped > 0 { run.detail += " Skipped \(plan.skipped) non-regular entries."; if upload { run.result = "Warning" } }
            run.exit = 0
        } catch is CancellationError {
            run.result = "Canceled"; run.detail = "An interrupted upload may have completed some files. Preview before retrying."
        } catch {
            let error = error as? Problem ?? Problem(error.localizedDescription)
            run.result = error.kind == .partial ? "Warning" : ([.safety, .approval].contains(error.kind) ? "Attention" : "Failed")
            run.detail = error.message; run.exit = error.code; transient = error.kind == .network; approval = error.kind == .approval
            if approval {
                // The job and its server checks are still valid. Hold its automation, without retries that would
                // prompt again, until the user approves from the notification or runs the job themselves.
                held.insert(item.job.id); scheduler?.remove(item.job.id)
                queue.removeAll { $0.job.id == item.job.id && $0.automatic }
            } else if !transient, let i = data.jobs.firstIndex(where: { $0.id == item.job.id }) {
                data.jobs[i].enabled = false
                if error.kind == .safety { data.jobs[i].validation = nil }
                queue.removeAll { $0.job.id == item.job.id }; scheduler?.remove(item.job.id)
            }
            if approval && item.automatic {
                // Sent whenever macOS allows ArrrSync's notifications: it asks for the user, not just reports.
                lastNotification[item.job.id] = error.message
                let agent = item.job.agent == .onePassword ? "1Password" : "your SSH agent"
                await notify(Notice(job: item.job.id, title: "“\(item.job.name)” needs your approval",
                                   body: "Automatic uploads for this job are on hold. Choose Upload Now, then unlock and approve the request in \(agent).", approval: true))
            } else if data.notifications && lastNotification[item.job.id] != error.message {
                lastNotification[item.job.id] = error.message
                await notify(Notice(job: item.job.id, title: item.job.name + " · " + run.result, body: error.message))
            }
        }
        run.end = .now
        buffer.add(.status, "\(run.result)" + (run.detail.isEmpty ? "" : " · " + run.detail.trimmingCharacters(in: .whitespaces)))
        drain.cancel(); live.append(buffer.drain()); live.result = run.result; live.finished = run.end
        if let i = data.history.firstIndex(where: { $0.id == run.id }) { data.history[i] = run }
        active = nil; phase = "Idle"; started = nil; work = nil; persist()
        // Any run that got past the agent shows it's approved again, so held automation resumes.
        let released = !approval && held.remove(item.job.id) != nil
        scheduler?.finished(item, transient: transient)
        if released, !item.automatic, let job = data.jobs.first(where: { $0.id == item.job.id }) { scheduler?.configure(job) }
        next()
    }
    nonisolated static let approvalCategory = "agent-approval", uploadAction = "upload-now"
    /// Post through macOS. Fails silently when the user hasn't allowed notifications.
    nonisolated static func post(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title; content.body = notice.body
        content.userInfo = ["job": notice.job.uuidString]
        if notice.approval { content.categoryIdentifier = approvalCategory }
        try? await UNUserNotificationCenter.current().add(.init(identifier: notice.job.uuidString, content: content, trigger: nil))
    }
}
