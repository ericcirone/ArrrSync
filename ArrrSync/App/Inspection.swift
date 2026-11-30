import SwiftUI

struct PreviewSheet: View {
    let plan: Preview, model: Coordinator
    @Environment(\.dismiss) var dismiss
    @State private var search = ""
    @State private var filter: Action?
    @State private var page = 0
    @State private var filtered: [Change] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Preview — " + plan.job.name).font(.title2.bold())
            Text(plan.job.source + " → " + plan.job.address).font(.callout.monospaced()).textSelection(.enabled)
            Text(plan.count == 0 ? "Nothing needs updating." : "\(plan.count) planned changes · Logical file size \(ByteCountFormatter.string(fromByteCount: plan.bytes, countStyle: .file))")
            HStack {
                TextField("Search paths", text: $search)
                Picker("Action", selection: $filter) {
                    Text("All actions").tag(Action?.none)
                    ForEach(Action.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }.fixedSize()
            }
            List(Array(filtered.dropFirst(page * 150).prefix(150))) { row in
                HStack { Text(row.action.rawValue).frame(width: 65, alignment: .leading); Text(row.path).lineLimit(2).textSelection(.enabled); Spacer()
                    if row.bytes > 0 { Text(ByteCountFormatter.string(fromByteCount: row.bytes, countStyle: .file)).foregroundStyle(.secondary) }
                }
            }.listStyle(.bordered)
            if filtered.count > 150 {
                HStack {
                    Button("Previous") { page -= 1 }.disabled(page == 0)
                    Text("Page \(page + 1) of \((filtered.count + 149) / 150)")
                    Button("Next") { page += 1 }.disabled((page+1) * 150 >= filtered.count)
                }
            }
            Text("Copy keeps server-only files. Updates may overwrite server edits. The plan is checked again before upload.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Refresh") { dismiss(); model.enqueue(plan.job) }
                Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if plan.count > 0 { Button("Upload \(plan.count) changes") { dismiss(); model.enqueue(plan.job, .approved(plan)) }.keyboardShortcut(.defaultAction) }
            }
        }.padding(22).frame(minWidth: 620, minHeight: 460)
        .task(id: [search,filter?.rawValue ?? ""]) {
            let term = search, kind = filter, rows = plan.rows
            let result = await Task.detached { rows.filter { (kind == nil || $0.action == kind) && (term.isEmpty || $0.path.localizedCaseInsensitiveContains(term)) } }.value
            if !Task.isCancelled { page = 0; filtered = result }
        }
    }
}

struct Activity: View {
    let model: Coordinator
    @State private var job: UUID?
    @State private var result = ""
    @State private var selection: UUID?
    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Captain’s Log").font(.title2.bold())
                Spacer()
                Picker("Job", selection: $job) {
                    Text("All jobs").tag(UUID?.none)
                    ForEach(model.data.jobs) { Text($0.name).tag(Optional($0.id)) }
                }
                Picker("Result", selection: $result) {
                    Text("All results").tag("")
                    ForEach(Set(model.data.history.map(\.result)).sorted(),id: \.self) { Text($0) }
                }
            }.padding()
            List(selection: $selection) {
                ForEach(model.data.history.filter { (job == nil || job == $0.job) && (result.isEmpty || result == $0.result) }) { run in
                    HStack { Text(run.start.formatted()); Text(run.name).bold(); Text(run.operation); Spacer(); Text(run.result) }.tag(run.id)
                }
            }.overlay { if model.data.history.isEmpty { ContentUnavailableView("No activity yet", systemImage: "clock") } }
            if let run = model.data.history.first(where: { $0.id == selection }) {
                let details = [run.name + " · " + run.operation, run.result, run.detail,
                               run.count.map { "\($0) changes" }, run.exit.map { "Exit status \($0)" },
                               run.end.map { "Duration \(Int($0.timeIntervalSince(run.start))) seconds" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
                HStack { Text(details).textSelection(.enabled); Spacer(); Button("Copy Diagnostics") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(details, forType: .string)
                } }.padding()
            }
        }.frame(minWidth: 620, minHeight: 360)
    }
}
