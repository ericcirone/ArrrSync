import SwiftUI
import ServiceManagement
import UserNotifications

struct Preferences: View {
    @Bindable var model: Coordinator
    @State private var login = SMAppService.mainApp.status
    @State private var message = ""
    @State private var clear = false
    @AppStorage(Delegate.menuBarOnlyKey) private var menuBarOnly = false
    @Environment(\.openWindow) private var open
    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: { on in
                    Task { do { if on { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() } }
                        catch { message = error.localizedDescription }; login = SMAppService.mainApp.status }
                }))
                if login == .requiresApproval { Button("Approve in Login Items…") { SMAppService.openSystemSettingsLoginItems() } }
                Toggle("Show in menu bar only", isOn: $menuBarOnly)
                    .onChange(of: menuBarOnly) { Delegate.applyDockPolicy() }
                Text("Hides ArrrSync from the Dock and the app switcher. ArrrSync starts with only its menu bar icon; choose Show Main Window there to open it.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Notify on upload failures", isOn: Binding(get: { model.data.notifications }, set: { on in
                    Task { do { model.data.notifications = on ? try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) : false
                        if on && !model.data.notifications { message = "Enable notifications for ArrrSync in System Settings." }; model.persist()
                    } catch { message = error.localizedDescription } }
                }))
                Text("ArrrSync also notifies you when an automatic upload waits for 1Password or another SSH agent to be approved. To keep these on screen until you dismiss them, set ArrrSync’s notification style to Alerts.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack { Button("Notification Settings…") { SystemPane.notifications() }; Spacer(); HelpButton(.notifications) }
                Stepper("Keep activity for \(model.data.retention) days", value: $model.data.retention, in: 1...365).onChange(of: model.data.retention) { model.persist() }
                Button("Clear Activity History…") { clear = true }.disabled(model.active != nil || model.data.history.isEmpty)
            } header: { HelpHeader("General", .automation) }
            Section {
                Text(model.discovery.isEmpty ? "Checking installed engines…" : model.discovery).textSelection(.enabled)
                HStack {
                    Button("Select Executable…") {
                        let panel = NSOpenPanel(); panel.canChooseDirectories = false
                        if panel.runModal() == .OK, let url = panel.url { model.setEngine(url.path) }
                    }
                    Button("Use Automatic Discovery") { model.setEngine("") }.disabled(model.data.engine.isEmpty)
                    Button("Rescan") { Task { await model.rescan() } }
                }.disabled(model.active != nil)
                Text("Changing the executable requires testing each job again.").font(.caption).foregroundStyle(.secondary)
            } header: { HelpHeader("rsync engine", .rsync) }
            Section {
                Picker("Agent for new jobs", selection: $model.data.defaultAgent) { ForEach(Agent.allCases, id: \.self) { Text($0.rawValue) } }
                    .onChange(of: model.data.defaultAgent) { model.persist() }
                Picker("Automatic uploads wait", selection: Binding(get: { model.data.automaticWait }, set: { model.data.automaticWait = $0; model.persist() })) {
                    ForEach(Library.waitChoices, id: \.self) { Text($0 < 60 ? "\($0) seconds" : $0 == 60 ? "1 minute" : "\($0 / 60) minutes") }
                }
                Text("How long an automatic upload waits for the server and the SSH agent. If 1Password is locked, the approval notification arrives after this time. Manual uploads always wait 45 seconds, which leaves time to approve.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Enable the SSH agent in 1Password’s Developer settings. Choose 1Password in the job, or use an IdentityAgent entry in your SSH config. Verify the server fingerprint before enrolling a new host in Terminal.").foregroundStyle(.secondary)
            } header: { HelpHeader("SSH", .connection) }
            Section("Help") {
                HStack { Button("ArrrSync Help…") { open.help() }; Button("Troubleshooting…") { open.help(.troubleshooting) } }
                Text("Step-by-step setup for rsync, SSH keys, server host keys, 1Password, server folders and automatic uploads, and what each message means.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !message.isEmpty { Text(message).textSelection(.enabled) }
        }.formStyle(.grouped).frame(width: 530, height: 570).disabled(!model.ready)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login = SMAppService.mainApp.status }
        .confirmationDialog("Clear all activity history?", isPresented: $clear) {
            Button("Clear History", role: .destructive) { model.data.history.removeAll(); model.persist() }
        }
    }
}
