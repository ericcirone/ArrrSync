import SwiftUI
import AppKit
import ServiceManagement

/// The topic the Help window shows. Shared so any window, the menu bar or Settings can open a topic.
@MainActor @Observable final class HelpCenter {
    static let shared = HelpCenter()
    var topic: HelpTopic? = .gettingStarted
    var search = ""
}

/// System Settings panes that help pages and settings link to.
enum SystemPane {
    static func open(_ address: String) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }
    static func fullDiskAccess() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") }
    static func localNetwork() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") }
    static func notifications() { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + (Bundle.main.bundleIdentifier ?? "")) }
}

extension OpenWindowAction {
    /// Show the Help window at a topic and bring ArrrSync forward, which matters in menu bar only mode.
    @MainActor func help(_ topic: HelpTopic = .gettingStarted) {
        // Clear any search so the topic is listed in the sidebar.
        HelpCenter.shared.search = ""; HelpCenter.shared.topic = topic
        self(id: "help")
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// The standard round help button, opening a topic.
struct HelpButton: View {
    let topic: HelpTopic
    @Environment(\.openWindow) private var open
    init(_ topic: HelpTopic) { self.topic = topic }
    var body: some View {
        HelpLink { open.help(topic) }.help("Help: " + topic.title)
    }
}

/// A form section title with a help button at the trailing edge.
struct HelpHeader: View {
    let title: String, topic: HelpTopic
    init(_ title: String, _ topic: HelpTopic) { self.title = title; self.topic = topic }
    var body: some View { HStack { Text(title); Spacer(); HelpButton(topic) } }
}

/// Help menu in the main menu bar, shown when ArrrSync has a Dock icon.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var open
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("ArrrSync Help") { open.help() }.keyboardShortcut("?", modifiers: .command)
            Button("Troubleshooting") { open.help(.troubleshooting) }
        }
    }
}

struct HelpWindow: View {
    @Bindable private var center = HelpCenter.shared
    private var search: String { center.search }
    var body: some View {
        NavigationSplitView {
            List(selection: $center.topic) {
                if search.isEmpty {
                    ForEach(HelpTopic.groups, id: \.name) { group in
                        Section(group.name) { ForEach(group.topics) { row($0) } }
                    }
                } else {
                    let matches = HelpTopic.allCases.filter { $0.searchText.localizedCaseInsensitiveContains(search) }
                    if matches.isEmpty { Text("No matching topics").foregroundStyle(.secondary) }
                    ForEach(matches) { row($0) }
                }
            }
            .searchable(text: $center.search, placement: .sidebar, prompt: "Search Help")
            .navigationSplitViewColumnWidth(min: 200, ideal: 225)
        } detail: {
            if let topic = center.topic { HelpPage(topic: topic).id(topic) }
            else { ContentUnavailableView("Choose a topic", systemImage: "questionmark.circle") }
        }
        .frame(minWidth: 720, minHeight: 480)
    }
    private func row(_ topic: HelpTopic) -> some View {
        Label(topic.title, systemImage: topic.symbol).tag(topic)
    }
}

private struct HelpPage: View {
    let topic: HelpTopic
    @Environment(\.openSettings) private var settings
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label(topic.title, systemImage: topic.symbol).font(.largeTitle.bold()).padding(.bottom, 4)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in view(block) }
            }
            .frame(maxWidth: 660, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private func view(_ block: HelpBlock) -> some View {
        switch block {
        case .text(let text):
            prose(text)
        case .heading(let text):
            Text(text).font(.title3.bold()).padding(.top, 10)
        case .steps(let items):
            list(items) { Text("\($0 + 1).").monospacedDigit() }
        case .bullets(let items):
            list(items) { _ in Text("•") }
        case .code(let text):
            HStack(alignment: .top) {
                Text(text).font(.body.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy")
            }
            .padding(10)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        case .note(let text):
            Label { prose(text) } icon: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        case .action(let title, let action):
            Button(title) { perform(action) }
        case .related(let topics):
            VStack(alignment: .leading, spacing: 6) {
                Text("See also").font(.headline)
                ForEach(topics) { other in
                    Button { HelpCenter.shared.topic = other } label: { Label(other.title, systemImage: other.symbol) }
                        .buttonStyle(.link)
                }
            }.padding(.top, 14)
        }
    }
    private func prose(_ text: String) -> some View {
        Text(Self.markdown(text)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    private func list(_ items: [String], marker: @escaping (Int) -> Text) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    marker(index).foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                    prose(item)
                }
            }
        }
    }
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
    private func perform(_ action: HelpAction) {
        switch action {
        case .settings: settings(); NSApp.activate(ignoringOtherApps: true)
        case .fullDiskAccess: SystemPane.fullDiskAccess()
        case .localNetwork: SystemPane.localNetwork()
        case .notifications: SystemPane.notifications()
        case .loginItems: SMAppService.openSystemSettingsLoginItems()
        }
    }
}
