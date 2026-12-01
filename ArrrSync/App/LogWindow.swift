import SwiftUI
import AppKit

/// Live output of the running (or most recent) operation: ArrrSync's steps, the rsync command,
/// every itemized change, periodic progress, rsync's summary and anything it writes to stderr.
struct LogWindow: View {
    let model: Coordinator
    @State private var follow = true
    @State private var showProgress = true
    var body: some View {
        if let log = model.log {
            let running = log.finished == nil
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(log.name).font(.title2.bold())
                        HStack(spacing: 6) {
                            if running { ProgressView().controlSize(.small) }
                            Text(log.operation + " · " + (running ? model.phase : log.result)).lineLimit(1)
                            if running { Text(log.started, style: .timer).monospacedDigit() }
                        }.foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Progress", isOn: $showProgress).help("Show rsync’s progress lines (one every 2 seconds)")
                    Toggle("Follow", isOn: $follow).help("Keep the newest output in view")
                    Button("Copy", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(log.text, forType: .string)
                    }
                    if running { Button("Cancel") { model.cancel(log.job) } }
                }.toggleStyle(.checkbox).padding()
                Divider()
                ScrollViewReader { proxy in
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            if log.trimmed > 0 {
                                Text("\(log.trimmed) earlier lines not shown").foregroundStyle(.secondary)
                            }
                            ForEach(log.lines.filter { showProgress || $0.kind != .progress }) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(line.time, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
                                        .foregroundStyle(.tertiary)
                                    Text(line.text).foregroundStyle(color(line.kind)).fontWeight(line.kind == .status ? .semibold : .regular)
                                }.id(line.id)
                            }
                        }.font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: log.lines.last?.id) { _, last in
                        guard follow, let last else { return }
                        proxy.scrollTo(last, anchor: .bottomLeading)
                    }
                    .onAppear { if let last = log.lines.last?.id { proxy.scrollTo(last, anchor: .bottomLeading) } }
                }
            }.frame(minWidth: 620, minHeight: 360)
        } else {
            ContentUnavailableView("No log yet", systemImage: "text.alignleft", description: Text("Preview or upload a job to see its rsync output here."))
                .frame(minWidth: 620, minHeight: 360)
        }
    }
    private func color(_ kind: LogBuffer.Kind) -> Color {
        switch kind {
        case .status: .primary
        case .command: .blue
        case .output: .primary
        case .progress: .secondary
        case .warning: .orange
        }
    }
}
