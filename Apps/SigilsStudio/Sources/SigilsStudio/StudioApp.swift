import AppKit
@preconcurrency import CodeEditorView
import Combine
import SwiftUI
import StudioCore

private struct ANSIConsoleText: View {
    let source: String

    init(_ source: String) {
        self.source = source
    }

    var body: some View {
        ANSIText.spans(in: source).reduce(Text("")) { result, span in
            var text = Text(span.text)
            switch span.colour {
            case .brightGreen: text = text.foregroundColor(.green)
            case .brightYellow: text = text.foregroundColor(.yellow)
            case .brightMagenta: text = text.foregroundColor(.purple)
            case .brightCyan: text = text.foregroundColor(.cyan)
            case .defaultColour: break
            }
            if span.dim { text = text.foregroundColor(.secondary) }
            return result + text
        }
    }
}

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
                Menu("New") {
                    Button("Sigils File", action: workspace.newSigilsFileInProject)
                        .keyboardShortcut("n")
                    Button("Rune File", action: workspace.newRuneFileInProject)
                        .keyboardShortcut("n", modifiers: [.command, .shift])
                    Button("Spec File", action: workspace.newSpecFileInProject)
                        .keyboardShortcut("n", modifiers: [.command, .option])
                    Divider()
                    Button("Folder", action: workspace.newFolderInProject)
                }
                .disabled(workspace.root == nil)
                Divider()
                Button("Open Project...") { workspace.chooseProject() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    if let document = workspace.activeDocument { workspace.save(document) }
                }
                .keyboardShortcut("s")
                .disabled(workspace.activeDocument == nil)
                Button("Save As...") {
                    if let document = workspace.activeDocument { workspace.saveAs(document) }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(workspace.activeDocument == nil)
                Button("Close Document") {
                    if let document = workspace.activeDocument { workspace.close(document) }
                }
                .keyboardShortcut("w")
                .disabled(workspace.activeDocument == nil)
                Button("Move to Trash") {
                    if let url = workspace.navigatorSelection { workspace.moveToTrash(url) }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(workspace.navigatorSelection == nil)
            }
            CommandMenu("Run") {
                Button("Run Project") { workspace.runProject() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(!workspace.canRunProject)
                Divider()
                Button("Run Active File") { workspace.runActive() }
                    .keyboardShortcut("r")
                    .disabled(!workspace.canRun)
                Button("Stop Run") { workspace.stopRun() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!workspace.canStopRun)
                Divider()
                Toggle(
                    "Show Run Warnings",
                    isOn: Binding(
                        get: { workspace.showsRunWarnings },
                        set: workspace.setShowsRunWarnings
                    )
                )
                Divider()
                Toggle(
                    "Run Tests on Save",
                    isOn: Binding(
                        get: { workspace.automaticallyRunsTestsOnSave },
                        set: workspace.setAutomaticallyRunsTestsOnSave
                    )
                )
                Divider()
                Button("Run Project Tests") { workspace.runProjectTests() }
                    .keyboardShortcut("u")
                    .disabled(!workspace.canRunProjectTests)
            }
            CommandMenu("Debug") {
                Button("Start Debugging") { workspace.startDebug() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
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
    @SceneStorage("SigilsStudio.navigatorMode") private var navigatorMode = NavigatorMode.project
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
            if event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
               isCodeEditorFocused(),
               let closing = event.characters?.first,
               workspace.insertClosingDelimiterInActiveDocument(closing) {
                return nil
            }
            if event.keyCode == 36,
               event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
               focusedCodeEditorHasSelection() || isCodeEditorFocused() {
                workspace.insertIndentedNewlineInActiveDocument()
                return nil
            }
            if event.keyCode == 51,
               event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty,
               isCodeEditorFocused(),
               workspace.smartBackspaceInActiveDocument() {
                return nil
            }
            if event.keyCode == 123,
               event.modifierFlags.intersection([.shift, .control, .option]).isEmpty,
               event.modifierFlags.contains(.command),
               isCodeEditorFocused(),
               workspace.moveToBeginningOfLineTextInActiveDocument() {
                return nil
            }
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

    private func isCodeEditorFocused() -> Bool {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else {
            return false
        }
        return String(describing: type(of: textView)) == "CodeView"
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
            Button(action: workspace.runProject) {
                Label("Project", systemImage: "play.square.stack")
            }
            .disabled(!workspace.canRunProject)
            .help("Run Project invoke.sigils (⇧⌘R)")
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
                .help("Start Debugging (⌥⌘R)")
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
                Button(action: workspace.runProjectTests) {
                    if workspace.isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle")
                    }
                }
                .disabled(!workspace.canRunProjectTests)
                .accessibilityLabel("Run Project Tests")
                .help("Run Project Tests (⌘U)")
                Menu {
                    Button("Sigils File", action: workspace.newSigilsFileInProject)
                    Button("Rune File", action: workspace.newRuneFileInProject)
                    Button("Spec File", action: workspace.newSpecFileInProject)
                    Divider()
                    Button("Folder", action: workspace.newFolderInProject)
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(workspace.root == nil)
                .accessibilityLabel("Create Project Item")
                .help("Create File or Folder")
                Button(action: workspace.chooseProject) {
                    Image(systemName: "folder.badge.plus")
                }
                .accessibilityLabel("Open Project")
                .help("Open Project")
            }
            .padding(12)
            Picker("", selection: $navigatorMode) {
                Label("Project", systemImage: "folder").tag(NavigatorMode.project)
                Label("Tests", systemImage: "checkmark.circle").tag(NavigatorMode.tests)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .onChange(of: navigatorMode) { _, mode in
                workspace.setTestsNavigatorVisible(mode == .tests)
            }
            .onAppear {
                workspace.setTestsNavigatorVisible(navigatorMode == .tests)
            }
            .onChange(of: workspace.isTesting) { _, running in
                if running { navigatorMode = .tests }
            }
            Divider()
            if navigatorMode == .project {
                ProjectNavigator(
                    root: workspace.root,
                    entries: workspace.entries,
                    selectedURL: workspace.navigatorSelection,
                    renameRequest: workspace.renameRequest,
                    preview: workspace.preview,
                    pin: { workspace.open($0, pinned: true) },
                    select: workspace.selectNavigatorItem,
                    rename: workspace.renameItem,
                    move: workspace.moveItem,
                    duplicate: workspace.duplicateItem,
                    trash: workspace.moveToTrash,
                    reveal: workspace.revealInFinder,
                    newSigilsFile: workspace.newSigilsFileInProject,
                    newRuneFile: workspace.newRuneFileInProject,
                    newSpecFile: workspace.newSpecFileInProject,
                    newFolder: workspace.newFolderInProject
                )
            } else {
                TestNavigator(workspace: workspace)
            }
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
                        workspace.consoleMode == .tests
                            ? "Test Results"
                            : workspace.consoleMode == .run
                                ? "Program Console"
                                : "Debug Console",
                        systemImage: workspace.consoleMode == .tests
                            ? "checkmark.circle"
                            : "terminal"
                    )
                        .fontWeight(.medium)
                    Spacer()
                    if workspace.isRunning {
                        Button("Stop", role: .destructive, action: workspace.stopRun)
                    } else if workspace.isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Reset to Run", action: workspace.resetConsole)
                            .disabled(
                                workspace.consoleMode == .tests ||
                                workspace.lastRun == nil || workspace.debugURL != nil ||
                                workspace.isConsoleRunning
                            )
                        Button("Clear", action: workspace.clearConsole)
                    }
                }
                .padding(8)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ANSIConsoleText(workspace.displayedTranscript)
                            if workspace.isTesting {
                                Text("Running tests...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.isAwaitingRunInput {
                                Text("Waiting for input...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.isRunning {
                                Text("Running...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.isConsoleRunning {
                                Text("Running...")
                                    .foregroundStyle(.secondary)
                            } else if workspace.lastRun == nil,
                                      workspace.debugSnapshot == nil,
                                      workspace.consoleMode != .tests {
                                Text("Run a file, start debugging, or enter a standalone command.")
                                    .foregroundStyle(.secondary)
                            }
                            Color.clear.frame(height: 1).id("console-end")
                        }
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    }
                    .onAppear {
                        scrollConsoleToEnd(using: proxy)
                    }
                    .onChange(of: workspace.displayedTranscript) { _, _ in
                        scrollConsoleToEnd(using: proxy)
                    }
                    .onChange(of: workspace.consoleMode) { _, _ in
                        scrollConsoleToEnd(using: proxy)
                    }
                    .onChange(of: workspace.isRunning) { _, _ in
                        scrollConsoleToEnd(using: proxy)
                    }
                    .onChange(of: workspace.isAwaitingRunInput) { _, awaitingInput in
                        inputFocused = awaitingInput
                        scrollConsoleToEnd(using: proxy)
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
                            .disabled(!workspace.canSubmitConsole)
                    if workspace.isAwaitingRunInput {
                        Button("EOF", action: workspace.endRunInput)
                    }
                    Button("Send", action: workspace.submitConsole)
                        .disabled(!workspace.canSubmitConsole)
                }
                .padding(8)
            }
        }

        private func scrollConsoleToEnd(using proxy: ScrollViewProxy) {
            Task { @MainActor in
                await Task.yield()
                proxy.scrollTo("console-end", anchor: .bottom)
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
            if workspace.debugSnapshot != nil {
                if workspace.consoleMode == .console { return workspace.consoleResult }
                return workspace.debugSnapshot?.result
            }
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
                    if let document = workspace.documents.first(where: {
                        $0.id == run.documentID || ($0.url ?? $0.id) == run.url
                    }) {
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
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(entry.index)")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)
                                    .padding(.top, 3)
                                RuntimeValue(
                                    text: entry.text, kind: entry.kind, source: entry.detail,
                                    children: entry.children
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
                        Toggle(
                            "Warnings",
                            isOn: Binding(
                                get: { workspace.showsRunWarnings },
                                set: workspace.setShowsRunWarnings
                            )
                        )
                        .toggleStyle(.checkbox)
                        .font(.caption)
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
                                    ANSIConsoleText(workspace.consoleTranscript)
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
                                if !result.output.isEmpty { ANSIConsoleText(result.output) }
                                if !result.notices.isEmpty {
                                    Text(result.notices).foregroundStyle(.secondary)
                                }
                                if workspace.showsRunWarnings, !result.warningEntries.isEmpty {
                                    ForEach(Array(result.warningEntries.enumerated()), id: \.offset) { _, warning in
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                            Text("warning: \(warning.displayMessage)")
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            if warning.url != nil {
                                                Button {
                                                    workspace.navigateToDiagnostic(warning)
                                                } label: {
                                                    Image(systemName: "arrow.up.forward.app")
                                                }
                                                .buttonStyle(.borderless)
                                                .help("Open warning location")
                                            }
                                        }
                                        .foregroundStyle(.orange)
                                    }
                                }
                                if !result.standardError.isEmpty {
                                    Text(result.standardError).foregroundStyle(.red)
                                }
                                if let diagnostic = result.displayDiagnostic {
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
                                   (!workspace.showsRunWarnings || result.warningEntries.isEmpty),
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
                PersistentDisclosure(id: "tasks", state: $state) {
                    if let tasks = result?.tasks, !tasks.isEmpty {
                        ForEach(tasks) { task in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                RuntimeDataRow(
                                    name: task.name, detail: "\(task.kind) · \(task.state)",
                                    kind: task.kind
                                )
                                Spacer()
                                if task.cancellable {
                                    Button("Cancel") {
                                        workspace.cancelRuntimeTask(task.id)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    } else {
                        Text("No tasks").foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Tasks (\(result?.tasks.count ?? 0))",
                          systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                }

                PersistentDisclosure(id: "bindings", state: $state) {
                    if let bindings = result?.bindings, !bindings.isEmpty {
                        ForEach(bindings, id: \.name) { entry in
                            RuntimeDataRow(
                                name: entry.name, detail: entry.text,
                                kind: entry.kind, source: entry.detail,
                                children: entry.children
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

                PersistentDisclosure(id: "errors", state: $state) {
                    if errorSymbols.isEmpty, errorProducers.isEmpty {
                        Text("No error declarations or raises").foregroundStyle(.secondary)
                    } else {
                        if !errorSymbols.isEmpty {
                            PersistentDisclosure(id: "errors:declared", state: $state) {
                                ForEach(errorSymbols) { symbol in
                                    RuntimeDataRow(
                                        name: symbol.name,
                                        detail: "Line \(symbol.line), column \(symbol.column)",
                                        kind: symbol.kind.rawValue
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        workspace.navigate(to: symbol)
                                    }
                                }
                            } label: {
                                Label("Declared (\(errorSymbols.count))",
                                      systemImage: "exclamationmark.triangle")
                            }
                        }
                        if !errorProducers.isEmpty {
                            PersistentDisclosure(id: "errors:raised", state: $state) {
                                ForEach(errorProducers) { symbol in
                                    RuntimeDataRow(
                                        name: symbol.name,
                                        detail: "Raises " + symbol.thrownErrors.joined(separator: ", "),
                                        kind: symbol.kind.rawValue
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        workspace.navigate(to: symbol)
                                    }
                                }
                            } label: {
                                Label("Raised by functions (\(errorProducers.count))",
                                      systemImage: "function")
                            }
                        }
                    }
                } label: {
                    Label("Errors (\(errorSymbols.count + errorProducers.count))",
                          systemImage: "exclamationmark.triangle")
                }
            }
        }

        private var errorSymbols: [StudioSymbol] {
            workspace.projectSymbols
                .filter { $0.kind == .error }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        private var errorProducers: [StudioSymbol] {
            workspace.projectSymbols
                .filter { !$0.thrownErrors.isEmpty }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        private func moduleDisclosure(_ module: StudioModule) -> AnyView {
            AnyView(PersistentDisclosure(id: "module:\(module.id)", state: $state) {
                if module.exports.isEmpty, module.children.isEmpty {
                    Text("No public exports").foregroundStyle(.secondary)
                } else {
                    ForEach(module.children) { child in
                        moduleDisclosure(child)
                    }
                    ForEach(module.exports.filter { $0.kind != .module }) { export in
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
            })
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
        var children: [InspectorValue] = []
        @Environment(\.colorScheme) private var colorScheme
        @State private var showsPopover = false

        var body: some View {
            if children.isEmpty {
                row
            } else {
                DisclosureGroup {
                    ForEach(children) { child in
                        RuntimeChildValue(value: child)
                    }
                } label: {
                    row
                }
            }
        }

        private var row: some View {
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
        var children: [InspectorValue] = []
        @Environment(\.colorScheme) private var colorScheme
        @State private var showsPopover = false

        var body: some View {
            if children.isEmpty {
                row
            } else {
                DisclosureGroup {
                    ForEach(children) { child in
                        RuntimeChildValue(value: child)
                    }
                } label: {
                    row
                }
            }
        }

        private var row: some View {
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

    private struct RuntimeChildValue: View {
        let value: InspectorValue

        var body: some View {
            if value.children.isEmpty {
                row
            } else {
                DisclosureGroup {
                    ForEach(value.children) { child in
                        RuntimeChildValue(value: child)
                    }
                } label: {
                    row
                }
            }
        }

        private var row: some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value.label)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                RuntimeValue(text: value.text, kind: value.kind)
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
                 ? document.displayName
                 : "\(document.displayName) · edited since run")
                .font(.caption)
                .foregroundStyle(document.text == run.source ? Color.secondary : Color.orange)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .help(document.url?.path ?? document.displayName)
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

private enum NavigatorMode: String, CaseIterable {
    case project
    case tests
}

private struct TestNavigator: View {
    @ObservedObject var workspace: WorkspaceModel
    @State private var collapsedFiles: Set<String> = []

    var body: some View {
        Group {
            if workspace.projectTests.isEmpty {
                ContentUnavailableView(
                    "No Tests",
                    systemImage: "checkmark.circle",
                    description: Text("Add a .spec.yml or .spec.yaml file to this project.")
                )
            } else {
                List {
                    if workspace.isTesting {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Running tests...")
                                .foregroundStyle(.secondary)
                        }
                    } else if let report = workspace.testReport {
                        HStack {
                            Label("\(report.passed + report.lowPassed) passed",
                                  systemImage: "checkmark.circle")
                                .foregroundStyle(.green)
                            Spacer()
                            if report.failed + report.lowFailed > 0 {
                                Label("\(report.failed + report.lowFailed) failed",
                                      systemImage: "xmark.circle")
                                    .foregroundStyle(.red)
                            }
                        }
                        .font(.caption)
                    }
                    ForEach(testGroups, id: \.id) { group in
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { !collapsedFiles.contains(group.id) },
                                set: { expanded in
                                    if expanded { collapsedFiles.remove(group.id) }
                                    else { collapsedFiles.insert(group.id) }
                                }
                            )
                        ) {
                            ForEach(group.tests) { test in
                                TestNavigatorRow(workspace: workspace, test: test)
                            }
                        } label: {
                            HStack {
                                Image(systemName: "folder")
                                Text(group.label)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                Spacer()
                                Text(group.tests.count.formatted())
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline.weight(.medium))
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .task(id: workspace.entries) {
            workspace.refreshProjectTests()
        }
    }

    private var testGroups: [ProjectTestGroup] {
        Dictionary(grouping: workspace.projectTests, by: \.url.path)
            .compactMap { path, tests in
                guard let first = tests.first else { return nil }
                return ProjectTestGroup(
                    id: path,
                    label: relativeTestPath(first.url),
                    tests: tests.sorted { $0.document < $1.document }
                )
            }
            .sorted { $0.label < $1.label }
    }

    private func relativeTestPath(_ url: URL) -> String {
        guard let root = workspace.root,
              url.path.hasPrefix(root.path + "/") else {
            return url.lastPathComponent
        }
        return String(url.path.dropFirst(root.path.count + 1))
    }
}

private struct ProjectTestGroup {
    let id: String
    let label: String
    let tests: [ProjectTestCase]
}

private struct TestNavigatorRow: View {
    @ObservedObject var workspace: WorkspaceModel
    let test: ProjectTestCase
    @State private var showingDetail = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                workspace.openProjectTest(test)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: statusSymbol)
                        .foregroundStyle(statusColor)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(test.name)
                                .lineLimit(1)
                            if test.lowConfidence {
                                Text("LOW")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(test.url.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let detail = test.detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .layoutPriority(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            if let detail = test.detail {
                Button {
                    showingDetail = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
                .help("Show full expected and received values")
                .popover(isPresented: $showingDetail) {
                    TestFailurePopover(test: test, detail: detail)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusSymbol: String {
        switch test.status {
        case .notRun: "circle"
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    private var statusColor: Color {
        switch test.status {
        case .notRun: .secondary
        case .passed: .green
        case .failed: .red
        }
    }
}

private struct TestFailurePopover: View {
    let test: ProjectTestCase
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                Text(test.name)
                    .font(.headline)
            }
            Text(test.url.lastPathComponent)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(test.comparisons) { comparison in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(comparison.title)
                                .font(.headline)
                            HStack(alignment: .top, spacing: 12) {
                                comparisonColumn(
                                    title: "Expected", text: comparison.expected,
                                    color: .green
                                )
                                Divider()
                                comparisonColumn(
                                    title: "Received", text: comparison.received,
                                    color: .red
                                )
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    if test.comparisons.isEmpty {
                        Text(detail)
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(width: 760, height: 300)
            HStack {
                Spacer()
                Button("Copy Details") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        "\(test.name)\n\(test.url.path)\n\n\(detail)",
                        forType: .string
                    )
                }
            }
        }
        .padding()
    }

    private func comparisonColumn(title: String, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(color)
            ReadOnlyText(text.isEmpty ? "(empty)" : text)
                .frame(minHeight: 80, maxHeight: 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ReadOnlyText: NSViewRepresentable {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView()
        PlainNSTextView.disableSmartTypography(on: textView)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = .zero
        textView.string = text
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView,
              textView.string != text else { return }
        textView.string = text
    }
}

struct ProjectNavigator: NSViewRepresentable {
    let root: URL?
    let entries: [ProjectEntry]
    let selectedURL: URL?
    let renameRequest: URL?
    let preview: (URL) -> Void
    let pin: (URL) -> Void
    let select: (URL?) -> Void
    let rename: (URL, String) -> Bool
    let move: (URL, URL) -> Bool
    let duplicate: (URL) -> Void
    let trash: (URL) -> Void
    let reveal: (URL) -> Void
    let newSigilsFile: () -> Void
    let newRuneFile: () -> Void
    let newSpecFile: () -> Void
    let newFolder: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(view: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = ProjectOutlineView()
        outline.style = .sourceList
        outline.headerView = nil
        outline.rowHeight = 22
        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.target = context.coordinator
        outline.action = #selector(Coordinator.singleClick(_:))
        outline.doubleAction = #selector(Coordinator.doubleClick(_:))
        outline.allowsMultipleSelection = false
        outline.registerForDraggedTypes([.fileURL])
        let column = NSTableColumn(identifier: .init("Project"))
        column.resizingMask = .autoresizingMask
        column.isEditable = true
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        context.coordinator.outline = outline
        let menu = NSMenu(title: "Project")
        menu.delegate = context.coordinator
        outline.menu = menu
        outline.projectCoordinator = context.coordinator

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.root = root
        let entriesChanged = context.coordinator.entries != entries
        if entriesChanged {
            context.coordinator.entries = entries
        }
        context.coordinator.selectedURL = selectedURL
        context.coordinator.renameRequest = renameRequest
        context.coordinator.preview = preview
        context.coordinator.pin = pin
        context.coordinator.select = select
        context.coordinator.rename = rename
        context.coordinator.move = move
        context.coordinator.duplicate = duplicate
        context.coordinator.trash = trash
        context.coordinator.reveal = reveal
        context.coordinator.newSigilsFile = newSigilsFile
        context.coordinator.newRuneFile = newRuneFile
        context.coordinator.newSpecFile = newSpecFile
        context.coordinator.newFolder = newFolder
        if entriesChanged {
            let expanded = context.coordinator.expandedPaths
            context.coordinator.outline?.reloadData()
            for path in expanded {
                if let entry = entries.flattened.first(where: { $0.url.path == path }) {
                    context.coordinator.outline?.expandItem(entry)
                }
            }
        }
        context.coordinator.restoreSelectionAndBeginRename()
    }

    @MainActor
    private final class ProjectOutlineView: NSOutlineView {
        weak var projectCoordinator: Coordinator?

        override func keyDown(with event: NSEvent) {
            let command = event.modifierFlags.contains(.command)
            if event.charactersIgnoringModifiers == "\r" {
                projectCoordinator?.renameSelectedItem()
                return
            }
            if command && event.keyCode == 51 {
                projectCoordinator?.trashSelectedItem()
                return
            }
            super.keyDown(with: event)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate,
        NSTextFieldDelegate, NSMenuDelegate {
        var root: URL?
        var entries: [ProjectEntry]
        var selectedURL: URL?
        var renameRequest: URL?
        var preview: (URL) -> Void
        var pin: (URL) -> Void
        var select: (URL?) -> Void
        var rename: (URL, String) -> Bool
        var move: (URL, URL) -> Bool
        var duplicate: (URL) -> Void
        var trash: (URL) -> Void
        var reveal: (URL) -> Void
        var newSigilsFile: () -> Void
        var newRuneFile: () -> Void
        var newSpecFile: () -> Void
        var newFolder: () -> Void
        weak var outline: NSOutlineView?
        var expandedPaths: Set<String> = []
        var menuEntry: ProjectEntry?
        private var renamingURL: URL?
        private var renamingIsDirectory = false
        private var handledRenameRequest: URL?

        init(view: ProjectNavigator) {
            root = view.root
            entries = view.entries
            selectedURL = view.selectedURL
            renameRequest = view.renameRequest
            preview = view.preview
            pin = view.pin
            select = view.select
            rename = view.rename
            move = view.move
            duplicate = view.duplicate
            trash = view.trash
            reveal = view.reveal
            newSigilsFile = view.newSigilsFile
            newRuneFile = view.newRuneFile
            newSpecFile = view.newSpecFile
            newFolder = view.newFolder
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
            text.isEditable = false
            text.isSelectable = false
            text.delegate = self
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

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard let outline = notification.object as? NSOutlineView else { return }
            select((outline.item(atRow: outline.selectedRow) as? ProjectEntry)?.url)
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            guard let url = renamingURL,
                  !renamingIsDirectory,
                  let field = notification.object as? NSTextField,
                  field.stringValue == url.lastPathComponent,
                  let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView else {
                return
            }
            editor.selectedRange = Self.basenameSelectionRange(for: field.stringValue)
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            shouldEdit tableColumn: NSTableColumn?,
            item: Any
        ) -> Bool {
            (item as? ProjectEntry)?.url == renamingURL
        }

        func renameSelectedItem() {
            guard let outline,
                  let entry = outline.item(atRow: outline.selectedRow) as? ProjectEntry else {
                return
            }
            beginRename(entry.url)
        }

        func trashSelectedItem() {
            guard let outline,
                  let entry = outline.item(atRow: outline.selectedRow) as? ProjectEntry else {
                return
            }
            trash(entry.url)
        }

        func controlTextDidEndEditing(_ object: Notification) {
            guard let url = renamingURL else { return }
            let oldName = url.lastPathComponent
            renamingURL = nil
            renamingIsDirectory = false
            guard let field = object.object as? NSTextField else { return }
            field.isEditable = false
            field.isSelectable = false
            if !rename(url, field.stringValue) {
                field.stringValue = oldName
            }
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)),
                  let outline else { return false }
            outline.abortEditing()
            return true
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

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let outline else { return }
            let row = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
            menuEntry = row >= 0 ? outline.item(atRow: row) as? ProjectEntry : nil
            if row >= 0 {
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            } else {
                select(nil)
            }
            menu.removeAllItems()
            addCreateItems(to: menu)
            if let entry = menuEntry {
                menu.addItem(.separator())
                if entry.children == nil {
                    menu.addItem(
                        withTitle: "Open", action: #selector(openMenuEntry(_:)), keyEquivalent: ""
                    ).target = self
                }
                menu.addItem(
                    withTitle: "Reveal in Finder",
                    action: #selector(revealMenuEntry(_:)), keyEquivalent: ""
                ).target = self
                menu.addItem(
                    withTitle: "Rename", action: #selector(renameMenuEntry(_:)), keyEquivalent: ""
                ).target = self
                menu.addItem(
                    withTitle: "Duplicate", action: #selector(duplicateMenuEntry(_:)),
                    keyEquivalent: ""
                ).target = self
                menu.addItem(.separator())
                menu.addItem(
                    withTitle: "Move to Trash", action: #selector(trashMenuEntry(_:)),
                    keyEquivalent: ""
                ).target = self
            }
        }

        private func addCreateItems(to menu: NSMenu) {
            menu.addItem(
                withTitle: "New Sigils File",
                action: #selector(newSigilsMenuEntry(_:)), keyEquivalent: ""
            ).target = self
            menu.addItem(
                withTitle: "New Rune File",
                action: #selector(newRuneMenuEntry(_:)), keyEquivalent: ""
            ).target = self
            menu.addItem(
                withTitle: "New Spec File",
                action: #selector(newSpecMenuEntry(_:)), keyEquivalent: ""
            ).target = self
            menu.addItem(
                withTitle: "New Folder",
                action: #selector(newFolderMenuEntry(_:)), keyEquivalent: ""
            ).target = self
        }

        private func selectMenuEntry() {
            select(menuEntry?.url)
        }

        @objc private func newSigilsMenuEntry(_ sender: Any?) {
            selectMenuEntry()
            newSigilsFile()
        }

        @objc private func newRuneMenuEntry(_ sender: Any?) {
            selectMenuEntry()
            newRuneFile()
        }

        @objc private func newSpecMenuEntry(_ sender: Any?) {
            selectMenuEntry()
            newSpecFile()
        }

        @objc private func newFolderMenuEntry(_ sender: Any?) {
            selectMenuEntry()
            newFolder()
        }

        @objc private func openMenuEntry(_ sender: Any?) {
            guard let url = menuEntry?.url else { return }
            pin(url)
        }

        @objc private func revealMenuEntry(_ sender: Any?) {
            guard let url = menuEntry?.url else { return }
            reveal(url)
        }

        @objc private func renameMenuEntry(_ sender: Any?) {
            guard let url = menuEntry?.url else { return }
            beginRename(url)
        }

        @objc private func duplicateMenuEntry(_ sender: Any?) {
            guard let url = menuEntry?.url else { return }
            duplicate(url)
        }

        @objc private func trashMenuEntry(_ sender: Any?) {
            guard let url = menuEntry?.url else { return }
            trash(url)
        }

        func outlineView(
            _ outlineView: NSOutlineView, pasteboardWriterForItem item: Any
        ) -> NSPasteboardWriting? {
            guard let entry = item as? ProjectEntry else { return nil }
            let pasteboardItem = NSPasteboardItem()
            pasteboardItem.setString(entry.url.absoluteString, forType: .fileURL)
            return pasteboardItem
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            validateDrop info: NSDraggingInfo,
            proposedItem item: Any?,
            proposedChildIndex index: Int
        ) -> NSDragOperation {
            guard let source = draggedURL(from: info),
                  let destination = dropDirectory(for: item),
                  destination != source,
                  !ProjectFiles.isDescendant(destination, of: source) else { return [] }
            let movedURL = destination.appendingPathComponent(source.lastPathComponent)
            guard movedURL != source,
                  !FileManager.default.fileExists(atPath: movedURL.path) else { return [] }
            return .move
        }

        func outlineView(
            _ outlineView: NSOutlineView,
            acceptDrop info: NSDraggingInfo,
            item: Any?,
            childIndex: Int
        ) -> Bool {
            guard let source = draggedURL(from: info),
                  let destination = dropDirectory(for: item) else { return false }
            return move(source, destination)
        }

        private func draggedURL(from info: NSDraggingInfo) -> URL? {
            guard let string = info.draggingPasteboard.pasteboardItems?.first?
                .string(forType: .fileURL),
                  let url = URL(string: string),
                  let root else { return nil }
            let standardized = url.standardizedFileURL
            return standardized == root || ProjectFiles.isDescendant(standardized, of: root)
                ? standardized : nil
        }

        private func dropDirectory(for item: Any?) -> URL? {
            guard let root else { return nil }
            guard let entry = item as? ProjectEntry else { return root }
            return entry.children == nil ? entry.url.deletingLastPathComponent() : entry.url
        }

        func restoreSelectionAndBeginRename() {
            if let selectedURL,
               let entry = entries.flattened.first(where: { $0.url == selectedURL }),
               let row = outline?.row(forItem: entry), row >= 0,
               outline?.selectedRow != row {
                outline?.selectRowIndexes(
                    IndexSet(integer: row), byExtendingSelection: false
                )
            }
            guard renameRequest != handledRenameRequest else { return }
            handledRenameRequest = renameRequest
            if let renameRequest {
                Task { @MainActor [weak self] in
                    await Task.yield()
                    guard self?.renameRequest == renameRequest else { return }
                    self?.beginRename(renameRequest)
                }
            }
        }

        func beginRename(_ url: URL) {
            guard let outline,
                  let entry = entries.flattened.first(where: { $0.url == url }) else { return }
            expandedPaths.insert(url.deletingLastPathComponent().path)
            outline.expandItem(
                entries.flattened.first(where: {
                    $0.url == url.deletingLastPathComponent()
                })
            )
            let row = outline.row(forItem: entry)
            guard row >= 0 else { return }
            outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: true)
                as? NSTableCellView,
               let field = cell.textField {
                field.isEditable = true
                field.isSelectable = true
                renamingURL = url
                renamingIsDirectory = entry.children != nil
                outline.window?.makeFirstResponder(outline)
                outline.editColumn(0, row: row, with: nil, select: true)
            }
        }

        static func basenameSelectionRange(for name: String) -> NSRange {
            let length = (name as NSString).length
            var extensionLength = 0
            for suffix in ["spec.yaml", "spec.yml"] {
                if name.lowercased().hasSuffix(".\(suffix)") {
                    extensionLength = (suffix as NSString).length + 1
                    break
                }
            }
            if extensionLength == 0 {
                let pathExtension = URL(fileURLWithPath: name).pathExtension
                extensionLength = pathExtension.isEmpty
                    ? 0
                    : (pathExtension as NSString).length + 1
            }
            return NSRange(location: 0, length: max(0, length - extensionLength))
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
    @State private var hovered = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
            Capsule()
                .fill(Color.secondary.opacity(hovered ? 0.9 : 0.55))
                .frame(
                    width: axis == .horizontal ? 2 : 24,
                    height: axis == .vertical ? 2 : 24
                )
        }
            .frame(
                width: axis == .horizontal ? 8 : nil,
                height: axis == .vertical ? 8 : nil
            )
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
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
        guard let textView = scroll.documentView as? PlainNSTextView else { return }
        context.coordinator.isUpdating = true
        if textView.string != text {
            textView.string = text
        }
        if Double(textView.font?.pointSize ?? 0) != fontSize {
            textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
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
                    Text(document.displayName)
                        .italic(document.isPreview)
                    if !document.diskStatus.isEmpty {
                        Image(systemName: "exclamationmark.triangle")
                            .help(document.diskStatus)
                    }
                }
            }
            .buttonStyle(.plain)
            .help(document.url?.path ?? document.displayName)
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
        if document.language.name == "YAML" {
            theme.fieldColour = theme.textColour
            theme.numberColour = theme.textColour
        }
        return theme
    }
}
