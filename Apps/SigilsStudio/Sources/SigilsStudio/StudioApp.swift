import AppKit
@preconcurrency import CodeEditorView
import Combine
import SwiftUI
import StudioCore

@main
struct StudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @StateObject private var workspace = WorkspaceModel()

    var body: some Scene {
        Window("Sigils Studio", id: "studio") {
            WorkspaceView(workspace: workspace)
                .onAppear { appDelegate.workspace = workspace }
                .onOpenURL(perform: workspace.openFromFinder)
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Project...") { workspace.chooseProject() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    if let document = workspace.activeDocument { workspace.save(document) }
                }
                .keyboardShortcut("s")
                .disabled(workspace.activeDocument == nil)
                Button("Close Document") {
                    if let document = workspace.activeDocument { workspace.close(document) }
                }
                .keyboardShortcut("w")
                .disabled(workspace.activeDocument == nil)
            }
            CommandMenu("Run") {
                Button("Run Active File") { workspace.runActive() }
                    .keyboardShortcut("r")
                    .disabled(!workspace.canRun)
            }
            CommandMenu("Debug") {
                Button("Start Debugging") { workspace.startDebug() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(!workspace.canStartDebug)
                Button("Continue") { workspace.continueDebug() }
                    .disabled(!workspace.canStepDebug)
                Button("Step") { workspace.stepDebug() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                    .disabled(!workspace.canStepDebug)
                Button("Step Into") { workspace.stepIntoDebug() }
                    .disabled(!workspace.canStepIntoDebug)
                Button("Step Out") { workspace.stepOutDebug() }
                    .disabled(!workspace.canStepOutDebug)
                Button("Run to Cursor") { workspace.runDebugToCursor() }
                    .disabled(!workspace.canStepDebug)
                Button("Stop") { workspace.stopDebug() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!workspace.canStopDebug)
            }
        }
    }
}

@MainActor
final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    var workspace: WorkspaceModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        workspace?.resolveUnsavedDocuments() == false ? .terminateCancel : .terminateNow
    }
}

struct WorkspaceView: View {
    @ObservedObject var workspace: WorkspaceModel
    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        HSplitView {
            navigator
                .frame(minWidth: 180, idealWidth: 240, maxWidth: 400)
            VStack(spacing: 0) {
                tabs
                Divider()
                VSplitView {
                    editor
                        .frame(minHeight: 180, maxHeight: .infinity)
                        .layoutPriority(1)
                    ConsoleView(workspace: workspace)
                        .frame(minHeight: 150, idealHeight: 180)
                }
                Divider()
                footer
            }
            .frame(minWidth: 400)
            RuntimeInspector(workspace: workspace)
                .frame(minWidth: 180, idealWidth: 260, maxWidth: 400)
        }
        .frame(minWidth: 720, minHeight: 480)
        .onReceive(refreshTimer) { _ in workspace.refresh() }
    }

    private var editor: some View {
        Group {
            if workspace.documents.isEmpty {
                ContentUnavailableView(
                    workspace.root == nil ? "Open a Project" : "Select a File",
                    systemImage: workspace.root == nil ? "folder" : "doc.text",
                    description: Text(workspace.root == nil
                        ? "Choose a project folder to get started."
                        : "Select a file in the project navigator.")
                )
            } else {
                ZStack {
                    ForEach(workspace.documents) { document in
                        DocumentEditor(document: document)
                            .opacity(workspace.activeID == document.id ? 1 : 0)
                            .allowsHitTesting(workspace.activeID == document.id)
                            .accessibilityHidden(workspace.activeID != document.id)
                    }
                }
            }
        }
    }

    private var navigator: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(workspace.root?.lastPathComponent ?? "Project")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if workspace.isIndexing {
                    ProgressView().controlSize(.mini)
                }
                Button(action: workspace.chooseProject) {
                    Image(systemName: "folder.badge.plus")
                }
                .accessibilityLabel("Open Project")
                .help("Open Project")
            }
            .padding(12)
            Divider()
            List {
                OutlineGroup(workspace.entries, children: \.children) { entry in
                    if entry.children != nil {
                        Label(entry.url.lastPathComponent, systemImage: "folder")
                    } else {
                        Button {
                            workspace.open(entry.url)
                        } label: {
                            Label(entry.url.lastPathComponent, systemImage: "doc.text")
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(workspace.documents) { document in
                    DocumentTab(
                        document: document,
                        active: document.id == workspace.activeID,
                        select: { workspace.activeID = document.id },
                        close: { workspace.close(document) }
                    )
                }
                Spacer(minLength: 0)
                if workspace.isRunning {
                    ProgressView().controlSize(.small).padding(.horizontal, 8)
                }
                Button(action: workspace.runActive) {
                    Label("Run", systemImage: "play.fill")
                }
                .accessibilityLabel("Run Active File")
                .disabled(!workspace.canRun)
                .padding(.horizontal, 8)
                if workspace.debugSnapshot != nil || workspace.isDebugRunning {
                    Button(action: workspace.continueDebug) {
                        Label("Continue", systemImage: "forward.fill")
                    }
                    .accessibilityLabel("Continue Debugging")
                    .disabled(!workspace.canStepDebug)
                    Button(action: workspace.stepDebug) {
                        Label("Step", systemImage: "arrow.turn.down.right")
                    }
                    .accessibilityLabel("Step Over")
                    .disabled(!workspace.canStepDebug)
                    Button(action: workspace.stepIntoDebug) {
                        Label("Into", systemImage: "arrow.down.to.line")
                    }
                    .accessibilityLabel("Step Into")
                    .disabled(!workspace.canStepIntoDebug)
                    Button(action: workspace.stepOutDebug) {
                        Label("Out", systemImage: "arrow.up.to.line")
                    }
                    .accessibilityLabel("Step Out")
                    .disabled(!workspace.canStepOutDebug)
                    Button(action: workspace.runDebugToCursor) {
                        Label("To Cursor", systemImage: "arrow.right.to.line")
                    }
                    .accessibilityLabel("Run to Cursor")
                    .disabled(!workspace.canStepDebug)
                    Button(action: workspace.stopDebug) {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .accessibilityLabel("Stop Debugging")
                    .disabled(!workspace.canStopDebug)
                    .help("Stop debugging")
                } else {
                    Button(action: workspace.startDebug) {
                        Label("Debug", systemImage: "ant.fill")
                    }
                    .accessibilityLabel("Start Debugging")
                    .disabled(!workspace.canStartDebug)
                    .padding(.trailing, 8)
                }
            }
        }
        .frame(height: 36)
    }

    private struct ConsoleView: View {
        @ObservedObject var workspace: WorkspaceModel

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Picker("Console", selection: $workspace.consoleMode) {
                        ForEach(ConsoleMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                    Spacer()
                    if workspace.consoleMode == .console {
                        Button("Reset to Run", action: workspace.resetConsole)
                            .disabled(
                                workspace.lastRun == nil || workspace.debugURL != nil ||
                                workspace.isConsoleRunning || workspace.isRunning
                            )
                    }
                    Button("Clear", action: workspace.clearConsole)
                }
                .padding(8)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            if workspace.consoleMode == .run {
                                if workspace.isRunning || workspace.isDebugRunning {
                                    Text(workspace.isDebugRunning ? "Stepping..." : "Running...")
                                        .foregroundStyle(.secondary)
                                } else if let run = workspace.debugSnapshot?.result ?? workspace.lastRun?.result,
                                          !workspace.runOutputCleared {
                                    if !run.output.isEmpty { Text(run.output) }
                                    if !run.notices.isEmpty {
                                        Text(run.notices).foregroundStyle(.secondary)
                                    }
                                    if let diagnostic = run.diagnostic {
                                        Text(diagnostic).foregroundStyle(.red)
                                    }
                                }
                            } else {
                                Text(workspace.consoleTranscript)
                                if workspace.isConsoleRunning {
                                    Text("Running...")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Color.clear.frame(height: 1).id("console-end")
                        }
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    }
                    .onChange(of: workspace.consoleTranscript) { _, _ in
                        proxy.scrollTo("console-end", anchor: .bottom)
                    }
                    .onChange(of: workspace.isRunning) { _, _ in
                        proxy.scrollTo("console-end", anchor: .bottom)
                    }
                }
                if workspace.consoleMode == .console {
                    Divider()
                    HStack(alignment: .bottom) {
                        TextEditor(text: $workspace.consoleInput)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 40, maxHeight: 80)
                                .disabled(
                                    workspace.lastRun == nil || workspace.debugURL != nil ||
                                    workspace.isConsoleRunning || workspace.isRunning
                                )
                        Button("Send", action: workspace.submitConsole)
                            .keyboardShortcut(.return, modifiers: .command)
                            .disabled(
                                workspace.lastRun == nil || workspace.debugURL != nil ||
                                workspace.isConsoleRunning || workspace.isRunning
                            )
                    }
                    .padding(8)
                }
            }
        }
    }

    private enum InspectorMode: String, CaseIterable {
        case stack = "Stack"
        case bindings = "Bindings"
        case types = "Types"
        case symbols = "Symbols"
    }

    private struct RuntimeInspector: View {
        @ObservedObject var workspace: WorkspaceModel
        @State private var mode: InspectorMode = .stack

        private var result: ScriptRun? {
            if workspace.debugSnapshot != nil { return workspace.debugSnapshot?.result }
            return workspace.consoleMode == .console
                ? workspace.consoleResult
                : workspace.lastRun?.result
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Picker("Inspector", selection: $mode) {
                    ForEach(InspectorMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(12)
                if let debugURL = workspace.debugURL {
                    let sourceURL = workspace.debugSnapshot?.sourceURL ?? debugURL
                    let state = if workspace.debugIsStale {
                        "\(debugURL.lastPathComponent) · edited since debug"
                    } else if workspace.debugSnapshot?.isFinished == true {
                        "\(debugURL.lastPathComponent) · finished"
                    } else if !workspace.canStopDebug {
                        "\(debugURL.lastPathComponent) · stopped"
                    } else if let line = workspace.debugSnapshot?.nextLine {
                        "\(sourceURL.lastPathComponent) · paused at line \(line)"
                    } else {
                        "\(sourceURL.lastPathComponent) · starting"
                    }
                    Text(state)
                        .font(.caption)
                        .foregroundStyle(workspace.debugIsStale ? Color.orange : Color.secondary)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .help(sourceURL.path)
                    if let callStack = workspace.debugSnapshot?.callStack, !callStack.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(callStack.reversed().enumerated()), id: \.offset) { _, name in
                                Text("  \(name)")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                    }
                } else if workspace.consoleMode == .run, let run = workspace.lastRun {
                    if let document = workspace.documents.first(where: { $0.id == run.url }) {
                        RunSourceStatus(document: document, run: run)
                    } else {
                        Text("\(run.url.lastPathComponent) · document closed")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.bottom, 8)
                    }
                } else if workspace.consoleMode == .console {
                    Text(workspace.lastRun == nil ? "Run a file first" : "Debug console")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
                Divider()
                Group {
                    switch mode {
                    case .stack:
                        if let stack = result?.stack, !stack.isEmpty {
                            List(stack.indices, id: \.self) { index in
                                let entry = stack[index]
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(entry.index)")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, alignment: .trailing)
                                    RuntimeValue(text: entry.text, kind: entry.kind)
                                }
                            }
                        } else {
                            EmptyInspectorText("Empty stack")
                        }
                    case .bindings:
                        if let bindings = result?.bindings, !bindings.isEmpty {
                            List(bindings, id: \.name) { entry in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                        .font(.system(.body, design: .monospaced))
                                        .fontWeight(.medium)
                                    RuntimeValue(text: entry.text, kind: entry.kind)
                                }
                                .padding(.vertical, 2)
                            }
                        } else {
                            EmptyInspectorText("No bindings")
                        }
                    case .types:
                        if let types = result?.types, !types.isEmpty {
                            List(types.indices, id: \.self) { index in
                                let entry = types[index]
                                VStack(alignment: .leading, spacing: 4) {
                                    RuntimeValue(text: entry.name, kind: entry.kind)
                                    if !entry.members.isEmpty {
                                        Text(entry.members.map { "- \($0)" }.joined(separator: "\n"))
                                            .font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        } else {
                            EmptyInspectorText("No functions, structs, or modules")
                        }
                    case .symbols:
                        if workspace.projectSymbols.isEmpty && workspace.indexErrors.isEmpty {
                            EmptyInspectorText(
                                workspace.isIndexing ? "Indexing project..." : "No project symbols"
                            )
                        } else {
                            List {
                                ForEach(workspace.indexErrors, id: \.self) { indexError in
                                    Label(indexError, systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                                ForEach(workspace.projectSymbols) { symbol in
                                    Button {
                                        workspace.navigate(to: symbol)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            RuntimeValue(text: symbol.name, kind: symbol.kind.rawValue)
                                            Text("\(symbol.url.lastPathComponent):\(symbol.line)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private struct RuntimeValue: View {
        let text: String
        let kind: String

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Text(kind)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private struct EmptyInspectorText: View {
        let text: String

        init(_ text: String) { self.text = text }

        var body: some View {
            Text(text)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct RunSourceStatus: View {
        @ObservedObject var document: OpenDocument
        let run: RunSnapshot

        var body: some View {
            Text(document.text == run.source
                 ? document.id.lastPathComponent
                 : "\(document.id.lastPathComponent) · edited since run")
                .font(.caption)
                .foregroundStyle(document.text == run.source ? Color.secondary : Color.orange)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .help(document.id.path)
        }
    }

    private var footer: some View {
        HStack {
            if let error = workspace.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(error).textSelection(.enabled)
                Spacer()
                Button("Dismiss") { workspace.error = nil }
            } else {
                Text(workspace.root?.path ?? "No project open")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private struct DocumentTab: View {
    @ObservedObject var document: OpenDocument
    let active: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: select) {
                HStack(spacing: 5) {
                    if document.isDirty {
                        Circle().fill(.orange).frame(width: 7, height: 7)
                            .accessibilityLabel("Unsaved changes")
                    }
                    Text(document.id.lastPathComponent)
                    if !document.diskStatus.isEmpty {
                        Image(systemName: "exclamationmark.triangle")
                            .help(document.diskStatus)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(document.id.path)
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .help("Close")
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(active ? Color.accentColor.opacity(0.15) : Color.clear)
    }
}

struct DocumentEditor: View {
    @ObservedObject var document: OpenDocument
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        CodeEditor(
            text: $document.text,
            position: $document.position,
            messages: $document.messages,
            language: document.language
        )
        .environment(
            \.codeEditorLayoutConfiguration,
            CodeEditor.LayoutConfiguration(showMinimap: true, wrapText: true)
        )
        .environment(\.codeEditorTheme, colorScheme == .dark ? Theme.defaultDark : Theme.defaultLight)
    }
}
