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
            CommandMenu("View") {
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
            if workspace.isRunning || workspace.isDebugRunning {
                ProgressView()
                    .controlSize(.small)
                    .help(workspace.isDebugRunning ? "Debugging" : "Running")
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
            List {
                OutlineGroup(workspace.entries, children: \.children) { entry in
                    if entry.children != nil {
                        Label(entry.url.lastPathComponent, systemImage: "folder")
                    } else {
                        Label(entry.url.lastPathComponent, systemImage: "doc.text")
                            .lineLimit(1)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                workspace.preview(entry.url)
                            }
                            .onTapGesture(count: 2) {
                                workspace.open(entry.url, pinned: true)
                            }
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
            }
        }
        .frame(height: 28)
    }

    private struct REPLView: View {
        @ObservedObject var workspace: WorkspaceModel

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Label("Debug Console", systemImage: "terminal")
                        .fontWeight(.medium)
                    Spacer()
                    Button("Reset to Run", action: workspace.resetConsole)
                        .disabled(
                            workspace.lastRun == nil || workspace.debugURL != nil ||
                            workspace.isConsoleRunning || workspace.isRunning
                        )
                    Button("Clear") {
                        workspace.consoleMode = .console
                        workspace.clearConsole()
                    }
                }
                .padding(8)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(workspace.consoleTranscript)
                            if workspace.isConsoleRunning {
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
                }
                Divider()
                HStack(alignment: .bottom) {
                    PlainTextInput(
                        text: $workspace.consoleInput
                    )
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

    private enum InspectorMode: String, CaseIterable {
        case runtime = "Runtime"
        case data = "Data"
    }

    private struct RuntimeInspector: View {
        @ObservedObject var workspace: WorkspaceModel
        @State private var mode: InspectorMode = .runtime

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
                Group {
                    switch mode {
                    case .runtime:
                        RuntimeView(workspace: workspace, result: result)
                    case .data:
                        RuntimeDataExplorer(workspace: workspace, result: result)
                    }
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
                                RuntimeValue(text: entry.text, kind: entry.kind)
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
                            if workspace.isRunning || workspace.isDebugRunning {
                                Label(workspace.isDebugRunning ? "Stepping..." : "Running...",
                                      systemImage: "play.fill")
                                    .foregroundStyle(.secondary)
                            } else if let result, !workspace.runOutputCleared {
                                if !result.output.isEmpty { Text(result.output) }
                                if !result.notices.isEmpty {
                                    Text(result.notices).foregroundStyle(.secondary)
                                }
                                if let diagnostic = result.diagnostic {
                                    Label(diagnostic, systemImage: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.red)
                                }
                                if result.output.isEmpty,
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

    private struct RuntimeDataExplorer: View {
        @ObservedObject var workspace: WorkspaceModel
        let result: ScriptRun?

        var body: some View {
            List {
                DisclosureGroup {
                    if let bindings = result?.bindings, !bindings.isEmpty {
                        ForEach(bindings, id: \.name) { entry in
                            RuntimeDataRow(name: entry.name, detail: entry.text, kind: entry.kind)
                        }
                    } else {
                        Text("No bindings").foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Bindings (\(result?.bindings.count ?? 0))", systemImage: "folder")
                }

                DisclosureGroup {
                    if let types = result?.types, !types.isEmpty {
                        ForEach(types.indices, id: \.self) { index in
                            let entry = types[index]
                            RuntimeDataRow(name: entry.name, detail: entry.detail, kind: entry.kind)
                            ForEach(entry.members, id: \.self) { member in
                                Label(member, systemImage: "doc")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 14)
                            }
                        }
                    } else {
                        Text("No runtime definitions").foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Types & Functions (\(result?.types.count ?? 0))", systemImage: "folder")
                }

                DisclosureGroup {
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
                        DisclosureGroup {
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
            }
        }

        private var symbolsByFile: [(url: URL, symbols: [StudioSymbol])] {
            Dictionary(grouping: workspace.projectSymbols, by: \.url)
                .map { (url: $0.key, symbols: $0.value.sorted { $0.line == $1.line ? $0.column < $1.column : $0.line < $1.line }) }
                .sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        }
    }

    private struct RuntimeDataRow: View {
        let name: String
        let detail: String
        let kind: String

        var body: some View {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(.body, design: .monospaced))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(kind).font(.caption2).foregroundStyle(.tertiary)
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

        let scroll = NSScrollView()
        scroll.drawsBackground = true
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView,
              (textView.string != text || Double(textView.font?.pointSize ?? 0) != fontSize) else { return }
        context.coordinator.isUpdating = true
        textView.string = text
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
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
        guard event.modifierFlags.contains(.command),
              event.keyCode == 36 else {
            super.keyDown(with: event)
            return
        }
        super.keyDown(with: event)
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
