import AppKit
import CodeEditorView
import Combine
import Foundation
import LanguageSupport
import StudioCore

enum ConsoleMode: String, CaseIterable {
    case run = "Run"
    case console = "Console"
}

struct RunSnapshot {
    let url: URL
    let source: String
    let result: ScriptRun
    let standardInput: String
}

enum WorkspaceDataGroups {
    static func group(
        _ symbols: [StudioSymbol]
    ) -> [(url: URL, symbols: [StudioSymbol])] {
        Dictionary(grouping: symbols, by: \.url)
            .map {
                (
                    url: $0.key,
                    symbols: $0.value.sorted {
                        $0.line == $1.line ? $0.column < $1.column : $0.line < $1.line
                    }
                )
            }
            .sorted { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
    }
}

@MainActor
final class OpenDocument: ObservableObject, Identifiable {
    let id: URL
    @Published var text: String
    @Published var position = CodeEditor.Position()
    @Published var messages: Set<TextLocated<Message>> = []
    @Published var diskStatus = ""
    @Published var isPreview = false
    private(set) var savedData: Data
    private(set) var savedText: String
    private(set) var hasBOM: Bool
    let language: LanguageConfiguration
    let languageService: SigilsLanguageService?
    private var definitionCancellable: AnyCancellable?

    var isDirty: Bool { text != savedText }
    var currentLine: Int {
        let offset = min(position.selections.first?.location ?? 0, (text as NSString).length)
        let prefix = (text as NSString).substring(to: offset)
        return prefix.reduce(into: 1) { line, character in
            if character == "\n" { line += 1 }
        }
    }

    init(url: URL, data: Data) throws {
        let decoded = try ProjectFiles.decode(data, from: url)
        id = url
        text = decoded.text
        savedText = decoded.text
        savedData = data
        hasBOM = decoded.hasBOM
        if SigilsLanguage.supportedExtensions.contains(url.pathExtension.lowercased()) {
            let service = SigilsLanguageService(sourceID: url.path)
            languageService = service
            language = SigilsLanguage.configuration(service: service)
        } else {
            languageService = nil
            language = .none
        }
    }

    func acceptSaved(_ data: Data) {
        savedData = data
        savedText = text
        diskStatus = ""
    }

    func reload(_ data: Data) throws {
        let decoded = try ProjectFiles.decode(data, from: id)
        text = decoded.text
        savedText = decoded.text
        savedData = data
        hasBOM = decoded.hasBOM
        messages = []
        diskStatus = ""
    }

    func observeDefinitionNavigation(_ navigate: @escaping @MainActor (StudioSymbol) -> Void) {
        definitionCancellable = languageService?.definitionRequests.sink { symbol in
            Task { @MainActor in navigate(symbol) }
        }
    }
}

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var entries: [ProjectEntry] = []
    @Published private(set) var documents: [OpenDocument] = []
    @Published var activeID: URL?
    @Published var error: String?
    @Published var consoleMode: ConsoleMode = .run
    @Published private(set) var lastRun: RunSnapshot?
    @Published private(set) var runOutputCleared = false
    @Published private(set) var isRunning = false
    @Published private(set) var isAwaitingRunInput = false
    @Published private(set) var consoleTranscript = ""
    @Published private(set) var consoleResult: ScriptRun?
    @Published private(set) var isConsoleRunning = false
    @Published var consoleInput = ""
    @Published private(set) var editorFontSize: Double
    @Published private(set) var debugSnapshot: StudioDebugSnapshot?
    @Published private(set) var debugURL: URL?
    @Published private(set) var isDebugRunning = false
    private(set) var debugSource: String?
    private var runtime: StudioRuntime?
    private var runIO: StudioRunIO?
    private var runTask: Task<Void, Never>?
    private var activeRunInput = ""
    private var debugSession: StudioDebugSession?
    private var debugTask: Task<Void, Never>?
    private var debugHighlightURL: URL?
    @Published private(set) var projectSymbols: [StudioSymbol] = []
    @Published private(set) var modules: [StudioModule] = []
    @Published private(set) var importedModules: Set<String> = []
    @Published private(set) var moduleErrors: [String] = []
    @Published private(set) var indexErrors: [String] = []
    @Published private(set) var isIndexing = false
    private var indexTask: Task<Void, Never>?
    private var moduleIndexTask: Task<Void, Never>?
    private var projectModificationDates: [URL: Date] = [:]
    private var documentSubscriptions: [URL: AnyCancellable] = [:]

    var activeDocument: OpenDocument? { documents.first { $0.id == activeID } }
    var definitionSymbols: [StudioSymbol] {
        projectSymbols.filter { symbol in
            switch symbol.kind {
            case .function, .struct, .method, .module:
                return true
            case .keyword, .operator, .variable:
                return false
            }
        }
    }
    var canRun: Bool {
        guard let document = activeDocument else { return false }
        return !isRunning && SigilsLanguage.supportedExtensions.contains(document.id.pathExtension.lowercased())
    }
    var canStartDebug: Bool {
        canRun && !isDebugRunning
    }
    var canStopDebug: Bool { debugSession != nil || isDebugRunning }
    var canStopRun: Bool { isRunning }
    var debugIsStale: Bool {
        guard let debugURL, let document = documents.first(where: { $0.id == debugURL }) else {
            return debugURL != nil
        }
        return document.text != debugSource
    }
    var canStepDebug: Bool {
        debugSession != nil && !isDebugRunning && !debugIsStale &&
            debugSnapshot?.isFinished == false
    }
    var canStepIntoDebug: Bool { canStepDebug }
    var canStepOutDebug: Bool { canStepDebug && (debugSnapshot?.depth ?? 0) > 0 }

    private enum PreferenceKey {
        static let editorFontSize = "SigilsStudio.editorFontSize"
        static let projectURL = "SigilsStudio.projectURL"
        static let openDocuments = "SigilsStudio.openDocuments"
        static let activeDocument = "SigilsStudio.activeDocument"
    }

    init() {
        let storedEditorSize = UserDefaults.standard.double(forKey: PreferenceKey.editorFontSize)
        editorFontSize = storedEditorSize == 0 ? 13 : storedEditorSize
        restorePreviousWorkspace()
    }

    func increaseEditorFont() {
        setEditorFont(editorFontSize + 1)
    }

    func decreaseEditorFont() {
        setEditorFont(editorFontSize - 1)
    }

    private func setEditorFont(_ value: Double) {
        editorFontSize = min(24, max(9, value))
        UserDefaults.standard.set(editorFontSize, forKey: PreferenceKey.editorFontSize)
    }

    func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProject(url)
    }

    func openFromFinder(_ url: URL) {
        let url = url.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            error = "Unable to open \(url.lastPathComponent): the file no longer exists."
            return
        }
        if isDirectory.boolValue {
            openProject(url)
            return
        }
        let projectURL = url.deletingLastPathComponent()
        if root == nil || url.path.hasPrefix(root?.path.appending("/") ?? "") == false {
            openProject(projectURL)
        }
        guard root != nil else { return }
        open(url, pinned: true)
    }

    func openProject(_ url: URL) {
        do {
            let newEntries = try ProjectFiles.entries(in: url)
            guard resolveUnsavedDocuments() else { return }
            root = url
            entries = newEntries
            moduleIndexTask?.cancel()
            documents = []
            activeID = nil
            stopRun()
            discardDebug()
            runIO = nil
            runTask = nil
            runtime = nil
            consoleTranscript = ""
            consoleResult = nil
            isConsoleRunning = false
            isRunning = false
            projectSymbols = []
            modules = []
            importedModules = []
            moduleErrors = []
            indexErrors = []
            projectModificationDates = [:]
            error = nil
            persistWorkspace()
            reindexProject()
        } catch {
            self.error = "Unable to open project: \(error.localizedDescription)"
        }
    }

    func refresh() {
        guard let root else { return }
        do {
            let updated = try ProjectFiles.entries(in: root)
            if updated != entries {
                entries = updated
                reindexProject()
            } else if projectIndexChanged() {
                reindexProject()
            }
            for document in documents {
                if !FileManager.default.fileExists(atPath: document.id.path) {
                    document.diskStatus = "File missing"
                } else {
                    let data = try Data(contentsOf: document.id)
                    document.diskStatus = data == document.savedData ? "" : "Changed on disk"
                }
            }
        } catch {
            self.error = "Unable to refresh project: \(error.localizedDescription)"
        }
    }

    func open(_ url: URL, pinned: Bool = true) {
        let url = url.standardizedFileURL
        if documents.contains(where: { $0.id == url }) {
            if pinned { pin(documentAt: url) }
            activate(url)
            return
        }
        do {
            let document = try OpenDocument(url: url, data: Data(contentsOf: url))
            if !pinned, let previewIndex = documents.firstIndex(where: \.isPreview) {
                let replaced = documents[previewIndex]
                documentSubscriptions[replaced.id] = nil
                documents[previewIndex] = document
            } else {
                documents.append(document)
            }
            document.isPreview = !pinned
            observePreviewPinning(for: document)
            document.observeDefinitionNavigation { [weak self] symbol in
                self?.navigate(to: symbol)
            }
            activeID = url
            persistWorkspace()
            applyProjectSymbols()
            refreshModuleCatalog()
            refreshImportedModules()
            error = nil
        } catch {
            self.error = "Unable to open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func preview(_ url: URL) {
        open(url, pinned: false)
    }

    func activate(_ url: URL) {
        activeID = url
        persistWorkspace()
        refreshModuleCatalog()
        refreshImportedModules()
    }

    func activatePreviousDocument() {
        cycleDocument(by: -1)
    }

    func activateNextDocument() {
        cycleDocument(by: 1)
    }

    func indentActiveDocument() {
        updateActiveSelection(indenting: true)
    }

    func outdentActiveDocument() {
        updateActiveSelection(indenting: false)
    }

    private func pin(documentAt url: URL) {
        documents.first(where: { $0.id == url })?.isPreview = false
        persistWorkspace()
    }

    private func cycleDocument(by offset: Int) {
        guard !documents.isEmpty else { return }
        let current = documents.firstIndex { $0.id == activeID } ?? 0
        let next = (current + offset + documents.count) % documents.count
        activate(documents[next].id)
    }

    private func updateActiveSelection(indenting: Bool) {
        guard let document = activeDocument else { return }
        let text = document.text as NSString
        let selection = document.position.selections.first
            ?? NSRange(location: 0, length: 0)
        let start = min(max(0, selection.location), text.length)
        let end = min(start + max(0, selection.length), text.length)
        let lineStart = text.lineRange(for: NSRange(location: start, length: 0)).location
        let includesFollowingLine = selection.length > 0
            && end > start
            && end == text.lineRange(for: NSRange(location: end, length: 0)).location
        let rangeEnd = includesFollowingLine ? end : text.lineRange(
            for: NSRange(location: end, length: 0)
        ).upperBound
        let range = NSRange(location: lineStart, length: rangeEnd - lineStart)
        let lines = (text.substring(with: range) as NSString)
            .components(separatedBy: "\n")
        let trailingNewline = range.length > 0
            && (text.substring(with: NSRange(location: range.upperBound - 1, length: 1))
                == "\n")
        let lineCount = lines.count - (trailingNewline ? 1 : 0)
        var deltas: [Int] = []
        var replacementLines: [String] = []
        for (index, line) in lines.enumerated() {
            if index >= lineCount {
                replacementLines.append(line)
                continue
            }
            let replacement: String
            let delta: Int
            if indenting {
                replacement = "  " + line
                delta = 2
            } else if line.hasPrefix("\t") {
                replacement = String(line.dropFirst())
                delta = -1
            } else if line.hasPrefix("  ") {
                replacement = String(line.dropFirst(2))
                delta = -2
            } else if line.hasPrefix(" ") {
                replacement = String(line.dropFirst())
                delta = -1
            } else {
                replacement = line
                delta = 0
            }
            replacementLines.append(replacement)
            deltas.append(delta)
        }
        let replacement = replacementLines.joined(separator: "\n")
        let mutable = NSMutableString(string: text as String)
        mutable.replaceCharacters(in: range, with: replacement)
        document.text = mutable as String

        let firstDelta = deltas.first ?? 0
        let changedSelectionStart = max(lineStart, start + firstDelta)
        let newSelectionLength = max(0, selection.length + deltas.reduce(0, +) - firstDelta)
        document.position.selections = [
            NSRange(location: changedSelectionStart, length: newSelectionLength),
        ]
    }

    private func persistWorkspace() {
        let defaults = UserDefaults.standard
        defaults.set(root?.path, forKey: PreferenceKey.projectURL)
        defaults.set(
            documents.map { ["path": $0.id.path, "preview": $0.isPreview] },
            forKey: PreferenceKey.openDocuments
        )
        defaults.set(activeID?.path, forKey: PreferenceKey.activeDocument)
    }

    private func restorePreviousWorkspace() {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: PreferenceKey.projectURL) else { return }
        let projectURL = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: projectURL.path) else { return }
        do {
            root = projectURL
            entries = try ProjectFiles.entries(in: projectURL)
            let stored = defaults.array(forKey: PreferenceKey.openDocuments) as? [[String: Any]] ?? []
            for item in stored {
                guard let path = item["path"] as? String else { continue }
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                let document = try OpenDocument(url: url, data: Data(contentsOf: url))
                document.isPreview = item["preview"] as? Bool ?? false
                documents.append(document)
            }
            let activePath = defaults.string(forKey: PreferenceKey.activeDocument)
            activeID = documents.first(where: { $0.id.path == activePath })?.id ?? documents.last?.id
            for document in documents {
                observePreviewPinning(for: document)
                document.observeDefinitionNavigation { [weak self] symbol in
                    self?.navigate(to: symbol)
                }
            }
            reindexProject()
        } catch {
            self.error = "Unable to restore the previous workspace: \(error.localizedDescription)"
        }
    }

    private func observePreviewPinning(for document: OpenDocument) {
        documentSubscriptions[document.id] = document.$text
            .dropFirst()
            .sink { [weak self] _ in
                self?.pin(documentAt: document.id)
                self?.refreshImportedModules()
            }
    }

    @discardableResult
    func save(_ document: OpenDocument) -> Bool {
        let data = ProjectFiles.encode(document.text, hasBOM: document.hasBOM)
        return save(document, data: data, expected: document.savedData)
    }

    private func save(_ document: OpenDocument, data: Data, expected: Data?) -> Bool {
        do {
            try ProjectFiles.save(data, to: document.id, expected: expected)
            document.acceptSaved(data)
            updateProjectSymbols(for: document)
            refreshModuleCatalog()
            error = nil
            return true
        } catch ProjectFileError.changed {
            return resolveConflict(document, data: data)
        } catch ProjectFileError.missing {
            return resolveConflict(document, data: data)
        } catch {
            self.error = "Unable to save \(document.id.lastPathComponent): \(error.localizedDescription)"
            return false
        }
    }

    private func resolveConflict(_ document: OpenDocument, data: Data) -> Bool {
        let current: Data?
        do {
            current = FileManager.default.fileExists(atPath: document.id.path)
                ? try Data(contentsOf: document.id) : nil
        } catch {
            self.error = "Unable to check \(document.id.lastPathComponent): \(error.localizedDescription)"
            return false
        }
        let missing = current == nil
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = missing ? "File no longer exists" : "File changed on disk"
        alert.informativeText = missing
            ? "\(document.id.lastPathComponent) was removed or renamed. Recreate it?"
            : "\(document.id.lastPathComponent) was changed outside Studio. Overwrite those changes?"
        alert.addButton(withTitle: missing ? "Recreate" : "Overwrite")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return save(document, data: data, expected: current)
    }

    func close(_ document: OpenDocument) {
        guard resolveUnsaved(document) else { return }
        if debugURL == document.id || debugHighlightURL == document.id { discardDebug() }
        documentSubscriptions[document.id] = nil
        documents.removeAll { $0.id == document.id }
        if activeID == document.id { activeID = documents.last?.id }
        persistWorkspace()
        refreshModuleCatalog()
        refreshImportedModules()
    }

    func runActive() {
        guard canRun, let document = activeDocument else { return }
        discardDebug()
        let url = document.id
        let source = document.text
        let importRoot = url.deletingLastPathComponent()
        let allowsFrontmatter = url.pathExtension.lowercased() == "rune"
        let runtime = StudioRuntime(
            importRoot: importRoot, sourceURL: url, allowsFrontmatter: allowsFrontmatter
        )
        let io = StudioRunIO(
            output: { [weak self] output in
                Task { @MainActor in self?.appendRunOutput(output) }
            },
            standardError: { [weak self] output in
                Task { @MainActor in self?.appendRunStandardError(output) }
            },
            inputState: { [weak self] awaitingInput in
                Task { @MainActor in self?.setAwaitingRunInput(awaitingInput) }
            }
        )
        self.runtime = runtime
        self.runIO = io
        isRunning = true
        isAwaitingRunInput = false
        activeRunInput = ""
        consoleMode = .run
        consoleTranscript = ""
        lastRun = nil
        runOutputCleared = false
        runTask = Task {
            let result = await runtime.run(source, io: io)
            guard self.runtime === runtime else { return }
            lastRun = RunSnapshot(
                url: url, source: source, result: result, standardInput: activeRunInput
            )
            consoleResult = result
            appendRunOutput(
                String(result.output.dropFirst(io.flushedOutput.count))
            )
            appendRunStandardError(
                String(result.standardError.dropFirst(io.flushedStandardError.count))
            )
            if io.isCancelled {
                consoleTranscript += "\n[Run stopped]\n"
            }
            runIO = nil
            runTask = nil
            isAwaitingRunInput = false
            isRunning = false
        }
    }

    func submitRunInput() {
        guard isAwaitingRunInput, let runIO else { return }
        let line = consoleInput
        guard runIO.submit(line) else { return }
        activeRunInput += line + "\n"
        consoleInput = ""
        consoleTranscript += "\(line)\n"
    }

    func endRunInput() {
        guard isAwaitingRunInput, let runIO else { return }
        runIO.endInput()
        consoleInput = ""
        consoleTranscript += "[EOF]\n"
        isAwaitingRunInput = false
    }

    func stopRun() {
        guard isRunning, let runIO else { return }
        runIO.cancel()
        runTask?.cancel()
        isAwaitingRunInput = false
        isRunning = false
    }

    func startDebug() {
        guard canStartDebug, let document = activeDocument else { return }
        discardDebug()
        let session = StudioDebugSession(
            source: document.text,
            importRoot: document.id.deletingLastPathComponent(),
            sourceURL: document.id,
            allowsFrontmatter: document.id.pathExtension.lowercased() == "rune"
        )
        debugSession = session
        debugURL = document.id
        debugSource = document.text
        debugSnapshot = nil
        consoleMode = .run
        runOutputCleared = false
        isDebugRunning = true
        debugTask = Task {
            publishDebug(await session.snapshot(), from: session)
        }
    }

    func stepDebug() {
        advanceDebug { await $0.step() }
    }

    func stepIntoDebug() {
        advanceDebug { await $0.stepInto() }
    }

    func stepOutDebug() {
        advanceDebug { await $0.stepOut() }
    }

    func continueDebug() {
        advanceDebug { await $0.continueExecution() }
    }

    func runDebugToCursor() {
        guard let line = activeDocument?.currentLine else { return }
        advanceDebug { await $0.runToLine(line) }
    }

    func stopDebug() {
        debugTask?.cancel()
        debugTask = nil
        clearDebugHighlight()
        debugSession = nil
        isDebugRunning = false
    }

    func discardDebug() {
        stopDebug()
        debugURL = nil
        debugSource = nil
        debugSnapshot = nil
    }

    func navigate(to symbol: StudioSymbol) {
        open(symbol.url)
        guard let document = documents.first(where: { $0.id == symbol.url }) else { return }
        document.position = CodeEditor.Position(
            selections: [symbol.range],
            verticalScrollPosition: 0
        )
        activeID = symbol.url
        persistWorkspace()
    }

    func navigateToDiagnostic(_ result: ScriptRun) {
        guard let url = result.diagnosticURL,
              let line = result.diagnosticLine,
              let column = result.diagnosticColumn else { return }
        open(url)
        guard let document = documents.first(where: { $0.id == url }) else { return }
        let location = locationOffset(
            line: line, column: column, in: document.text
        )
        document.position = CodeEditor.Position(
            selections: [NSRange(location: location, length: 0)],
            verticalScrollPosition: diagnosticScrollOffset(for: line)
        )
        activeID = document.id
        persistWorkspace()
    }

    func diagnosticScrollOffset(for line: Int) -> Double {
        let lineHeight = editorFontSize * 1.35
        return max(0, (Double(line - 1) * lineHeight) - (lineHeight * 3))
    }

    private func locationOffset(line: Int, column: Int, in text: String) -> Int {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard line > 0, line <= lines.count else { return (text as NSString).length }
        let prefix = lines.prefix(line - 1).reduce(0) {
            $0 + ($1 as NSString).length + 1
        }
        let current = lines[line - 1]
        let columnEnd = current.index(
            current.startIndex,
            offsetBy: min(max(0, column - 1), current.count)
        )
        return prefix + String(current[..<columnEnd]).utf16.count
    }

    private func reindexProject() {
        guard let root else { return }
        indexTask?.cancel()
        isIndexing = true
        indexTask = Task {
            let result = await Task.detached {
                ProjectSymbolIndex.build(at: root)
            }.value
            guard !Task.isCancelled, self.root == root else { return }
            projectSymbols = result.symbols
            projectModificationDates = result.modificationDates
            applyProjectSymbols()
            indexErrors = result.errors
            isIndexing = false
            refreshModuleCatalog()
        }
    }

    private func refreshModuleCatalog() {
        guard let root else {
            modules = []
            moduleErrors = []
            return
        }
        let importRoot = activeDocument?.id.deletingLastPathComponent() ?? root
        moduleIndexTask?.cancel()
        moduleIndexTask = Task {
            let result = await Task.detached {
                ProjectModuleIndex.build(at: importRoot)
            }.value
            guard !Task.isCancelled, self.root == root,
                  self.activeDocument?.id.deletingLastPathComponent() == importRoot else { return }
            modules = result.modules
            moduleErrors = result.errors
        }
    }

    private func refreshImportedModules() {
        importedModules = activeDocument.map {
            ProjectModuleIndex.imports(in: $0.text)
        } ?? []
    }

    private func updateProjectSymbols(for document: OpenDocument) {
        guard root != nil, SigilsLanguage.supportedExtensions.contains(
            document.id.pathExtension.lowercased()
        ) else { return }
        projectSymbols.removeAll { $0.url == document.id }
        projectSymbols.append(contentsOf: ProjectSymbolIndex.scan(document.text, url: document.id))
        projectSymbols.sort {
            if $0.name != $1.name {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.id < $1.id
        }
        if let values = try? document.id.resourceValues(forKeys: [.contentModificationDateKey]) {
            projectModificationDates[document.id.standardizedFileURL] = values.contentModificationDate
        }
        applyProjectSymbols()
    }

    private func applyProjectSymbols() {
        guard let root else { return }
        for document in documents {
            document.languageService?.setProjectSymbols(projectSymbols, completionRoot: root)
        }
    }

    private func projectIndexChanged() -> Bool {
        for (url, previous) in projectModificationDates {
            guard let current = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate else {
                return true
            }
            if current != previous { return true }
        }
        return false
    }

    private func clearDebugHighlight() {
        if let debugHighlightURL,
           let document = documents.first(where: { $0.id == debugHighlightURL }) {
            do { try document.languageService?.setExecutionLine(nil) }
            catch { self.error = "Unable to clear execution position: \(error.localizedDescription)" }
        }
        debugHighlightURL = nil
    }

    private func advanceDebug(
        _ advance: @escaping @Sendable (StudioDebugSession) async -> StudioDebugSnapshot
    ) {
        guard canStepDebug, let session = debugSession else { return }
        isDebugRunning = true
        debugTask = Task {
            let snapshot = await advance(session)
            publishDebug(snapshot, from: session)
        }
    }

    private func publishDebug(
        _ snapshot: StudioDebugSnapshot, from session: StudioDebugSession
    ) {
        guard self.debugSession === session else { return }
        debugSnapshot = snapshot
        isDebugRunning = false
        guard let debugURL else { return }
        let sourceURL = snapshot.sourceURL ?? debugURL
        if documents.allSatisfy({ $0.id != sourceURL }) {
            open(sourceURL)
        }
        guard let document = documents.first(where: { $0.id == sourceURL }) else { return }
        if debugHighlightURL != sourceURL { clearDebugHighlight() }
        do {
            try document.languageService?.setExecutionLine(snapshot.failureLine ?? snapshot.nextLine)
            debugHighlightURL = sourceURL
            activate(sourceURL)
            error = nil
        } catch {
            self.error = "Unable to update execution position: \(error.localizedDescription)"
        }
    }

    func submitConsole() {
        if isAwaitingRunInput {
            submitRunInput()
            return
        }
        guard debugSession == nil, let runtime, !isConsoleRunning, !isRunning,
              !consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let source = consoleInput
        consoleMode = .console
        consoleInput = ""
        consoleTranscript += "> \(source)\n"
        isConsoleRunning = true
        Task {
            let result = await runtime.evaluate(source)
            guard self.runtime === runtime else { return }
            consoleTranscript += result.output
            consoleTranscript += result.notices
            if let diagnostic = result.diagnostic { consoleTranscript += "\(diagnostic)\n" }
            consoleResult = result
            isConsoleRunning = false
        }
    }

    func clearConsole() {
        if consoleMode == .console {
            consoleTranscript = ""
        } else {
            runOutputCleared = true
        }
    }

    private func appendRunOutput(_ output: String) {
        guard isRunning, !output.isEmpty else { return }
        consoleTranscript += output
    }

    private func appendRunStandardError(_ output: String) {
        guard isRunning, !output.isEmpty else { return }
        consoleTranscript += output
    }

    private func setAwaitingRunInput(_ awaitingInput: Bool) {
        guard isRunning else { return }
        isAwaitingRunInput = awaitingInput
    }

    func resetConsole() {
        guard let lastRun, !isConsoleRunning, !isRunning else { return }
        let runtime = StudioRuntime(
            importRoot: lastRun.url.deletingLastPathComponent(),
            sourceURL: lastRun.url,
            allowsFrontmatter: lastRun.url.pathExtension.lowercased() == "rune"
        )
        self.runtime = runtime
        consoleTranscript = ""
        consoleResult = nil
        isConsoleRunning = true
        Task {
            let result = await runtime.run(
                lastRun.source, standardInput: lastRun.standardInput
            )
            guard self.runtime === runtime else { return }
            consoleResult = result
            isConsoleRunning = false
        }
    }

    func resolveUnsavedDocuments() -> Bool {
        for document in documents where document.isDirty {
            guard resolveUnsaved(document) else { return false }
        }
        return true
    }

    private func resolveUnsaved(_ document: OpenDocument) -> Bool {
        guard document.isDirty else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Save changes to \(document.id.lastPathComponent)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save(document)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
}
