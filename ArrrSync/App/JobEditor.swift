import SwiftUI
import AppKit

struct JobEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var job: Job
    let test: (Job) async throws -> EndpointID
    let save: (Job) throws -> Void
    @State private var feedback = ""
    @State private var checking = false
    @State private var checkTask: Task<Void, Never>?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(job.name.isEmpty ? "New Job" : "Job Settings").font(.title2.bold()).padding()
            Form {
                Section("Local folder") {
                    TextField("Job name", text: $job.name)
                    LabeledContent("Folder") {
                        Text(job.source.isEmpty ? "Choose a folder" : job.source).lineLimit(2)
                        Button("Choose…") { choose() }
                    }
                }
                Section("SSH connection") {
                    TextField("Host or SSH alias", text: $job.host)
                    TextField("Username (optional)", text: $job.user)
                    TextField("Port (optional)", text: $job.port)
                    Picker("SSH agent", selection: $job.agent) { ForEach(Agent.allCases, id: \.self) { Text($0.rawValue) } }
                    if job.agent == .onePassword {
                        Text("Enable Use the SSH Agent in 1Password’s Developer settings. When testing, allow ArrrSync to access data from other apps if macOS asks, then approve the SSH request in 1Password.")
                            .foregroundStyle(.secondary)
                    }
                    if job.agent == .custom { TextField("Agent socket path", text: $job.socket) }
                    TextField("Absolute server directory", text: $job.destination)
                    Text("For a server on your local network, allow ArrrSync to connect if macOS asks. You can review access in System Settings → Privacy & Security → Local Network.")
                        .foregroundStyle(.secondary)
                    Button(checking ? "Testing…" : "Test Connection") {
                        checking = true
                        checkTask = Task {
                            defer { checking = false }
                            do { job.validation = try await test(job); feedback = "Connection verified." }
                            catch { job.validation = nil; job.enabled = false; feedback = error.localizedDescription }
                        }
                    }
                    Text(feedback.isEmpty ? (job.validation == nil ? "Connection requires validation." : "Connection verified.") : feedback)
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }
                Section("Upload options") {
                    Text("Copy adds and updates files. Existing server edits may be overwritten. Files found only on the server are kept.").foregroundStyle(.secondary)
                    Toggle("Preserve permissions", isOn: $job.permissions)
                    Toggle("Use compression", isOn: $job.compression)
                    Toggle("Compare checksums", isOn: $job.checksum)
                    Text("Exclude patterns · one per line")
                    TextEditor(text: $job.excludes).font(.body.monospaced()).frame(minHeight: 55)
                }
                Section("Automatic uploads") {
                    Picker("Schedule", selection: $job.schedule) { ForEach(Schedule.allCases, id: \.self) { Text($0.rawValue) } }
                    if job.schedule == .interval { Stepper("Every \(job.minutes) minutes", value: $job.minutes, in: 1...10080) }
                    Toggle("Enable automatic uploads", isOn: $job.enabled).disabled(job.schedule == .manual || job.validation == nil)
                }
            }.formStyle(.grouped).disabled(checking)
            Divider()
            HStack {
                Text(job.validation == nil ? "Unverified jobs save as drafts." : "Copy mode").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { checkTask?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { if job.validation == nil || job.schedule == .manual { job.enabled = false }; try save(job); dismiss() }
                    catch { feedback = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(checking || job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
        }.frame(width: 540, height: 640)
        .onChange(of: [job.source, job.host, job.user, job.port, job.destination, job.agent.rawValue, job.socket]) {
            job.validation = nil; job.enabled = false; feedback = ""
        }.onDisappear { checkTask?.cancel() }
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { let path = try FolderID.physicalPath(url.path); job.folder = try FolderID.read(path); job.source = path; job.validation = nil; job.enabled = false }
        catch { feedback = error.localizedDescription }
    }
}
