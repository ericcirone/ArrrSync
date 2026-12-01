import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    weak var model: Coordinator?
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true) }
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
    var body: some Scene {
        Window("ArrrSync", id: "main") {
            MainWindow(model: model).onAppear { delegate.model = model }
        }.defaultSize(width: 960, height: 640)
        .commands { CommandGroup(replacing: .appInfo) { Button("About ArrrSync") {
            NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "Ship your files.")])
        } } }
        Window("Activity — ArrrSync", id: "activity") { Activity(model: model) }
        Window("Log — ArrrSync", id: "log") { LogWindow(model: model) }.defaultSize(width: 820, height: 520)
        Settings { Preferences(model: model) }
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            let attention = model.data.history.first?.result == "Attention" || model.data.history.first?.result == "Failed" || !model.problem.isEmpty
            Label("ArrrSync · " + (model.active != nil ? model.phase : model.data.paused ? "Paused" : attention ? "Attention" : "Idle"), systemImage: model.active != nil ? "arrow.triangle.2.circlepath" : model.data.paused ? "pause.circle" : attention ? "exclamationmark.triangle" : "sailboat")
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
        Button("Open ArrrSync") { show("main") }; Button("Activity…") { show("activity") }
        Button(model.active != nil ? "View Live Log…" : "View Last Log…") { show("log") }.disabled(model.log == nil)
        Button("Settings…") { settings(); NSApp.activate(ignoringOtherApps: true) }
        Divider(); Button("Quit ArrrSync") { NSApp.terminate(nil) }
    }
}
