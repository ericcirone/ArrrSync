import AppKit
import CoreServices
import Network

private final class FolderWatch {
    let changed: @Sendable () -> Void
    private var stream: FSEventStreamRef?
    init(path: String, changed: @escaping @Sendable () -> Void) throws {
        self.changed = changed
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, context, _, _, _, _ in
            guard let context else { return }
            Unmanaged<FolderWatch>.fromOpaque(context).takeUnretainedValue().changed()
        }
        guard let stream = FSEventStreamCreate(nil, callback, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, UInt32(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)) else {
            throw Problem("Could not monitor the local folder. Reselect it and enable automation again.")
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else { throw Problem("File monitoring could not start.") }
    }
    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}

@MainActor final class Scheduler {
    unowned let model: Coordinator
    private var watches: [UUID: FolderWatch] = [:]
    private var timers: [UUID: Task<Void, Never>] = [:], retries: [UUID: Task<Void, Never>] = [:]
    private var firstDirty: [UUID: Date] = [:], attempts: [UUID: Int] = [:]
    private var observers: [NSObjectProtocol] = []
    /// Jobs whose last automatic run failed with a network error. A network change tries them again.
    /// Kept across `reload()`, and cleared when an automatic run of the job ends for any other reason.
    private var stalled: Set<UUID> = []
    private var kick: Task<Void, Never>?, lastKick = Date.distantPast, seenPath = false
    private let network = NWPathMonitor()
    /// Seconds a new network gets to settle (VPN routes, DNS) before stalled jobs try again,
    /// and the shortest gap between two such tries, so a flapping network can't loop.
    var settle: TimeInterval = 10, spacing: TimeInterval = 60
    init(_ model: Coordinator) {
        self.model = model
        for event in [NSWorkspace.didWakeNotification, NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            })
        }
        network.pathUpdateHandler = { [weak self] path in
            let usable = path.status == .satisfied
            MainActor.assumeIsolated { self?.pathChanged(usable: usable) }
        }
        network.start(queue: .main)
    }
    func stop() {
        timers.values.forEach { $0.cancel() }; retries.values.forEach { $0.cancel() }
        watches.removeAll(); timers.removeAll(); retries.removeAll(); attempts.removeAll(); firstDirty.removeAll()
    }
    func reload() { stop(); for job in model.data.jobs { configure(job) } }
    func remove(_ id: UUID) {
        watches[id] = nil; timers.removeValue(forKey: id)?.cancel(); retries.removeValue(forKey: id)?.cancel()
        firstDirty[id] = nil; attempts[id] = nil
    }
    private func allowed(_ job: Job) -> Bool {
        model.ready && job.enabled && job.validation != nil && !model.data.paused && !model.held.contains(job.id) && model.data.jobs.contains(job)
    }
    func configure(_ job: Job) {
        remove(job.id)
        guard allowed(job) else { return }
        switch job.schedule {
        case .manual: return
        case .interval:
            let last = model.data.history.first { $0.job == job.id && $0.operation.contains("upload") }?.end ?? .distantPast
            later(job, delay: max(0, last.addingTimeInterval(Double(job.minutes) * 60).timeIntervalSinceNow))
        case .changes:
            do {
                watches[job.id] = try FolderWatch(path: job.source) { [weak self] in
                    Task { @MainActor in self?.dirty(job) }
                }
                model.enqueue(job, .automatic)
            } catch {
                var disabled = job; disabled.enabled = false; try? model.save(disabled); model.problem = error.localizedDescription
            }
        }
    }
    private func dirty(_ job: Job) {
        guard allowed(job) else { return }
        let now = Date.now, first = firstDirty[job.id] ?? now
        firstDirty[job.id] = first
        later(job, delay: max(0, min(5, first.addingTimeInterval(60).timeIntervalSince(now))))
    }
    private func later(_ job: Job, delay: TimeInterval) {
        timers[job.id]?.cancel()
        timers[job.id] = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            firstDirty[job.id] = nil; model.enqueue(job, .automatic)
        }
    }
    /// The monitor reports the current path first; only later updates are changes.
    private func pathChanged(usable: Bool) {
        defer { seenPath = true }
        guard seenPath, usable else { return }
        networkChanged()
    }
    /// The network changed: another Wi-Fi, a VPN connecting, a cable plugged in. Once it settles, try each
    /// job stuck on a network error once more, restarting its bounded retries. Each try is an ordinary
    /// automatic run, with its own fresh preview and checks.
    func networkChanged() {
        guard !stalled.isEmpty else { return }
        kick?.cancel()
        let delay = max(settle, lastKick.addingTimeInterval(spacing).timeIntervalSinceNow)
        kick = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            lastKick = .now; kick = nil
            for id in stalled {
                guard let job = model.data.jobs.first(where: { $0.id == id }) else { stalled.remove(id); continue }
                guard allowed(job) else { continue }
                attempts[id] = nil; retries.removeValue(forKey: id)?.cancel()
                model.enqueue(job, .automatic)
            }
        }
    }
    func finished(_ request: Request, transient: Bool) {
        let job = request.job
        if request.automatic { if transient { stalled.insert(job.id) } else { stalled.remove(job.id) } }
        guard request.automatic, allowed(job) else { return }
        if transient {
            let delays = [30,120,300], index = attempts[job.id] ?? 0
            if index < delays.count {
                attempts[job.id] = index + 1
                retries[job.id]?.cancel()
                retries[job.id] = Task {
                    do { try await Task.sleep(for: .seconds(delays[index])) } catch { return }
                    model.enqueue(job, .automatic)
                }
                return
            }
        }
        attempts[job.id] = nil; retries.removeValue(forKey: job.id)?.cancel()
        if job.schedule == .interval { later(job, delay: Double(job.minutes) * 60) }
    }
}
