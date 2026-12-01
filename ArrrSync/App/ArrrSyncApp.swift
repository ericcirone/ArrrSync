import SwiftUI
import UserNotifications

@MainActor final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    /// UserDefaults key: run without a Dock icon, from the menu bar only.
    static let menuBarOnlyKey = "menuBarOnly"
    static var menuBarOnly: Bool { UserDefaults.standard.bool(forKey: menuBarOnlyKey) }
    weak var model: Coordinator?
    /// Opens the main window. Set by the menu bar item, which exists even when no window does.
    var openMain: (() -> Void)?
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Set before launch finishes so a notification that launched ArrrSync still reaches the delegate.
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(identifier: Coordinator.approvalCategory,
            actions: [UNNotificationAction(identifier: Coordinator.uploadAction, title: "Upload Now", options: [.foreground])], intentIdentifiers: [])])
    }
    /// Show ArrrSync's notifications even while it's the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        guard let job = (response.notification.request.content.userInfo["job"] as? String).flatMap(UUID.init) else { return }
        await MainActor.run { respond(action, job: job) }
    }
    /// Clicking the notification opens the job. Upload Now also resumes the held job and runs it.
    /// ArrrSync comes to the front first: in practice 1Password doesn't show its unlock and approval prompt
    /// for a request from a background app, so the run would wait without asking.
    private func respond(_ action: String, job: UUID) {
        guard action == Coordinator.uploadAction || action == UNNotificationDefaultActionIdentifier else { return }
        if let model, model.data.jobs.contains(where: { $0.id == job }) { model.selection = job }
        openMain?(); NSApp.activate(ignoringOtherApps: true)
        guard action == Coordinator.uploadAction, let model else { return }
        Task {
            // Activation completes asynchronously; start once ArrrSync is frontmost, or after two seconds.
            for _ in 0..<20 where !NSApp.isActive { try? await Task.sleep(for: .milliseconds(100)) }
            model.resume(job)
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.applyDockPolicy()
        if !Self.menuBarOnly { NSApp.activate(ignoringOtherApps: true) }
        // SwiftUI turns the app back into a regular Dock app when it shows a window, so reapply the setting.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Self.applyDockPolicy() }
        }
    }
    /// Show or hide the Dock icon (and the app switcher entry) to match the setting.
    static func applyDockPolicy() {
        let policy: NSApplication.ActivationPolicy = menuBarOnly ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        // Leaving the Dock can send the app to the background; keep the window the user just opened in front.
        if policy == .accessory && NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }) {
            DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
        }
    }
    /// Opening ArrrSync again from Finder or the Dock while it runs shows the main window,
    /// which matters when the menu bar icon is hidden behind the notch or other items.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openMain?() }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        if model.active != nil || !model.queue.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Cancel operations and quit ArrrSync?"
            alert.informativeText = "Some files may already have uploaded. Automatic uploads stop when ArrrSync quits."
            alert.addButton(withTitle: "Stay"); alert.addButton(withTitle: "Cancel and Quit")
            if alert.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        model.scheduler?.stop(); model.queue.removeAll()
        if let active = model.active { model.cancel(active.job.id) }
        Task {
            while model.active != nil { try? await Task.sleep(for: .milliseconds(100)) }
            try? await model.flush(); sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
@main struct ArrrSyncApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @State private var model = Coordinator()
    @AppStorage(Delegate.menuBarOnlyKey) private var menuBarOnly = false
    var body: some Scene {
        Window("ArrrSync", id: "main") {
            MainWindow(model: model).onAppear { delegate.model = model }
        }.defaultSize(width: 960, height: 640)
        // In menu bar only mode ArrrSync starts with just its menu bar icon.
        .defaultLaunchBehavior(menuBarOnly ? .suppressed : .presented)
        .commands {
            CommandGroup(replacing: .appInfo) { Button("About ArrrSync") {
                NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "Ship your files.")])
            } }
            HelpCommands()
        }
        Window("Activity — ArrrSync", id: "activity") { Activity(model: model) }
        Window("Log — ArrrSync", id: "log") { LogWindow(model: model) }.defaultSize(width: 820, height: 520)
        Window("ArrrSync Help", id: "help") { HelpWindow() }.defaultSize(width: 900, height: 640)
        Settings { Preferences(model: model) }
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuBarLabel(model: model, delegate: delegate)
        }
    }
}
private struct MenuBarLabel: View {
    let model: Coordinator, delegate: Delegate
    @Environment(\.openWindow) private var open
    @State private var frame = 0
    var body: some View {
        let attention = model.data.history.first?.result == "Attention" || model.data.history.first?.result == "Failed" || !model.problem.isEmpty
        let running = model.active != nil
        Label {
            Text("ArrrSync · " + (running ? model.phase : model.data.paused ? "Paused" : attention ? "Attention" : "Idle"))
        } icon: {
            // While a job runs, the boat rocks on the wave; at rest it sits still.
            if running { Image(nsImage: SailingIcon.frames[frame % SailingIcon.count]) }
            else if model.data.paused { Image(systemName: "pause.circle") }
            else if attention { Image(systemName: "exclamationmark.triangle") }
            else { Image(nsImage: SailingIcon.rest) }
        }
        .task(id: running) {
            frame = 0
            // Reduce Motion keeps the boat still.
            guard running, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: SailingIcon.interval)
                frame = (frame + 1) % SailingIcon.count
            }
        }
        .onAppear {
            delegate.model = model
            delegate.openMain = { open(id: "main") }
        }
    }
}
private struct MenuContent: View {
    let model: Coordinator
    @Environment(\.openWindow) var open
    @Environment(\.openSettings) var settings
    func show(_ id: String) { open(id: id); NSApp.activate(ignoringOtherApps: true) }
    var body: some View {
        Text("ArrrSync — " + model.phase)
        Divider()
        ForEach(model.data.jobs) { job in
            Menu(job.name + " · " + model.status(job)) {
                Button("Preview Changes") { show("main"); model.enqueue(job) }.disabled(job.validation == nil)
                Button("Upload Now…") { show("main"); model.enqueue(job) }.disabled(job.validation == nil)
                Button("Open Job") { model.selection = job.id; show("main") }
            }
        }
        Button("Upload All (Copy Mode)…") { show("main"); model.batchConfirmation = true }.disabled(!model.data.jobs.contains { $0.validation != nil })
        Button(model.data.paused ? "Resume Automatic Uploads" : "Pause Automatic Uploads") { model.pause() }.disabled(!model.ready)
        Divider()
        Button("Show Main Window") { show("main") }; Button("Activity…") { show("activity") }
        Button(model.active != nil ? "View Live Log…" : "View Last Log…") { show("log") }.disabled(model.log == nil)
        Button("Settings…") { settings(); NSApp.activate(ignoringOtherApps: true) }
        Button("ArrrSync Help…") { open.help() }
        Divider(); Button("Quit ArrrSync") { NSApp.terminate(nil) }
    }
}
