import SwiftUI

struct MainWindow: View {
    @Bindable var model: Coordinator
    @Environment(\.openWindow) private var open
    @Environment(\.openSettings) private var settings
    var body: some View {
        NavigationSplitView {
            List(selection: $model.selection) {
                Section("Voyages · Jobs") {
                    ForEach(model.data.jobs) { job in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(job.name, systemImage: "folder")
                            Text(model.status(job)).font(.caption).foregroundStyle(.secondary)
                        }.tag(job.id).contextMenu {
                            Button("Preview Changes") { model.enqueue(job) }.disabled(job.validation == nil)
                            Button("Upload Now…") { model.enqueue(job) }.disabled(job.validation == nil)
                            Divider()
                            Button("Edit…") { model.editor = job }.disabled(model.active?.job.id == job.id)
                            Button("Duplicate") { model.duplicate(job) }
                            Button("Delete…", role: .destructive) { model.deleting = job }.disabled(model.active?.job.id == job.id)
                        }
                    }
                }
            }.navigationSplitViewColumnWidth(min: 180, ideal: 215)
            .safeAreaInset(edge: .bottom) {
                HStack { Text(model.data.paused ? "Automation paused" : "Automation available"); Spacer() }
                    .font(.caption).foregroundStyle(.secondary).padding()
            }
        } detail: {
            VStack(spacing: 0) {
                if !model.engineAvailable && !model.discovery.isEmpty {
                    HStack { Label(model.discovery, systemImage: "exclamationmark.triangle"); Spacer(); Button("Settings…") { settings() } }.padding()
                    Divider()
                }
                if let job = model.job { JobDetail(model: model, job: job) }
                else {
                    Spacer()
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 110,height: 110).accessibilityHidden(true)
                    Text("Ship your files.").font(.system(size: 32, weight: .semibold)).padding(.top, 10)
                    Text("Keep a local folder up to date on your server.").foregroundStyle(.secondary).padding(.top, 3)
                    Text("Uploads can overwrite existing server files.").font(.callout).foregroundStyle(.secondary).padding(.top, 3)
                    Button("New Job…") { newJob() }.buttonStyle(.borderedProminent).controlSize(.large).padding()
                    Button("Getting Started Guide") { open.help(.gettingStarted) }.buttonStyle(.link)
                    Spacer()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            Button("New Job", systemImage: "plus") { newJob() }.keyboardShortcut("n").disabled(!model.ready)
            Button("Activity", systemImage: "clock.arrow.circlepath") { open(id: "activity") }
            Button("Settings", systemImage: "gearshape") { settings() }
            Button("Help", systemImage: "questionmark.circle") { open.help() }
        }
        .frame(minWidth: 780, minHeight: 480)
        .sheet(item: $model.editor) { job in JobEditor(job: job, test: model.test, scanHostKey: model.scanHostKey, trust: model.trust, save: model.save) }
        .sheet(item: Binding(get: { model.editor == nil ? model.previews.first : nil }, set: { value in if value == nil && !model.previews.isEmpty { model.previews.removeFirst() } })) { plan in
            PreviewSheet(plan: plan, model: model)
        }
        .confirmationDialog("Delete “\(model.deleting?.name ?? "")”?", isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } }), presenting: model.deleting) { job in
            Button("Delete Job and History", role: .destructive) { model.remove(job) }
        } message: { _ in Text("Only this job’s configuration and activity history will be removed. Local and server files are kept.") }
        .alert("ArrrSync needs attention", isPresented: Binding(get: { !model.problem.isEmpty }, set: { if !$0 { model.problem = "" } })) { Button("OK") {} } message: { Text(model.problem) }
        .confirmationDialog("Review uploads to these destinations?", isPresented: $model.batchConfirmation) {
            Button("Preview All") { for job in model.data.jobs where job.validation != nil { model.enqueue(job) } }
        } message: { Text(model.data.jobs.filter { $0.validation != nil }.map(\.address).joined(separator: "\n") + "\nEach upload requires approval. Existing server files may be overwritten.") }
    }
    func newJob() { guard model.ready else { return }; model.editor = Job(agent: model.data.defaultAgent, excludes: Job.addingRecommended(to: "")) }
}

private struct JobDetail: View {
    let model: Coordinator, job: Job
    @Environment(\.openWindow) var open
    var active: Bool { model.active?.job.id == job.id }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(job.name).font(.largeTitle.bold())
                    Spacer()
                    Button("Edit Job…") { model.editor = job }.disabled(active)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        endpoint("Local folder", job.source, "folder")
                        Divider().overlay(alignment: .leading) { Image(systemName: "arrow.down.circle.fill").symbolRenderingMode(.hierarchical).background(.background) }
                        endpoint("Server directory · Upload only", job.address, "externaldrive.connected.to.line.below")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                HStack {
                    VStack(alignment: .leading) {
                        Text("Automation").font(.headline)
                        Text(job.enabled ? "\(job.schedule.rawValue) · \(model.data.paused ? "Paused" : "Enabled")" : "Manual uploads").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(job.patterns.count) exclude rules · Symlinks: \(job.symlinks.rawValue)").foregroundStyle(.secondary)
                }
                if active || model.queue.contains(where: { $0.job.id == job.id }) {
                    HStack {
                        ProgressView().controlSize(.small); Text(model.status(job)).lineLimit(2)
                        if active, let start = model.started { Text(start, style: .timer).monospacedDigit() }
                        Spacer()
                        if active { Button("View Log") { open(id: "log") } }
                        Button("Cancel") { model.cancel(job.id) }
                    }
                } else {
                    HStack {
                        Group {
                            Button("Preview Changes") { model.enqueue(job) }
                            Button("Upload Now…") { model.enqueue(job) }.buttonStyle(.borderedProminent)
                        }.disabled(job.validation == nil || !model.ready)
                        if model.log?.job == job.id { Spacer(); Button("View Last Log") { open(id: "log") } }
                    }
                }
                if job.validation == nil { Label("Test the connection in Edit Job to enable uploads.", systemImage: "info.circle").foregroundStyle(.secondary) }
                if let last = model.data.history.first(where: { $0.job == job.id }), ["Failed", "Attention", "Warning", "Interrupted"].contains(last.result), !active {
                    Button("What does this mean?") { open.help(.troubleshooting) }.buttonStyle(.link)
                }
                Divider()
                HStack { Text("Captain’s Log").font(.title3.bold()); Spacer(); Button("All Activity") { open(id: "activity") } }
                let recent = model.data.history.filter { $0.job == job.id }.prefix(4)
                if recent.isEmpty { Text("No activity yet.").foregroundStyle(.secondary) }
                ForEach(recent) { run in
                    VStack(alignment: .leading) {
                        HStack { Text(run.operation); Spacer(); Text(run.result).bold(); Text(run.start, format: .dateTime.hour().minute()).foregroundStyle(.secondary) }
                        if !run.detail.isEmpty { Text(run.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                    }
                }
            }.padding(28)
        }
    }
    func endpoint(_ label: String, _ path: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                Text(path.isEmpty ? "Choose a folder" : path).font(.body.monospaced()).textSelection(.enabled)
            }
        }
    }
}
