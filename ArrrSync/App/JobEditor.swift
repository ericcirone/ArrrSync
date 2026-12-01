import SwiftUI
import AppKit

struct JobEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.openWindow) private var openWindow
    @State var job: Job
    let test: (Job) async throws -> EndpointID
    let scanHostKey: (Job) async throws -> HostKey
    let trust: (HostKey) async throws -> Void
    let save: (Job) throws -> Void
    @State private var feedback = ""
    @State private var recovery: Recovery?
    @State private var hostKey: HostKey?
    @State private var checking = false
    @State private var checkTask: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(job.name.isEmpty ? "New Job" : "Job Settings").font(.title2.bold()).padding()
            Form {
                Section {
                    TextField("Job name", text: $job.name)
                    LabeledContent("Folder") {
                        Text(job.source.isEmpty ? "Choose a folder" : job.source).lineLimit(2)
                        Button("Choose…") { choose() }
                    }
                } header: { HelpHeader("Local folder", .gettingStarted) }
                Section {
                    TextField("Host or SSH alias", text: $job.host)
                    TextField("Username (optional)", text: $job.user)
                    TextField("Port (optional)", text: $job.port)
                    Picker("SSH agent", selection: $job.agent) { ForEach(Agent.allCases, id: \.self) { Text($0.rawValue) } }
                    if job.agent == .onePassword {
                        HStack(alignment: .top) {
                            Text("Enable Use the SSH Agent in 1Password’s Developer settings. When testing, allow ArrrSync to access data from other apps if macOS asks, then approve the SSH request in 1Password.")
                                .foregroundStyle(.secondary)
                            Spacer()
                            HelpButton(.onePassword)
                        }
                        if job.schedule != .manual {
                            Text("1Password asks again after it locks. Automatic uploads then wait, and ArrrSync sends a notification with Upload Now if notifications are on. For fewer prompts, adjust 1Password’s auto-lock and SSH key approval settings.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if job.agent == .custom { TextField("Agent socket path", text: $job.socket) }
                    TextField("Absolute server directory", text: $job.destination)
                    Text("For a server on your local network, allow ArrrSync to connect if macOS asks. You can review access in System Settings → Privacy & Security → Local Network.")
                        .foregroundStyle(.secondary)
                    Button(checking ? "Testing…" : "Test Connection") { runTest() }
                    Text(feedback.isEmpty ? (job.validation == nil ? "Connection requires validation." : "Connection verified.") : feedback)
                        .foregroundStyle(.secondary).textSelection(.enabled)
                    if recovery == .trustHost {
                        HStack { Button("Review Server Key…") { reviewHostKey() }; Spacer(); HelpButton(.hostKeys) }
                    } else if recovery == .privacySettings {
                        HStack { Button("Open Privacy Settings") { Self.openPrivacySettings() }; Spacer(); HelpButton(.permissions) }
                    } else if !feedback.isEmpty && job.validation == nil {
                        HStack { Spacer(); Button("Troubleshooting…") { openWindow.help(.troubleshooting) }.buttonStyle(.link) }
                    }
                } header: { HelpHeader("SSH connection", .connection) }
                Section {
                    Text("Copy adds and updates files. Existing server edits may be overwritten. Files found only on the server are kept.").foregroundStyle(.secondary)
                    Toggle("Preserve permissions", isOn: $job.permissions)
                    Toggle("Use compression", isOn: $job.compression)
                    Toggle("Compare checksums", isOn: $job.checksum)
                    Picker("Symlinks", selection: $job.symlinks) { ForEach(Symlinks.allCases, id: \.self) { Text($0.rawValue) } }
                    Text(job.symlinks.explanation).foregroundStyle(.secondary)
                    HStack {
                        Text("Exclude patterns · one per line, # for comments")
                        Spacer()
                        Button("Add Recommended") { job.excludes = Job.addingRecommended(to: job.excludes) }
                            .disabled(Job.addingRecommended(to: job.excludes) == job.excludes)
                            .help("Skip macOS and Windows metadata, unfinished downloads, lock files and node_modules folders.")
                    }
                    TextEditor(text: $job.excludes).font(.body.monospaced()).frame(minHeight: 55)
                } header: { HelpHeader("Upload options", .whatUploads) }
                Section {
                    Picker("Schedule", selection: $job.schedule) { ForEach(Schedule.allCases, id: \.self) { Text($0.rawValue) } }
                    if job.schedule == .interval { Stepper("Every \(job.minutes) minutes", value: $job.minutes, in: 1...10080) }
                    Toggle("Enable automatic uploads", isOn: $job.enabled).disabled(job.schedule == .manual || job.validation == nil)
                } header: { HelpHeader("Automatic uploads", .automation) }
            }.formStyle(.grouped).disabled(checking)
            Divider()
            HStack {
                Text(job.validation == nil ? "Unverified jobs save as drafts." : "Copy mode").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { checkTask?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { if job.validation == nil || job.schedule == .manual { job.enabled = false }; try save(job); dismiss() }
                    catch { show(error) }
                }.keyboardShortcut(.defaultAction).disabled(checking || job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
        }.frame(width: 540, height: 640)
        .alert("Trust this server?", isPresented: Binding(get: { hostKey != nil }, set: { if !$0 { hostKey = nil } }), presenting: hostKey) { key in
            Button("Trust and Test Again") { trustAndTest(key) }
            Button("Cancel", role: .cancel) { hostKey = nil }
        } message: { key in
            Text("\(job.host) presented this host key:\n\n\(key.fingerprints.joined(separator: "\n"))\n\nTrust it only if it matches the fingerprint shown by your server or hosting provider. ArrrSync saves it in its own list of trusted servers and doesn’t change your ~/.ssh/known_hosts.")
        }
        .onChange(of: [job.source, job.host, job.user, job.port, job.destination, job.agent.rawValue, job.socket]) {
            job.validation = nil; job.enabled = false; feedback = ""; recovery = nil
        }.onDisappear { checkTask?.cancel() }
    }
    private func show(_ error: Error) {
        feedback = error.localizedDescription
        recovery = (error as? Problem)?.recovery
    }
    private func runTest() {
        checking = true; recovery = nil
        checkTask = Task {
            defer { checking = false }
            do { job.validation = try await test(job); feedback = "Connection verified." }
            catch is CancellationError { feedback = "" }
            catch { job.validation = nil; job.enabled = false; show(error) }
        }
    }
    private func reviewHostKey() {
        checking = true
        checkTask = Task {
            defer { checking = false }
            do { hostKey = try await scanHostKey(job) }
            catch is CancellationError {}
            catch { show(error) }
        }
    }
    private func trustAndTest(_ key: HostKey) {
        hostKey = nil
        Task {
            do { try await trust(key); runTest() }
            catch { show(error) }
        }
    }
    static func openPrivacySettings() {
        // Full Disk Access can only be granted by the user; this opens the right pane.
        SystemPane.fullDiskAccess()
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let path = try FolderID.physicalPath(url.path); job.folder = try FolderID.read(path); job.source = path; job.validation = nil; job.enabled = false }
        catch { show(error) }
    }
}
