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
                Button("Stop Run") { workspace.stopRun() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!workspace.canStopRun)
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
            CommandGroup(after: .textEditing) {
                Divider()
                Button("Indent Selection") { workspace.indentActiveDocument() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(workspace.activeDocument == nil)
                Button("Outdent Selection") { workspace.outdentActiveDocument() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(workspace.activeDocument == nil)
            }
            CommandGroup(after: .sidebar) {
                Divider()
                Button("Previous Document") { workspace.activatePreviousDocument() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(workspace.documents.count < 2)
                Button("Next Document") { workspace.activateNextDocument() }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                    .disabled(workspace.documents.count < 2)
                Divider()
                Button("Increase Editor Font") { workspace.increaseEditorFont() }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Decrease Editor Font") { workspace.decreaseEditorFont() }
                    .keyboardShortcut("-", modifiers: .command)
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
    @SceneStorage("SigilsStudio.showNavigator") private var showNavigator = true
    @SceneStorage("SigilsStudio.showInspector") private var showInspector = true
    @SceneStorage("SigilsStudio.showREPL") private var showREPL = true
    @SceneStorage("SigilsStudio.navigatorWidth") private var navigatorWidth = 280.0
    @SceneStorage("SigilsStudio.inspectorWidth") private var inspectorWidth = 280.0
    @SceneStorage("SigilsStudio.replHeight") private var replHeight = 180.0
    @State private var navigatorDragStart: Double?
    @State private var inspectorDragStart: Double?
    @State private var replDragStart: Double?
    @State private var editorTabMonitor: Any?
    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if showNavigator {
                    navigator
                        .frame(width: clampedNavigatorWidth(in: geometry.size.width))
                    PaneDivider(axis: .horizontal) { translation in
                        navigatorWidth = clamped(
                            (navigatorDragStart ?? navigatorWidth) + translation,
                            min: 180,
                            max: maximumNavigatorWidth(in: geometry.size.width)
                        )
                    } onEnd: {
                        navigatorDragStart = nil
                    } onStart: {
                        navigatorDragStart = navigatorWidth
                    }
                }
                documentPane
                    .frame(minWidth: 400, maxWidth: .infinity)
                if showInspector {
                    PaneDivider(axis: .horizontal) { translation in
                        inspectorWidth = clamped(
                            (inspectorDragStart ?? inspectorWidth) - translation,
                            min: 180,
                            max: maximumInspectorWidth(in: geometry.size.width)
                        )
                    } onEnd: {
                        inspectorDragStart = nil
                    } onStart: {
                        inspectorDragStart = inspectorWidth
                    }
                    RuntimeInspector(workspace: workspace)
                        .frame(width: clampedInspectorWidth(in: geometry.size.width))
                }
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .onReceive(refreshTimer) { _ in workspace.refresh() }
        .onAppear { installEditorTabMonitor() }
        .onDisappear { removeEditorTabMonitor() }
    }

    private func installEditorTabMonitor() {
        removeEditorTabMonitor()
        editorTabMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 48,
                  event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
                  focusedCodeEditorHasSelection() else {
                return event
            }
            if event.modifierFlags.contains(.shift) {
                workspace.outdentActiveDocument()
            } else {
                workspace.indentActiveDocument()
            }
            return nil
        }
    }

    private func removeEditorTabMonitor() {
        if let monitor = editorTabMonitor {
            NSEvent.removeMonitor(monitor)
            editorTabMonitor = nil
        }
    }

    private func focusedCodeEditorHasSelection() -> Bool {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else {
            return false
        }
        return String(describing: type(of: textView)) == "CodeView"
            && textView.selectedRanges.contains { $0.rangeValue.length > 0 }
    }

    private var documentPane: some View {
        VStack(spacing: 0) {
            documentToolbar
            Divider()
            tabs
            Divider()
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    editor.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showREPL {
                        PaneDivider(axis: .vertical) { translation in
                            replHeight = clamped(
                                (replDragStart ?? replHeight) - translation,
                                min: 110,
                                max: max(140, geometry.size.height - 180)
                            )
                        } onEnd: {
                            replDragStart = nil
                        } onStart: {
                            replDragStart = replHeight
                        }
                        REPLView(workspace: workspace)
                            .frame(height: clamped(
                                replHeight,
                                min: 110,
                                max: max(140, geometry.size.height - 180)
                            ))
                    }
                }
            }
            Divider()
            footer
        }
    }

    private var documentToolbar: some View {
        HStack(spacing: 6) {
            Button(action: workspace.runActive) {
                Label("Run", systemImage: "play.fill")
            }
            .disabled(!workspace.canRun)
            .help("Run Active File (⌘R)")

            if workspace.debugSnapshot != nil || workspace.isDebugRunning {
                Button(action: workspace.continueDebug) {
                    Label("Continue", systemImage: "forward.fill")
                }
                .disabled(!workspace.canStepDebug)
                .help("Continue Debugging")
                Button(action: workspace.stepDebug) {
                    Label("Step", systemImage: "arrow.turn.down.right")
                }
                .disabled(!workspace.canStepDebug)
                .help("Step Over (⇧⌘.)")
                Button(action: workspace.stepIntoDebug) {
                    Label("Into", systemImage: "arrow.down.to.line")
                }
                .disabled(!workspace.canStepIntoDebug)
                .help("Step Into")
                Button(action: workspace.stepOutDebug) {
                    Label("Out", systemImage: "arrow.up.to.line")
                }
                .disabled(!workspace.canStepOutDebug)
                .help("Step Out")
                Button(action: workspace.runDebugToCursor) {
                    Label("To Cursor", systemImage: "arrow.right.to.line")
                }
                .disabled(!workspace.canStepDebug)
                .help("Run to Cursor")
                Button(action: workspace.stopDebug) {
                    Label("Stop", systemImage: "stop.fill")
                }
                .disabled(!workspace.canStopDebug)
                .help("Stop Debugging (⌘.)")
            } else {
                Button(action: workspace.startDebug) {
                    Label("Debug", systemImage: "ant.fill")
                }
                .disabled(!workspace.canStartDebug)
                .help("Start Debugging (⇧⌘R)")
            }
            Spacer()
            if workspace.isRunning {
                Button(action: workspace.stopRun) {
                    Label("Stop", systemImage: "stop.fill")
                }
                .disabled(!workspace.canStopRun)
                .help("Stop Run (⌘.)")
                ProgressView()
                    .controlSize(.small)
                    .help(workspace.isAwaitingRunInput ? "Waiting for input" : "Running")
            } else if workspace.isDebugRunning {
                ProgressView()
                    .controlSize(.small)
                    .help("Debugging")
            }
            Divider().frame(height: 18)
            paneToggle("sidebar.leading", isShown: showNavigator, label: "Project Navigator") {
                showNavigator.toggle()
            }
            paneToggle("sidebar.trailing", isShown: showInspector, label: "Inspector") {
                showInspector.toggle()
            }
            paneToggle("rectangle.bottomthird.inset.filled", isShown: showREPL, label: "REPL") {
                showREPL.toggle()
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(.bar)
    }

    private func paneToggle(
        _ symbol: String,
        isShown: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(isShown ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        .help("\(isShown ? "Hide" : "Show") \(label)")
    }

    private func clampedNavigatorWidth(in available: Double) -> Double {
        clamped(navigatorWidth, min: 180, max: maximumNavigatorWidth(in: available))
    }

    private func clampedInspectorWidth(in available: Double) -> Double {
        clamped(inspectorWidth, min: 180, max: maximumInspectorWidth(in: available))
    }

    private func maximumNavigatorWidth(in available: Double) -> Double {
        let otherPane = showInspector
            ? clampedInspectorWidth(in: available)
            : 0
        let dividers = 6.0 * Double((showNavigator ? 1 : 0) + (showInspector ? 1 : 0))
        return max(180, min(available * 0.42, available - 400 - otherPane - dividers))
    }

    private func maximumInspectorWidth(in available: Double) -> Double {
        let otherPane = showNavigator
            ? clamped(navigatorWidth, min: 180, max: available * 0.42)
            : 0
        let dividers = 6.0 * Double((showNavigator ? 1 : 0) + (showInspector ? 1 : 0))
        return max(180, min(available * 0.42, available - 400 - otherPane - dividers))
    }

    private func clamped(_ value: Double, min: Double, max: Double) -> Double {
        Swift.min(Swift.max(value, min), max)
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
                        DocumentEditor(document: document, fontSize: workspace.editorFontSize)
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
            ProjectNavigator(
                entries: workspace.entries,
                preview: workspace.preview,
                pin: { workspace.open($0, pinned: true) }
            )
        }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(workspace.documents) { document in
                    DocumentTab(
                        document: document,
                        active: document.id == workspace.activeID,
                        select: { workspace.activate(document.id) },
                        close: { workspace.close(document) }
                    )
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 28)
    }

    private struct REPLView: View {
        @ObservedObject var workspace: WorkspaceModel
        @FocusState private var inputFocused: Bool

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Label(
                        workspace.consoleMode == .run ? "Program Console" : "Debug Console",
                        systemImage: "terminal"
                    )
                        .fontWeight(.medium)
                    Spacer()
                    if workspace.isRunning {
                        Button("Stop", role: .destructive, action: workspace.stopRun)
                    } else {
                        Button("Reset to Run", action: workspace.resetConsole)
                            .disabled(
                                workspace.lastRun == nil || workspace.debugURL != nil ||
                                workspace.isConsoleRunning
                            )
                        Button("Clear") {
                            workspace.consoleMode = .console
                            workspace.clearConsole()
                        }
                    }
                }
                .padding(8)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workspace.consoleTranscript)
                            if workspace.isAwaitingRunInput {
                                Text("Waiting for input...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.isRunning {
                                Text("Running...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.isConsoleRunning {
                                Text("Running...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.lastRun == nil {
                                Text("Run a file to attach the console to its execution state.")
                                    .foregroundStyle(.secondary)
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
                    .onChange(of: workspace.isAwaitingRunInput) { _, awaitingInput in
                        inputFocused = awaitingInput
                    }
                }
                Divider()
                HStack(alignment: .bottom) {
                    PlainTextInput(
                        text: $workspace.consoleInput,
                        submitOnReturn: workspace.isAwaitingRunInput,
                        onSubmit: workspace.submitConsole
                    )
                        .focused($inputFocused)
                        .frame(minHeight: 40, maxHeight: 80)
                            .disabled(
                                !workspace.isAwaitingRunInput &&
                                (workspace.lastRun == nil || workspace.debugURL != nil ||
                                 workspace.isConsoleRunning || workspace.isRunning)
                            )
                    if workspace.isAwaitingRunInput {
                        Button("EOF", action: workspace.endRunInput)
                    }
                    Button("Send", action: workspace.submitConsole)
                        .keyboardShortcut(
                            .return,
                            modifiers: workspace.isAwaitingRunInput ? [] : .command
                        )
                        .disabled(
                            workspace.isAwaitingRunInput
                                ? false
                                : workspace.lastRun == nil || workspace.debugURL != nil ||
                                  workspace.isConsoleRunning || workspace.isRunning
                        )
                }
                .padding(8)
            }
        }
    }

    private enum InspectorMode: String, CaseIterable {
        case runtime = "Runtime"
        case data = "Data"
    }

    private struct RuntimeInspector: View {
        @ObservedObject var workspace: WorkspaceModel
        @State private var mode: InspectorMode = .runtime
        @State private var dataExplorerState = RuntimeDataExplorerState()

        private var result: ScriptRun? {
            if workspace.debugSnapshot != nil { return workspace.debugSnapshot?.result }
            return workspace.consoleResult ?? workspace.lastRun?.result
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Picker("Inspector", selection: $mode) {
                        ForEach(InspectorMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(.bar)
                Divider()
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
                } else if let run = workspace.lastRun {
                    if let document = workspace.documents.first(where: { $0.id == run.url }) {
                        RunSourceStatus(document: document, run: run)
                    } else {
                        Text("\(run.url.lastPathComponent) · document closed")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.bottom, 8)
                    }
                } else if workspace.consoleResult != nil {
                    Text(workspace.lastRun == nil ? "Run a file first" : "Debug console")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
                Divider()
                ZStack {
                    RuntimeView(workspace: workspace, result: result)
                        .opacity(mode == .runtime ? 1 : 0)
                        .allowsHitTesting(mode == .runtime)
                        .accessibilityHidden(mode != .runtime)
                    RuntimeDataExplorer(
                        workspace: workspace,
                        result: result,
                        state: $dataExplorerState
                    )
                    .opacity(mode == .data ? 1 : 0)
                    .allowsHitTesting(mode == .data)
                    .accessibilityHidden(mode != .data)
                }
            }
        }
    }

    private struct RuntimeView: View {
        @ObservedObject var workspace: WorkspaceModel
        let result: ScriptRun?

        var body: some View {
            VSplitView {
                VStack(spacing: 0) {
                    HStack {
                        Text("Stack")
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    Divider()
                    if let stack = result?.stack, !stack.isEmpty {
                        List(stack.indices, id: \.self) { index in
                            let entry = stack[index]
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(entry.index)")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)
                                RuntimeValue(
                                    text: entry.text, kind: entry.kind, source: entry.detail
                                )
                            }
                        }
                    } else {
                        EmptyInspectorText("Empty stack")
                    }
                }
                .frame(minHeight: 100)
                VStack(spacing: 0) {
                    HStack {
                        Text("Output")
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") {
                            workspace.consoleMode = .run
                            workspace.clearConsole()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            if workspace.isRunning {
                                if !workspace.consoleTranscript.isEmpty {
                                    Text(workspace.consoleTranscript)
                                }
                                Label(
                                    workspace.isAwaitingRunInput
                                        ? "Waiting for input" : "Running",
                                    systemImage: "play.fill"
                                )
                                .foregroundStyle(.secondary)
                            } else if workspace.isDebugRunning {
                                Label(workspace.isDebugRunning ? "Stepping..." : "Running...",
                                      systemImage: "play.fill")
                                    .foregroundStyle(.secondary)
                            } else if let result, !workspace.runOutputCleared {
                                if !result.output.isEmpty { Text(result.output) }
                                if !result.notices.isEmpty {
                                    Text(result.notices).foregroundStyle(.secondary)
                                }
                                if !result.standardError.isEmpty {
                                    Text(result.standardError).foregroundStyle(.red)
                                }
                                if let diagnostic = result.diagnostic {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                        Text(diagnostic)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        if result.diagnosticURL != nil {
                                            Button {
                                                workspace.navigateToDiagnostic(result)
                                            } label: {
                                                Image(systemName: "arrow.up.forward.app")
                                            }
                                            .buttonStyle(.borderless)
                                            .help("Open diagnostic location")
                                        }
                                    }
                                    .foregroundStyle(.red)
                                }
                                if result.output.isEmpty,
                                   result.standardError.isEmpty,
                                   result.notices.isEmpty,
                                   result.diagnostic == nil {
                                    EmptyInspectorText("No output")
                                }
                            } else {
                                EmptyInspectorText("No output")
                            }
                        }
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                    }
                }
                .frame(minHeight: 100)
            }
        }
    }

    private struct RuntimeDataExplorerState {
        var expanded: Set<String> = []
    }

    private struct RuntimeDataExplorer: View {
        @ObservedObject var workspace: WorkspaceModel
        let result: ScriptRun?
        @Binding var state: RuntimeDataExplorerState

        var body: some View {
            List {
                PersistentDisclosure(id: "bindings", state: $state) {
                    if let bindings = result?.bindings, !bindings.isEmpty {
                        ForEach(bindings, id: \.name) { entry in
                            RuntimeDataRow(
                                name: entry.name, detail: entry.text,
                                kind: entry.kind, source: entry.detail
                            )
                        }
                    } else {
                        Text("No bindings").foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Bindings (\(result?.bindings.count ?? 0))", systemImage: "folder")
                }

                PersistentDisclosure(id: "definitions", state: $state) {
                    let definitions = workspace.definitionSymbols
                    if !definitions.isEmpty {
                        ForEach(groupedDefinitions, id: \.url) { group in
                            PersistentDisclosure(id: "definitions:\(group.url.path)", state: $state) {
                                ForEach(group.symbols) { symbol in
                                    RuntimeDataRow(
                                        name: symbol.name,
                                        detail: "Line \(symbol.line), column \(symbol.column)",
                                        kind: symbol.kind.rawValue
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        workspace.navigate(to: symbol)
                                    }
                                    .help("Double-click to go to \(symbol.url.lastPathComponent)")
                                }
                            } label: {
                                Label("\(group.url.lastPathComponent) (\(group.symbols.count))",
                                      systemImage: "doc")
                            }
                        }
                    } else {
                        Text("No runtime definitions").foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Types & Functions (\(workspace.definitionSymbols.count))", systemImage: "folder")
                }

                PersistentDisclosure(id: "symbols", state: $state) {
                    ForEach(workspace.indexErrors, id: \.self) { indexError in
                        Label(indexError, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if workspace.projectSymbols.isEmpty, workspace.indexErrors.isEmpty {
                        Text(workspace.isIndexing ? "Indexing project..." : "No project symbols")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(symbolsByFile, id: \.url) { group in
                        PersistentDisclosure(id: "symbols:\(group.url.path)", state: $state) {
                            ForEach(group.symbols) { symbol in
                                RuntimeDataRow(
                                    name: symbol.name,
                                    detail: "Line \(symbol.line), column \(symbol.column)",
                                    kind: symbol.kind.rawValue
                                )
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    workspace.navigate(to: symbol)
                                }
                                .help("Double-click to go to \(symbol.url.lastPathComponent)")
                            }
                        } label: {
                            Label("\(group.url.lastPathComponent) (\(group.symbols.count))",
                                  systemImage: "doc")
                        }
                    }
                } label: {
                    Label("Project Symbols (\(workspace.projectSymbols.count))", systemImage: "folder")
                }

                PersistentDisclosure(id: "modules", state: $state) {
                    ForEach(workspace.moduleErrors, id: \.self) { moduleError in
                        Label(moduleError, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    if workspace.modules.isEmpty, workspace.moduleErrors.isEmpty {
                        Text(workspace.isIndexing ? "Indexing modules..." : "No modules available")
                            .foregroundStyle(.secondary)
                    }
                    ForEach([StudioModuleOrigin.system, .project], id: \.self) { origin in
                        let modules = workspace.modules.filter { $0.origin == origin }
                        if !modules.isEmpty {
                            PersistentDisclosure(id: "modules:\(origin.rawValue)", state: $state) {
                                ForEach(modules) { module in
                                    moduleDisclosure(module)
                                }
                            } label: {
                                Label(
                                    "\(origin == .system ? "System" : "Project") (\(modules.count))",
                                    systemImage: origin == .system ? "shippingbox" : "folder"
                                )
                            }
                        }
                    }
                } label: {
                    Label("Modules (\(workspace.modules.count))", systemImage: "shippingbox")
                }
            }
        }

        private func moduleDisclosure(_ module: StudioModule) -> some View {
            PersistentDisclosure(id: "module:\(module.id)", state: $state) {
                if module.exports.isEmpty {
                    Text("No public exports").foregroundStyle(.secondary)
                } else {
                    ForEach(module.exports) { export in
                        RuntimeDataRow(
                            name: export.name,
                            detail: export.detail,
                            kind: export.kind.rawValue
                        )
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            navigate(to: export, in: module)
                        }
                        .help(navigationHelp(for: export, in: module))
                    }
                }
            } label: {
                HStack {
                    Label(module.importName, systemImage: "cube")
                    if workspace.importedModules.contains(module.importName) {
                        Spacer()
                        Text("Imported")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }

        private func navigate(to export: StudioModuleExport, in module: StudioModule) {
            guard module.origin == .project,
                  let url = export.url, let line = export.line, let column = export.column,
                  let symbol = workspace.projectSymbols.first(where: {
                      $0.url == url && $0.line == line && $0.column == column
                  }) else { return }
            workspace.navigate(to: symbol)
        }

        private func navigationHelp(
            for export: StudioModuleExport, in module: StudioModule
        ) -> String {
            guard module.origin == .project,
                  export.url != nil, export.line != nil, export.column != nil else {
                return export.detail
            }
            return "\(export.detail). Double-click to open its definition."
        }

        private var symbolsByFile: [(url: URL, symbols: [StudioSymbol])] {
            WorkspaceDataGroups.group(workspace.projectSymbols)
        }

        private struct PersistentDisclosure<Content: View>: View {
            let id: String
            @Binding var state: RuntimeDataExplorerState
            @ViewBuilder let content: () -> Content
            let label: () -> AnyView

            init(
                id: String,
                state: Binding<RuntimeDataExplorerState>,
                @ViewBuilder content: @escaping () -> Content,
                @ViewBuilder label: @escaping () -> some View
            ) {
                self.id = id
                _state = state
                self.content = content
                self.label = { AnyView(label()) }
            }

            var body: some View {
                DisclosureGroup(
                    isExpanded: Binding(
                        get: { state.expanded.contains(id) },
                        set: { expanded in
                            if expanded { state.expanded.insert(id) }
                            else { state.expanded.remove(id) }
                        }
                    )
                ) {
                    content()
                } label: {
                    label()
                }
                .id(id)
            }
        }

        private var groupedDefinitions: [(url: URL, symbols: [StudioSymbol])] {
            WorkspaceDataGroups.group(workspace.definitionSymbols)
        }
    }

    private struct RuntimeDataRow: View {
        let name: String
        let detail: String
        let kind: String
        var source: String? = nil
        @Environment(\.colorScheme) private var colorScheme
        @State private var showsPopover = false

        var body: some View {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(inspectorColor(for: kind))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(kind)
                    .font(.caption2)
                    .foregroundStyle(inspectorColor(for: kind).opacity(0.8))
            }
            .contentShape(Rectangle())
            .help(source ?? detail)
            .popover(isPresented: $showsPopover) {
                DefinitionPopover(title: name, signature: detail, source: source)
            }
            .onTapGesture {
                if source != nil { showsPopover = true }
            }
        }

        private func inspectorColor(for kind: String) -> Color {
            let theme = colorScheme == .dark ? Theme.defaultDark : Theme.defaultLight
            switch InspectorColorKind(valueKind: kind) {
            case .string: return Color(theme.stringColour)
            case .number, .boolean: return Color(theme.numberColour)
            case .null: return Color(theme.keywordColour)
            case .function: return Color(theme.identifierColour)
            case .struct, .module: return Color(theme.typeColour)
            case .error: return .red
            case .operator: return Color(theme.operatorColour)
            case .text: return Color(theme.textColour)
            }
        }
    }

    private struct DefinitionPopover: View {
        let title: String
        let signature: String
        let source: String?

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.headline)
                Text(signature)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                if let source, !source.isEmpty {
                    Divider()
                    ScrollView {
                        Text(source)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minWidth: 280, maxHeight: 300)
                }
            }
            .padding()
        }
    }

    private struct RuntimeValue: View {
        let text: String
        let kind: String
        var source: String? = nil
        @Environment(\.colorScheme) private var colorScheme
        @State private var showsPopover = false

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(text)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(inspectorColor)
                    .textSelection(.enabled)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(kind)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .contentShape(Rectangle())
            .help(source ?? text)
            .popover(isPresented: $showsPopover) {
                DefinitionPopover(title: kind, signature: text, source: source)
            }
            .onTapGesture {
                if source != nil { showsPopover = true }
            }
        }

        private var inspectorColor: Color {
            let theme = colorScheme == .dark ? Theme.defaultDark : Theme.defaultLight
            switch InspectorColorKind(valueKind: kind) {
            case .string: return Color(theme.stringColour)
            case .number, .boolean: return Color(theme.numberColour)
            case .null: return Color(theme.keywordColour)
            case .function: return Color(theme.identifierColour)
            case .struct, .module: return Color(theme.typeColour)
            case .error: return .red
            case .operator: return Color(theme.operatorColour)
            case .text: return Color(theme.textColour)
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

struct ProjectNavigator: NSViewRepresentable {
    let entries: [ProjectEntry]
    let preview: (URL) -> Void
    let pin: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(entries: entries, preview: preview, pin: pin)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = NSOutlineView()
        outline.style = .sourceList
        outline.headerView = nil
        outline.rowHeight = 22
        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.target = context.coordinator
        outline.action = #selector(Coordinator.singleClick(_:))
        outline.doubleAction = #selector(Coordinator.doubleClick(_:))
        let column = NSTableColumn(identifier: .init("Project"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        context.coordinator.outline = outline

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.entries = entries
        context.coordinator.preview = preview
        context.coordinator.pin = pin
        let expanded = context.coordinator.expandedPaths
        context.coordinator.outline?.reloadData()
        for path in expanded {
            if let entry = entries.flattened.first(where: { $0.url.path == path }) {
                context.coordinator.outline?.expandItem(entry)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var entries: [ProjectEntry]
        var preview: (URL) -> Void
        var pin: (URL) -> Void
        weak var outline: NSOutlineView?
        var expandedPaths: Set<String> = []

        init(entries: [ProjectEntry], preview: @escaping (URL) -> Void, pin: @escaping (URL) -> Void) {
            self.entries = entries
            self.preview = preview
            self.pin = pin
        }

        func outlineView(_ outline: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            item.map { ($0 as! ProjectEntry).children?.count ?? 0 } ?? entries.count
        }

        func outlineView(_ outline: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            item.map { ($0 as! ProjectEntry).children![index] } ?? entries[index]
        }

        func outlineView(_ outline: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as! ProjectEntry).children != nil
        }

        func outlineView(_ outline: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            let entry = item as! ProjectEntry
            let cell = NSTableCellView()
            let image = NSImageView()
            image.image = NSImage(
                systemSymbolName: entry.children == nil ? "doc.text" : "folder",
                accessibilityDescription: nil
            )
            image.translatesAutoresizingMaskIntoConstraints = false
            let text = NSTextField(labelWithString: entry.url.lastPathComponent)
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(image)
            cell.addSubview(text)
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            cell.textField = text
            cell.imageView = image
            return cell
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            guard let entry = notification.userInfo?["NSObject"] as? ProjectEntry else { return }
            expandedPaths.insert(entry.url.path)
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            guard let entry = notification.userInfo?["NSObject"] as? ProjectEntry else { return }
            expandedPaths.remove(entry.url.path)
        }

        @objc func singleClick(_ sender: NSOutlineView) {
            guard sender.clickedRow >= 0,
                  let entry = sender.item(atRow: sender.clickedRow) as? ProjectEntry,
                  entry.children == nil else { return }
            preview(entry.url)
        }

        @objc func doubleClick(_ sender: NSOutlineView) {
            guard sender.clickedRow >= 0,
                  let entry = sender.item(atRow: sender.clickedRow) as? ProjectEntry else { return }
            if entry.children != nil {
                toggle(entry, in: sender)
            } else {
                pin(entry.url)
            }
        }

        func toggle(_ entry: ProjectEntry, in outline: NSOutlineView) {
            outline.isItemExpanded(entry)
                ? outline.collapseItem(entry)
                : outline.expandItem(entry)
        }
    }
}

private extension Array where Element == ProjectEntry {
    var flattened: [ProjectEntry] {
        flatMap { [$0] + ($0.children?.flattened ?? []) }
    }
}

private enum PaneAxis {
    case horizontal, vertical
}

private struct PaneDivider: View {
    let axis: PaneAxis
    let onChange: (Double) -> Void
    let onEnd: () -> Void
    let onStart: () -> Void
    @State private var started = false

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(
                width: axis == .horizontal ? 6 : nil,
                height: axis == .vertical ? 6 : nil
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !started {
                            onStart()
                            started = true
                        }
                        onChange(
                            axis == .horizontal
                                ? value.translation.width
                                : value.translation.height
                        )
                    }
                    .onEnded { _ in
                        started = false
                        onEnd()
                    }
            )
    }
}

struct PlainTextInput: NSViewRepresentable {
    @Binding var text: String
    var fontSize: Double = 12
    var submitOnReturn = false
    var onSubmit: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = PlainNSTextView()
        textView.delegate = context.coordinator
        textView.disableSmartTypography()
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.string = text
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.submitOnReturn = submitOnReturn
        textView.onSubmit = onSubmit

        let scroll = NSScrollView()
        scroll.drawsBackground = true
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? PlainNSTextView,
              (textView.string != text || Double(textView.font?.pointSize ?? 0) != fontSize) else { return }
        context.coordinator.isUpdating = true
        textView.string = text
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.submitOnReturn = submitOnReturn
        textView.onSubmit = onSubmit
        context.coordinator.isUpdating = false
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding var text: String
        var isUpdating = false

        init(text: Binding<String>) {
            _text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating,
                  let textView = notification.object as? NSTextView else { return }
            text = textView.string
        }
    }
}

final class PlainNSTextView: NSTextView {
    var submitOnReturn = false
    var onSubmit: () -> Void = {}

    static func disableSmartTypography(on textView: NSTextView) {
        textView.isRichText = false
        textView.usesFontPanel = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
    }

    func disableSmartTypography() {
        Self.disableSmartTypography(on: self)
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36
        let hasShift = event.modifierFlags.contains(.shift)
        let hasCommand = event.modifierFlags.contains(.command)
        guard isReturn, !hasShift, hasCommand || submitOnReturn else {
            super.keyDown(with: event)
            return
        }
        onSubmit()
    }
}

private struct DocumentTab: View {
    @ObservedObject var document: OpenDocument
    let active: Bool
    let select: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Button(action: select) {
                HStack(spacing: 4) {
                    if document.isDirty {
                        Circle().fill(.orange).frame(width: 7, height: 7)
                            .accessibilityLabel("Unsaved changes")
                    }
                    Text(document.id.lastPathComponent)
                        .italic(document.isPreview)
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
                .imageScale(.small)
                .help("Close")
        }
        .padding(.horizontal, 9)
        .frame(height: 27)
        .background(active ? Color.accentColor.opacity(0.15) : Color.clear)
    }
}

struct DocumentEditor: View {
    @ObservedObject var document: OpenDocument
    var fontSize: Double = 13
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
        .environment(\.codeEditorTheme, editorTheme)
    }

    private var editorTheme: Theme {
        var theme = colorScheme == .dark ? Theme.defaultDark : Theme.defaultLight
        theme.fontSize = fontSize
        return theme
    }
}
