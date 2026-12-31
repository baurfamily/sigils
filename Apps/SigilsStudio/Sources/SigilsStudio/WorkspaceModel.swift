import AppKit
import CodeEditorView
import Combine
import Foundation
import LanguageSupport
import SigilsSpecRunner
import StudioCore
import Yams

struct ProjectTestCase: Identifiable {
    enum Status {
        case notRun
        case passed
        case failed
    }

    let id: String
    let url: URL
    let document: Int
    let line: Int
    let name: String
    let lowConfidence: Bool
    let status: Status
    let detail: String?
    let comparisons: [SpecComparison]
}

enum ConsoleMode: String, CaseIterable {
    case run = "Run"
    case console = "Console"
    case tests = "Tests"
}

enum StudioDocumentFormat: CaseIterable {
    case sigils
    case rune
    case spec
    case other

    static var creatable: [Self] { [.sigils, .rune, .spec] }

    var pathExtension: String {
        switch self {
        case .sigils: "sigils"
        case .rune: "rune"
        case .spec: "spec.yml"
        case .other: ""
        }
    }

    var displayName: String {
        switch self {
        case .sigils: "Sigils Program"
        case .rune: "Rune Library"
        case .spec: "Sigils Spec"
        case .other: "Other"
        }
    }

    var untitledName: String {
        "Untitled." + pathExtension
    }

    var template: String {
        switch self {
        case .sigils, .other:
            ""
        case .rune:
            """
            ---
            description: Describe this rune.
            usage: "1 !module:identity"
            ---

            {:identity<1
              ->value
              value
            }>1
            """
        case .spec:
            """
            name: describes the behavior
            commentary: |
              Explain what this example verifies and why the expectation is useful.
            code: |
              1 2 +
            output:
            stack: [3]
            """
        }
    }

    static func from(_ url: URL) -> Self {
        let name = url.lastPathComponent.lowercased()
        if url.pathExtension.lowercased() == "sigils" { return .sigils }
        if url.pathExtension.lowercased() == "rune" { return .rune }
        if name.hasSuffix(".spec.yml") || name.hasSuffix(".spec.yaml") { return .spec }
        return .other
    }

    func replacingExtension(in url: URL) -> URL {
        guard pathExtension.isEmpty == false else { return url }
        let name = url.lastPathComponent.lowercased()
        var base = url.deletingLastPathComponent().appendingPathComponent(
            url.deletingPathExtension().lastPathComponent
        )
        let knownExtensions = ["sigils", "rune", "spec.yml", "spec.yaml"]
        for current in knownExtensions where name.hasSuffix(".\(current)") {
            base = url.deletingLastPathComponent()
                .appendingPathComponent(String(url.lastPathComponent.dropLast(
                    current.count + 1
                )))
            break
        }
        return url.deletingLastPathComponent().appendingPathComponent(
            base.lastPathComponent + ".\(pathExtension)"
        )
    }
}

@MainActor
private final class SaveFormatAccessory: NSObject {
    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    private weak var panel: NSSavePanel?

    var format: StudioDocumentFormat {
        StudioDocumentFormat.creatable[popup.indexOfSelectedItem]
    }

    init(panel: NSSavePanel, selected format: StudioDocumentFormat) {
        self.panel = panel
        super.init()
        for item in StudioDocumentFormat.creatable {
            popup.addItem(withTitle: item.displayName)
        }
        popup.selectItem(at: max(
            0, StudioDocumentFormat.creatable.firstIndex(of: format) ?? 0
        ))
        popup.target = self
        popup.action = #selector(formatDidChange)
        formatDidChange()
    }

    @objc private func formatDidChange() {
        guard let panel else { return }
        let currentName = panel.nameFieldStringValue.isEmpty
            ? "Untitled"
            : panel.nameFieldStringValue
        let currentURL = panel.directoryURL?.appendingPathComponent(currentName)
            ?? URL(fileURLWithPath: currentName)
        panel.nameFieldStringValue = format
            .replacingExtension(in: currentURL).lastPathComponent
    }
}

struct RunSnapshot {
    let documentID: URL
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

enum StudioIndentation {
    static func indentation(in source: String, at utf16Offset: Int) -> String {
        let prefix = (source as NSString).substring(
            to: min(max(0, utf16Offset), (source as NSString).length)
        )
        let lineStart = (prefix as NSString).range(of: "\n", options: .backwards).location
        let currentLine = lineStart == NSNotFound
            ? prefix
            : (prefix as NSString).substring(from: lineStart + 1)
        let currentIndent = currentLine.prefix { $0 == " " || $0 == "\t" }.count
        var pending: [SigilsTokenKind] = []
        for token in SigilsTokenization.tokens(in: prefix)
            where NSMaxRange(token.range) <= (prefix as NSString).length {
            switch token.kind {
            case .roundBracketOpen, .squareBracketOpen, .curlyBracketOpen:
                pending.append(token.kind)
            case .roundBracketClose:
                close(.roundBracketOpen, in: &pending)
            case .squareBracketClose:
                close(.squareBracketOpen, in: &pending)
            case .curlyBracketClose:
                close(.curlyBracketOpen, in: &pending)
            case .structuralOperator:
                let spelling = (prefix as NSString).substring(with: token.range)
                if spelling == "#(" || spelling == "#<(" {
                    pending.append(.roundBracketOpen)
                }
            default:
                break
            }
        }
        let structuralIndent = pending.count * 2
        let last = currentLine.last(where: { !$0.isWhitespace })
        let target = if last == ")" || last == "]" || last == "}" {
            structuralIndent
        } else {
            max(currentIndent, structuralIndent)
        }
        return String(repeating: " ", count: target)
    }

    private static func close(
        _ opening: SigilsTokenKind, in pending: inout [SigilsTokenKind]
    ) {
        if let index = pending.lastIndex(of: opening) {
            pending.removeSubrange(index...)
        }
    }

    static func closingIndentation(
        in source: String, at utf16Offset: Int, closing: Character
    ) -> String? {
        let text = source as NSString
        let location = min(max(0, utf16Offset), text.length)
        let prefix = text.substring(to: location)
        let lineStart = text.range(
            of: "\n", options: .backwards,
            range: NSRange(location: 0, length: location)
        ).location
        let linePrefix = lineStart == NSNotFound
            ? prefix
            : text.substring(with: NSRange(
                location: lineStart + 1,
                length: location - lineStart - 1
            ))
        guard linePrefix.allSatisfy({ $0 == " " || $0 == "\t" }) else {
            return nil
        }
        let openingKind: SigilsTokenKind
        switch closing {
        case ")": openingKind = .roundBracketOpen
        case "]": openingKind = .squareBracketOpen
        case "}": openingKind = .curlyBracketOpen
        default: return nil
        }

        var pending: [(kind: SigilsTokenKind, location: Int)] = []
        for token in SigilsTokenization.tokens(in: prefix)
        where NSMaxRange(token.range) <= location {
            switch token.kind {
            case .roundBracketOpen, .squareBracketOpen, .curlyBracketOpen:
                pending.append((token.kind, token.range.location))
            case .roundBracketClose:
                close(.roundBracketOpen, in: &pending)
            case .squareBracketClose:
                close(.squareBracketOpen, in: &pending)
            case .curlyBracketClose:
                close(.curlyBracketOpen, in: &pending)
            case .structuralOperator:
                let spelling = (prefix as NSString).substring(with: token.range)
                if spelling == "#(" || spelling == "#<(" {
                    pending.append((.roundBracketOpen, token.range.location))
                }
            default:
                break
            }
        }
        guard let opening = pending.last, opening.kind == openingKind,
              opening.location
                < (lineStart == NSNotFound ? 0 : lineStart + 1) else {
            return nil
        }
        let openingLineStart = text.range(
            of: "\n", options: .backwards,
            range: NSRange(location: 0, length: opening.location)
        ).location
        let indentationStart = openingLineStart == NSNotFound
            ? 0
            : openingLineStart + 1
        let openingLine = text.substring(with: NSRange(
            location: indentationStart,
            length: opening.location - indentationStart
        ))
        return String(openingLine.prefix { $0 == " " || $0 == "\t" })
    }

    private static func close(
        _ opening: SigilsTokenKind,
        in pending: inout [(kind: SigilsTokenKind, location: Int)]
    ) {
        if let index = pending.lastIndex(where: { $0.kind == opening }) {
            pending.removeSubrange(index...)
        }
    }

    static func backspaceRange(in source: String, at utf16Offset: Int) -> NSRange? {
        let length = (source as NSString).length
        let location = min(max(0, utf16Offset), length)
        guard location > 0 else { return nil }
        let lineStart = (source as NSString).range(
            of: "\n",
            options: .backwards,
            range: NSRange(location: 0, length: location)
        ).location
        let start = lineStart == NSNotFound ? 0 : lineStart + 1
        let prefix = (source as NSString).substring(
            with: NSRange(location: start, length: location - start)
        )
        guard !prefix.isEmpty, prefix.allSatisfy({ $0 == " " || $0 == "\t" }) else {
            return nil
        }

        var column = 0
        var characterStarts: [(location: Int, width: Int)] = []
        var cursor = start
        for character in prefix {
            let width = character == "\t" ? 2 - (column % 2) : 1
            characterStarts.append((cursor, width))
            column += width
            cursor += character.utf16.count
        }
        let target = max(0, ((column - 1) / 2) * 2)
        var removeFrom = start
        var traversed = 0
        for entry in characterStarts {
            if traversed + entry.width > target {
                removeFrom = entry.location
                break
            }
            traversed += entry.width
            removeFrom = entry.location + (source as NSString).substring(
                with: NSRange(location: entry.location, length: 1)
            ).utf16.count
        }
        return NSRange(location: removeFrom, length: location - removeFrom)
    }
}

@MainActor
final class OpenDocument: ObservableObject, Identifiable {
    let id: URL
    @Published var text: String
    @Published private(set) var url: URL?
    @Published var position = CodeEditor.Position()
    @Published var messages: Set<TextLocated<Message>> = []
    @Published var diskStatus = ""
    @Published var isPreview = false
    private(set) var savedData: Data
    private(set) var savedText: String
    private(set) var hasBOM: Bool
    @Published private(set) var language: LanguageConfiguration
    private(set) var languageService: SigilsLanguageService?
    private(set) var format: StudioDocumentFormat
    private var definitionCancellable: AnyCancellable?
    private var definitionNavigation: (@MainActor (StudioSymbol) -> Void)?

    var isDirty: Bool { url == nil || text != savedText }
    var displayName: String { url?.lastPathComponent ?? untitledDisplayName }
    private var untitledDisplayName: String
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
        self.url = url
        text = decoded.text
        savedText = decoded.text
        savedData = data
        hasBOM = decoded.hasBOM
        format = StudioDocumentFormat.from(url)
        untitledDisplayName = url.lastPathComponent
        language = .none
        configureLanguage()
    }

    init(untitled format: StudioDocumentFormat, name: String) {
        let suffix = format.pathExtension
        id = URL(fileURLWithPath: "/SigilsStudio/Untitled/\(UUID().uuidString).\(suffix)")
        url = nil
        self.format = format
        untitledDisplayName = name
        text = format.template
        savedText = ""
        savedData = Data()
        hasBOM = false
        language = .none
        configureLanguage()
    }

    func acceptSaved(_ data: Data) {
        savedData = data
        savedText = text
        diskStatus = ""
    }

    func reload(_ data: Data) throws {
        guard let url else { return }
        let decoded = try ProjectFiles.decode(data, from: url)
        text = decoded.text
        savedText = decoded.text
        savedData = data
        hasBOM = decoded.hasBOM
        messages = []
        diskStatus = ""
    }

    func observeDefinitionNavigation(_ navigate: @escaping @MainActor (StudioSymbol) -> Void) {
        definitionNavigation = navigate
        observeDefinitionNavigation()
    }

    private func observeDefinitionNavigation() {
        definitionCancellable = nil
        guard let definitionNavigation else { return }
        definitionCancellable = languageService?.definitionRequests.sink { symbol in
            Task { @MainActor in definitionNavigation(symbol) }
        }
    }

    func acceptSaved(_ data: Data, at newURL: URL) {
        url = newURL
        format = StudioDocumentFormat.from(newURL)
        configureLanguage()
        acceptSaved(data)
        untitledDisplayName = newURL.lastPathComponent
    }

    func retarget(to newURL: URL) {
        guard url != newURL else { return }
        url = newURL
        format = StudioDocumentFormat.from(newURL)
        configureLanguage()
        untitledDisplayName = newURL.lastPathComponent
    }

    private func configureLanguage() {
        if [.sigils, .rune].contains(format) {
            let sourceID = url?.path ?? id.path
            let service = SigilsLanguageService(sourceID: sourceID)
            languageService = service
            language = SigilsLanguage.configuration(service: service)
        } else if YAMLLanguage.supportedExtensions.contains(id.pathExtension.lowercased()) {
            languageService = nil
            language = YAMLLanguage.configuration(service: YAMLLanguageService())
        } else {
            languageService = nil
            language = .none
        }
        observeDefinitionNavigation()
    }
}

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var entries: [ProjectEntry] = []
    @Published private(set) var documents: [OpenDocument] = []
    @Published var activeID: URL?
    @Published private(set) var navigatorSelection: URL?
    @Published var renameRequest: URL?
    @Published var error: String?
    @Published var consoleMode: ConsoleMode = .run
    @Published private(set) var lastRun: RunSnapshot?
    @Published private(set) var runOutputCleared = false
    @Published private(set) var isRunning = false
    @Published private(set) var isAwaitingRunInput = false
    @Published private(set) var consoleTranscript = ""
    @Published private(set) var consoleResult: ScriptRun?
    @Published private(set) var isConsoleRunning = false
    @Published private(set) var testReport: SpecReport?
    @Published private(set) var testTranscript = ""
    @Published private(set) var isTesting = false
    @Published private(set) var projectTests: [ProjectTestCase] = []
    @Published var consoleInput = ""
    @Published var showsRunWarnings: Bool
    @Published var automaticallyRunsTestsOnSave: Bool
    @Published private(set) var isTestsNavigatorVisible = false
    @Published private(set) var editorFontSize: Double
    @Published private(set) var debugSnapshot: StudioDebugSnapshot?
    @Published private(set) var debugURL: URL?
    @Published private(set) var isDebugRunning = false
    private(set) var debugSource: String?
    private var runtime: StudioRuntime?
    private var runIO: StudioRunIO?
    private var runTask: Task<Void, Never>?
    private var runURL: URL?
    private var testTask: Task<Void, Never>?
    private var automaticTestTask: Task<Void, Never>?
    private var consolePumpTask: Task<Void, Never>?
    private var suppressAutomaticTestsOnSave = false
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
            case .function, .struct, .enum, .method, .module, .error:
                return true
            case .keyword, .operator, .variable:
                return false
            }
        }
    }
    var canRun: Bool {
        guard let document = activeDocument else { return false }
        return !isRunning && !isTesting && [.sigils, .rune].contains(document.format)
    }
    var projectEntryPointURL: URL? {
        root?.appendingPathComponent("invoke.sigils")
    }
    var canRunProject: Bool {
        guard let projectEntryPointURL else { return false }
        return !isRunning && !isTesting
            && FileManager.default.fileExists(atPath: projectEntryPointURL.path)
    }
    var canStartDebug: Bool {
        canRun && !isDebugRunning
    }
    var canStopDebug: Bool { debugSession != nil || isDebugRunning }
    var canStopRun: Bool { isRunning }
    var canSubmitConsole: Bool {
        guard !isTesting, !isConsoleRunning, !isRunning else {
            return false
        }
        if isAwaitingRunInput { return true }
        if debugSession != nil {
            return debugSnapshot != nil && !isDebugRunning
        }
        return activeDocument != nil || runtime != nil
    }
    var canRunProjectTests: Bool {
        root != nil && !isTesting && !isRunning && debugSession == nil
    }
    var debugIsStale: Bool {
        guard let debugURL, let document = documents.first(where: { $0.url == debugURL }) else {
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
        static let showsRunWarnings = "SigilsStudio.showsRunWarnings"
        static let automaticallyRunsTestsOnSave = "SigilsStudio.automaticallyRunsTestsOnSave"
        static let projectURL = "SigilsStudio.projectURL"
        static let openDocuments = "SigilsStudio.openDocuments"
        static let activeDocument = "SigilsStudio.activeDocument"
    }

    init(automaticTestsOnSave: Bool? = nil) {
        let storedEditorSize = UserDefaults.standard.double(forKey: PreferenceKey.editorFontSize)
        editorFontSize = storedEditorSize == 0 ? 13 : storedEditorSize
        let defaults = UserDefaults.standard
        showsRunWarnings = defaults.object(forKey: PreferenceKey.showsRunWarnings) == nil
            ? true
            : defaults.bool(forKey: PreferenceKey.showsRunWarnings)
        automaticallyRunsTestsOnSave = automaticTestsOnSave
            ?? defaults.bool(forKey: PreferenceKey.automaticallyRunsTestsOnSave)
        restorePreviousWorkspace()
    }

    func setShowsRunWarnings(_ value: Bool) {
        showsRunWarnings = value
        UserDefaults.standard.set(value, forKey: PreferenceKey.showsRunWarnings)
    }

    func setAutomaticallyRunsTestsOnSave(_ value: Bool) {
        automaticallyRunsTestsOnSave = value
        UserDefaults.standard.set(value, forKey: PreferenceKey.automaticallyRunsTestsOnSave)
        automaticTestTask?.cancel()
        automaticTestTask = nil
    }

    func setTestsNavigatorVisible(_ value: Bool) {
        isTestsNavigatorVisible = value
        if !value {
            automaticTestTask?.cancel()
            automaticTestTask = nil
        }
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

    func selectNavigatorItem(_ url: URL?) {
        guard navigatorSelection != url else { return }
        navigatorSelection = url
    }

    func newUntitledSigilsFile() {
        newUntitledDocument(.sigils)
    }

    func newUntitledRuneFile() {
        newUntitledDocument(.rune)
    }

    func newUntitledSpecFile() {
        newUntitledDocument(.spec)
    }

    private func newUntitledDocument(_ format: StudioDocumentFormat) {
        let ordinal = 1 + documents.filter { $0.url == nil && $0.format == format }.count
        let name = ordinal == 1 ? "Untitled" : "Untitled \(ordinal)"
        let document = OpenDocument(untitled: format, name: name)
        documents.append(document)
        document.isPreview = false
        observePreviewPinning(for: document)
        document.observeDefinitionNavigation { [weak self] symbol in
            self?.navigate(to: symbol)
        }
        activeID = document.id
        persistWorkspace()
        error = nil
    }

    func newSigilsFileInProject() {
        newFileInProject(.sigils)
    }

    func newRuneFileInProject() {
        newFileInProject(.rune)
    }

    func newSpecFileInProject() {
        newFileInProject(.spec)
    }

    private func newFileInProject(_ format: StudioDocumentFormat) {
        guard let directory = creationDirectory else { return }
        do {
            let url = try ProjectFiles.uniqueURL(
                in: directory, name: "Untitled", pathExtension: format.pathExtension
            )
            try ProjectFiles.createFile(
                at: url, contents: ProjectFiles.encode(format.template, hasBOM: false)
            )
            refresh()
            open(url)
            navigatorSelection = url
            renameRequest = url
        } catch {
            self.error = "Unable to create \(format.untitledName): \(error.localizedDescription)"
        }
    }

    func newFolderInProject() {
        guard let directory = creationDirectory else { return }
        do {
            let url = try ProjectFiles.uniqueURL(in: directory, name: "Untitled Folder")
            try ProjectFiles.createDirectory(at: url)
            refresh()
            navigatorSelection = url
            renameRequest = url
        } catch {
            self.error = "Unable to create folder: \(error.localizedDescription)"
        }
    }

    func requestRename(_ url: URL) {
        navigatorSelection = url
        renameRequest = url
    }

    @discardableResult
    func renameItem(_ url: URL, to name: String) -> Bool {
        guard isInsideProject(url) else { return false }
        do {
            let renamed = try ProjectFiles.rename(url, to: name)
            discardDebugIfAffected(by: url)
            retargetOpenDocuments(from: url, to: renamed)
            refresh()
            navigatorSelection = renamed
            renameRequest = nil
            persistWorkspace()
            error = nil
            return true
        } catch {
            self.error = "Unable to rename \(url.lastPathComponent): \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func moveItem(_ url: URL, to directory: URL) -> Bool {
        guard isInsideProject(url), isInsideProject(directory) else { return false }
        do {
            let moved = try ProjectFiles.move(url, to: directory)
            discardDebugIfAffected(by: url)
            retargetOpenDocuments(from: url, to: moved)
            refresh()
            navigatorSelection = moved
            renameRequest = nil
            persistWorkspace()
            error = nil
            return true
        } catch {
            self.error = "Unable to move \(url.lastPathComponent): \(error.localizedDescription)"
            return false
        }
    }

    func duplicateItem(_ url: URL) {
        guard isInsideProject(url) else { return }
        do {
            let duplicate = try ProjectFiles.duplicate(url)
            refresh()
            navigatorSelection = duplicate
            renameRequest = duplicate
            error = nil
        } catch {
            self.error = "Unable to duplicate \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url.standardizedFileURL])
    }

    func moveToTrash(_ url: URL) {
        guard isInsideProject(url) else { return }
        let affectedDocuments = documents.filter {
            guard let documentURL = $0.url else { return false }
            return documentURL == url || ProjectFiles.isDescendant(documentURL, of: url)
        }
        let hasUnsavedChanges = affectedDocuments.contains(where: \.isDirty)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Move \(url.lastPathComponent) to the Trash?"
        alert.informativeText = hasUnsavedChanges
            ? "Unsaved changes in open documents at this location will be discarded."
            : "You can restore this item from the Trash."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try ProjectFiles.trash(url)
            discardRunIfAffected(by: url)
            discardDebugIfAffected(by: url)
            for document in affectedDocuments {
                documentSubscriptions[document.id] = nil
            }
            let affectedIDs = Set(affectedDocuments.map(\.id))
            documents.removeAll { affectedIDs.contains($0.id) }
            if activeID.map(affectedIDs.contains) == true {
                activeID = documents.last?.id
            }
            navigatorSelection = nil
            refresh()
            persistWorkspace()
            error = nil
        } catch {
            self.error = "Unable to move \(url.lastPathComponent) to the Trash: \(error.localizedDescription)"
        }
    }

    private func isInsideProject(_ url: URL) -> Bool {
        guard let root else {
            error = "Open a project first."
            return false
        }
        let url = url.standardizedFileURL
        let standardizedRoot = root.standardizedFileURL
        guard url == standardizedRoot || ProjectFiles.isDescendant(url, of: standardizedRoot) else {
            error = "The operation must stay inside the open project."
            return false
        }
        return true
    }

    private func retargetOpenDocuments(from source: URL, to destination: URL) {
        let sourceComponents = source.standardizedFileURL.pathComponents
        for document in documents {
            guard let url = document.url else { continue }
            if url == source {
                document.retarget(to: destination)
                continue
            }
            guard ProjectFiles.isDescendant(url, of: source) else { continue }
            let relative = url.pathComponents.dropFirst(sourceComponents.count)
            let newURL = relative.reduce(destination) { $0.appendingPathComponent($1) }
            document.retarget(to: newURL)
        }
    }

    private func discardDebugIfAffected(by source: URL) {
        let affectedURLs = [debugURL, debugHighlightURL, debugSnapshot?.sourceURL].compactMap { $0 }
        if affectedURLs.contains(where: {
            $0 == source || ProjectFiles.isDescendant($0, of: source)
        }) {
            discardDebug()
        }
    }

    private var creationDirectory: URL? {
        guard let root else {
            error = "Open a project before creating a project file."
            return nil
        }
        guard let selected = navigatorSelection else { return root }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: selected.path, isDirectory: &isDirectory)
        else {
            return root
        }
        return isDirectory.boolValue ? selected : selected.deletingLastPathComponent()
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
            refreshProjectTests()
            moduleIndexTask?.cancel()
            documents = []
            activeID = nil
            navigatorSelection = nil
            renameRequest = nil
            testTask?.cancel()
            testTask = nil
            automaticTestTask?.cancel()
            automaticTestTask = nil
            isTesting = false
            testReport = nil
            testTranscript = ""
            stopRun()
            discardDebug()
            runIO = nil
            runTask = nil
            runURL = nil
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
                guard let url = document.url else { continue }
                if !FileManager.default.fileExists(atPath: url.path) {
                    document.diskStatus = "File missing"
                } else {
                    let data = try Data(contentsOf: url)
                    document.diskStatus = data == document.savedData ? "" : "Changed on disk"
                }
            }
        } catch {
            self.error = "Unable to refresh project: \(error.localizedDescription)"
        }
    }

    func open(_ url: URL, pinned: Bool = true) {
        let url = url.standardizedFileURL
        if let existing = documents.first(where: { $0.url == url }) {
            if pinned { pin(documentAt: existing.id) }
            activate(existing.id)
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
            activeID = document.id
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

    func insertIndentedNewlineInActiveDocument() {
        guard let document = activeDocument else { return }
        let source = document.text
        let selection = document.position.selections.first
            ?? NSRange(location: 0, length: 0)
        let sourceLength = (source as NSString).length
        let location = min(max(selection.location, 0), sourceLength)
        let range = NSRange(
            location: location,
            length: min(max(selection.length, 0), sourceLength - location)
        )
        let insertion = "\n" + StudioIndentation.indentation(
            in: source, at: range.location
        )
        let replacement = NSMutableString(string: source)
        replacement.replaceCharacters(in: range, with: insertion)
        document.text = replacement as String
        document.position.selections = [
            NSRange(location: range.location + (insertion as NSString).length, length: 0),
        ]
    }

    func insertClosingDelimiterInActiveDocument(_ closing: Character) -> Bool {
        guard let document = activeDocument else { return false }
        let selection = document.position.selections.first
            ?? NSRange(location: 0, length: 0)
        guard selection.length == 0,
              let indentation = StudioIndentation.closingIndentation(
                in: document.text, at: selection.location, closing: closing
              ) else {
            return false
        }
        let text = document.text as NSString
        let lineStart = text.range(
            of: "\n", options: .backwards,
            range: NSRange(location: 0, length: selection.location)
        ).location
        let start = lineStart == NSNotFound ? 0 : lineStart + 1
        let insertion = indentation + String(closing)
        let replacement = NSMutableString(string: document.text)
        replacement.replaceCharacters(
            in: NSRange(location: start, length: selection.location - start),
            with: insertion
        )
        document.text = replacement as String
        document.position.selections = [
            NSRange(location: start + (insertion as NSString).length, length: 0),
        ]
        return true
    }

    func smartBackspaceInActiveDocument() -> Bool {
        guard let document = activeDocument else { return false }
        let range = document.position.selections.first
            ?? NSRange(location: 0, length: 0)
        guard range.length == 0, let deletion = StudioIndentation.backspaceRange(
            in: document.text, at: range.location
        ) else { return false }
        let text = NSMutableString(string: document.text)
        text.replaceCharacters(in: deletion, with: "")
        document.text = text as String
        document.position.selections = [
            NSRange(location: deletion.location, length: 0),
        ]
        return true
    }

    func moveToBeginningOfLineTextInActiveDocument() -> Bool {
        guard let document = activeDocument,
              let selection = document.position.selections.first,
              selection.length == 0 else { return false }
        let location = min(max(0, selection.location), (document.text as NSString).length)
        let text = document.text as NSString
        let lineBreak = text.range(
            of: "\n",
            options: .backwards,
            range: NSRange(location: 0, length: location)
        ).location
        let lineStart = lineBreak == NSNotFound ? 0 : lineBreak + 1
        let linePrefix = text.substring(
            with: NSRange(location: lineStart, length: location - lineStart)
        )
        let indentation = linePrefix.prefix { $0 == " " || $0 == "\t" }.utf16.count
        let textStart = lineStart + indentation
        let destination = location == textStart ? lineStart : textStart
        document.position.selections = [NSRange(location: destination, length: 0)]
        return true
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
            documents.compactMap { document -> [String: Any]? in
                guard let url = document.url else { return nil }
                return ["path": url.path, "preview": document.isPreview]
            },
            forKey: PreferenceKey.openDocuments
        )
        defaults.set(activeDocument?.url?.path, forKey: PreferenceKey.activeDocument)
    }

    private func restorePreviousWorkspace() {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: PreferenceKey.projectURL) else { return }
        let projectURL = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: projectURL.path) else { return }
        do {
            root = projectURL
            entries = try ProjectFiles.entries(in: projectURL)
            refreshProjectTests()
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
            activeID = documents.first(where: { $0.url?.path == activePath })?.id
                ?? documents.last?.id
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
        guard let url = document.url else {
            return saveAs(document, format: document.format)
        }
        return save(document, data: data, to: url, expected: document.savedData)
    }

    func saveAs(_ document: OpenDocument) {
        _ = saveAs(document, format: document.format == .other ? .sigils : document.format)
    }

    @discardableResult
    private func saveAs(
        _ document: OpenDocument, format: StudioDocumentFormat
    ) -> Bool {
        let panel = NSSavePanel()
        let defaultFormat = StudioDocumentFormat.creatable.contains(format) ? format : .sigils
        let defaultURL = document.url
            ?? URL(fileURLWithPath: defaultFormat.untitledName)
        panel.nameFieldStringValue = defaultFormat.replacingExtension(
            in: defaultURL
        ).lastPathComponent
        panel.directoryURL = document.url?.deletingLastPathComponent()
            ?? root
        panel.canCreateDirectories = true
        let accessory = SaveFormatAccessory(panel: panel, selected: defaultFormat)
        panel.accessoryView = accessory.popup
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return false }
        let normalizedURL = accessory.format.replacingExtension(in: selectedURL)
        if normalizedURL != selectedURL,
           FileManager.default.fileExists(atPath: normalizedURL.path) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Replace \(normalizedURL.lastPathComponent)?"
            alert.informativeText =
                "The selected format uses a different filename extension."
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }
        return saveAs(document, to: normalizedURL, format: accessory.format)
    }

    @discardableResult
    func saveAs(
        _ document: OpenDocument, to selectedURL: URL, format: StudioDocumentFormat
    ) -> Bool {
        let url = format.replacingExtension(in: selectedURL).standardizedFileURL
        if documents.contains(where: { $0 !== document && $0.url == url }) {
            error = "\(url.lastPathComponent) is already open in another tab."
            return false
        }
        let data = ProjectFiles.encode(document.text, hasBOM: document.hasBOM)
        let expected: Data?
        if document.url == url {
            expected = document.savedData
        } else if FileManager.default.fileExists(atPath: url.path) {
            do {
                expected = try Data(contentsOf: url)
            } catch {
                self.error = "Unable to inspect \(url.lastPathComponent): \(error.localizedDescription)"
                return false
            }
        } else {
            expected = nil
        }
        return save(document, data: data, to: url, expected: expected)
    }

    private func save(
        _ document: OpenDocument, data: Data, to url: URL, expected: Data?
    ) -> Bool {
        do {
            try ProjectFiles.save(data, to: url, expected: expected)
            let previousURL = document.url ?? document.id
            if previousURL != url {
                discardDebugIfAffected(by: previousURL)
            }
            document.acceptSaved(data, at: url)
            updateProjectSymbols(for: document)
            refreshModuleCatalog()
            refresh()
            refreshImportedModules()
            refreshProjectTests()
            scheduleAutomaticProjectTests()
            error = nil
            return true
        } catch ProjectFileError.changed {
            return resolveConflict(document, data: data, at: url)
        } catch ProjectFileError.missing {
            return resolveConflict(document, data: data, at: url)
        } catch {
            self.error = "Unable to save \(url.lastPathComponent): \(error.localizedDescription)"
            return false
        }
    }

    private func resolveConflict(
        _ document: OpenDocument, data: Data, at url: URL
    ) -> Bool {
        let current: Data?
        do {
            current = FileManager.default.fileExists(atPath: url.path)
                ? try Data(contentsOf: url) : nil
        } catch {
            self.error = "Unable to check \(url.lastPathComponent): \(error.localizedDescription)"
            return false
        }
        let missing = current == nil
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = missing ? "File no longer exists" : "File changed on disk"
        alert.informativeText = missing
            ? "\(url.lastPathComponent) was removed or renamed. Recreate it?"
            : "\(url.lastPathComponent) was changed outside Studio. Overwrite those changes?"
        alert.addButton(withTitle: missing ? "Recreate" : "Overwrite")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return save(document, data: data, to: url, expected: current)
    }

    func close(_ document: OpenDocument) {
        guard resolveUnsaved(document) else { return }
        if debugURL == document.url || debugHighlightURL == document.url { discardDebug() }
        documentSubscriptions[document.id] = nil
        documents.removeAll { $0.id == document.id }
        if activeID == document.id { activeID = documents.last?.id }
        persistWorkspace()
        refreshModuleCatalog()
        refreshImportedModules()
    }

    func runActive() {
        guard canRun, let document = activeDocument else { return }
        run(
            source: document.text,
            url: document.url ?? document.id,
            documentID: document.id,
            allowsFrontmatter: document.format == .rune
        )
    }

    func runProject() {
        guard canRunProject, let url = projectEntryPointURL else { return }
        do {
            let decoded = try ProjectFiles.decode(Data(contentsOf: url), from: url)
            run(
                source: documents.first(where: { $0.url == url })?.text ?? decoded.text,
                url: url,
                documentID: documents.first(where: { $0.url == url })?.id ?? url,
                allowsFrontmatter: false
            )
        } catch let failure {
            error = "Unable to run \(url.lastPathComponent): \(failure.localizedDescription)"
        }
    }

    private func run(
        source: String, url: URL, documentID: URL, allowsFrontmatter: Bool
    ) {
        discardDebug()
        let runtime = StudioRuntime(
            importRoot: url.deletingLastPathComponent(),
            sourceURL: url,
            allowsFrontmatter: allowsFrontmatter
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
        runURL = url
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
                documentID: documentID, url: url, source: source,
                result: result, standardInput: activeRunInput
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
            startConsolePump(runtime: runtime)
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

    private func discardRunIfAffected(by source: URL) {
        guard let activeRunURL = runURL,
              activeRunURL == source
                || ProjectFiles.isDescendant(activeRunURL, of: source) else { return }
        runIO?.cancel()
        runTask?.cancel()
        runURL = nil
        runIO = nil
        runTask = nil
        runtime = nil
        isRunning = false
        isAwaitingRunInput = false
        lastRun = nil
        consoleResult = nil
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
        let sourceURL = document.url ?? document.id
        let session = StudioDebugSession(
            source: document.text,
            importRoot: sourceURL.deletingLastPathComponent(),
            sourceURL: sourceURL,
            allowsFrontmatter: document.format == .rune
        )
        debugSession = session
        debugURL = sourceURL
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
        guard let document = documents.first(where: { $0.url == symbol.url }) else { return }
        document.position = CodeEditor.Position(
            selections: [symbol.range],
            verticalScrollPosition: 0
        )
        activeID = document.id
        persistWorkspace()
    }

    func navigateToDiagnostic(_ result: ScriptRun) {
        guard let url = result.diagnosticURL,
              let line = result.diagnosticLine,
              let column = result.diagnosticColumn else { return }
        navigateToDiagnostic(url: url, line: line, column: column)
    }

    func navigateToDiagnostic(_ warning: ScriptWarning) {
        guard let url = warning.url else { return }
        navigateToDiagnostic(url: url, line: warning.line, column: warning.column)
    }

    private func navigateToDiagnostic(url: URL, line: Int, column: Int) {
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
        let importRoot = activeDocument?.url?.deletingLastPathComponent() ?? root
        moduleIndexTask?.cancel()
        moduleIndexTask = Task {
            let result = await Task.detached {
                ProjectModuleIndex.build(at: importRoot)
            }.value
            let currentImportRoot =
                self.activeDocument?.url?.deletingLastPathComponent() ?? root
            guard !Task.isCancelled, self.root == root,
                  currentImportRoot == importRoot else { return }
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
        guard let url = document.url, let root,
              (url == root || ProjectFiles.isDescendant(url, of: root)),
              SigilsLanguage.supportedExtensions.contains(
            url.pathExtension.lowercased()
        ) else { return }
        projectSymbols.removeAll { $0.url == url }
        projectSymbols.append(contentsOf: ProjectSymbolIndex.scan(document.text, url: url))
        projectSymbols.sort {
            if $0.name != $1.name {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.id < $1.id
        }
        if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]) {
            projectModificationDates[url.standardizedFileURL] = values.contentModificationDate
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
           let document = documents.first(where: { $0.url == debugHighlightURL }) {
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
        consoleMode = .run
        consoleResult = nil
        isDebugRunning = false
        guard let debugURL else { return }
        let sourceURL = snapshot.sourceURL ?? debugURL
        if documents.allSatisfy({ $0.url != sourceURL }) {
            open(sourceURL)
        }
        guard let document = documents.first(where: { $0.url == sourceURL }) else { return }
        if debugHighlightURL != sourceURL { clearDebugHighlight() }
        do {
            try document.languageService?.setExecutionLine(snapshot.failureLine ?? snapshot.nextLine)
            debugHighlightURL = sourceURL
            activate(document.id)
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
        guard canSubmitConsole,
              !consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let source = consoleInput
        consoleMode = .console
        consoleInput = ""
        consoleTranscript += "> \(source)\n"
        isConsoleRunning = true
        Task {
            let result: ScriptRun
            if let session = debugSession {
                result = await session.evaluate(source)
            } else {
                let runtime = runtime ?? makeConsoleRuntime()
                self.runtime = runtime
                result = await runtime.evaluate(source)
                guard self.runtime === runtime else { return }
            }
            consoleTranscript += result.output
            consoleTranscript += result.notices
            if let diagnostic = result.diagnostic { consoleTranscript += "\(diagnostic)\n" }
            consoleResult = result
            isConsoleRunning = false
            if debugSession == nil, let runtime { startConsolePump(runtime: runtime) }
        }
    }

    func cancelRuntimeTask(_ id: UUID) {
        guard let runtime else { return }
        Task {
            let updated = await runtime.cancelTask(id: id)
            guard self.runtime === runtime else { return }
            if let consoleResult {
                self.consoleResult = consoleResult.replacingTasks(updated.tasks)
            }
        }
    }

    private func startConsolePump(runtime: StudioRuntime) {
        consolePumpTask?.cancel()
        consolePumpTask = Task {
            while !Task.isCancelled, self.runtime === runtime {
                try? await Task.sleep(for: .milliseconds(50))
                guard self.runtime === runtime else { return }
                let pumped = await runtime.pumpTimers()
                if !pumped.output.isEmpty {
                    consoleTranscript += pumped.output
                }
                if let consoleResult {
                    self.consoleResult = consoleResult.replacingTasks(pumped.tasks)
                }
                if !pumped.tasks.contains(where: \.cancellable) { return }
            }
        }
    }

    private func makeConsoleRuntime() -> StudioRuntime {
        let document = activeDocument
        return StudioRuntime(
            importRoot: document?.url?.deletingLastPathComponent() ?? root
                ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
            sourceURL: document?.url,
            allowsFrontmatter: document?.format == .rune
        )
    }

    func runProjectTests() {
        runProjectTests(automatically: false)
    }

    private func runProjectTests(automatically: Bool) {
        guard canRunProjectTests, let root else { return }
        let testPreparation = automatically
            ? (continueRun: true, excludedUnsavedChanges: hasUnsavedProjectChanges)
            : resolveDocumentsForTests()
        guard testPreparation.continueRun else { return }
        error = nil
        isTesting = true
        testReport = nil
        refreshProjectTests()
        consoleMode = .tests
        testTranscript = ""
        if testPreparation.excludedUnsavedChanges {
            testTranscript = "Unsaved changes were excluded; testing on-disk files.\n\n"
        }
        testTranscript += "Running project tests...\n"
        let projectPath = root.path
        testTask = Task {
            let outcome = await Task.detached { () -> (SpecReport?, String?) in
                do {
                    return (try SpecRunner.run(paths: [projectPath]), nil)
                } catch {
                    return (nil, error.localizedDescription)
                }
            }.value
            guard !Task.isCancelled else { return }
            if let report = outcome.0 {
                testReport = report
                updateProjectTests(with: report)
                let details = report.results.isEmpty
                    ? ""
                    : report.results.joined(separator: "\n") + "\n"
                testTranscript = testTranscript.replacingOccurrences(
                    of: "Running project tests...\n", with: ""
                ) + details
                    + "\(report.passed) passed, \(report.failed) failed; "
                    + "low confidence: \(report.lowPassed) passed, "
                    + "\(report.lowFailed) failed (non-blocking)\n"
            } else {
                testReport = nil
                testTranscript = testTranscript.replacingOccurrences(
                    of: "Running project tests...\n", with: ""
                ) + "Test error: \(outcome.1 ?? "Unknown error")\n"
                error = "Unable to run project tests: \(outcome.1 ?? "Unknown error")"
            }
            isTesting = false
            testTask = nil
        }
    }

    private var hasUnsavedProjectChanges: Bool {
        guard let root else { return false }
        return documents.contains {
            guard $0.isDirty else { return false }
            guard let url = $0.url else { return true }
            return url == root || ProjectFiles.isDescendant(url, of: root)
        }
    }

    private func scheduleAutomaticProjectTests() {
        automaticTestTask?.cancel()
        guard automaticallyRunsTestsOnSave, isTestsNavigatorVisible,
              !suppressAutomaticTestsOnSave, root != nil else {
            automaticTestTask = nil
            return
        }
        automaticTestTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
            guard let self, self.automaticallyRunsTestsOnSave,
                  self.isTestsNavigatorVisible else { return }
            while !self.canRunProjectTests {
                do {
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    return
                }
                guard self.automaticallyRunsTestsOnSave, self.isTestsNavigatorVisible,
                      self.root != nil else { return }
            }
            self.automaticTestTask = nil
            self.runProjectTests(automatically: true)
        }
    }

    var displayedTranscript: String {
        consoleMode == .tests ? testTranscript : consoleTranscript
    }

    func refreshProjectTests() {
        guard let root else {
            projectTests = []
            return
        }
        projectTests = flattenTestEntries(entries)
            .filter {
                $0.children == nil
                    && ( $0.url.lastPathComponent.hasSuffix(".spec.yml")
                        || $0.url.lastPathComponent.hasSuffix(".spec.yaml"))
                    && ProjectFiles.isDescendant($0.url, of: root)
            }
            .flatMap(discoverTests(in:))
            .sorted {
                if $0.url.path == $1.url.path { return $0.document < $1.document }
                return $0.url.path < $1.url.path
            }
    }

    func openProjectTest(_ test: ProjectTestCase) {
        navigateToDiagnostic(url: test.url, line: test.line, column: 1)
    }

    private func discoverTests(in entry: ProjectEntry) -> [ProjectTestCase] {
        do {
            let text = try String(contentsOf: entry.url, encoding: .utf8)
            var documents = try Yams.compose_all(yaml: text)
            var tests: [ProjectTestCase] = []
            var document = 0
            while let node = documents.next() {
                document += 1
                guard node.scalar?.string.isEmpty != true, let mapping = node.mapping else { continue }
                let name = mapping["name"]?.scalar?.string ?? "Case \(document)"
                let low = mapping["confidence"]?.scalar?.string == "low"
                let line = mapping.first(where: { $0.key.scalar?.string == "name" })?
                    .key.mark?.line ?? node.mark?.line ?? 1
                tests.append(ProjectTestCase(
                    id: projectTestID(url: entry.url, document: document),
                    url: entry.url, document: document, line: line,
                    name: name, lowConfidence: low, status: .notRun, detail: nil,
                    comparisons: []
                ))
            }
            if let error = documents.error { throw error }
            return tests
        } catch {
            return [ProjectTestCase(
                id: projectTestID(url: entry.url, document: 0),
                url: entry.url, document: 0, line: 1,
                name: "Unable to read \(entry.url.lastPathComponent)",
                lowConfidence: false, status: .failed, detail: String(describing: error),
                comparisons: []
            )]
        }
    }

    private func updateProjectTests(with report: SpecReport) {
        refreshProjectTests()
        let results = Dictionary(
            uniqueKeysWithValues: report.cases.map {
                (
                    projectTestID(url: URL(fileURLWithPath: $0.file), document: $0.document),
                    $0
                )
            }
        )
        projectTests = projectTests.map { test in
            guard let result = results[test.id] else { return test }
            return ProjectTestCase(
                id: test.id, url: test.url, document: test.document,
                line: test.line,
                name: result.name.isEmpty ? test.name : result.name,
                lowConfidence: result.lowConfidence,
                status: result.status == .passed ? .passed : .failed,
                detail: result.detail,
                comparisons: result.comparisons
            )
        }
    }

    private func flattenTestEntries(_ entries: [ProjectEntry]) -> [ProjectEntry] {
        entries.flatMap { [$0] + flattenTestEntries($0.children ?? []) }
    }

    private func projectTestID(url: URL, document: Int) -> String {
        "\(url.standardizedFileURL.resolvingSymlinksInPath().path):\(document)"
    }

    private func resolveDocumentsForTests()
        -> (continueRun: Bool, excludedUnsavedChanges: Bool) {
        guard let root else { return (false, false) }
        var excluded = documents.contains { $0.url == nil && $0.isDirty }
        for document in documents {
            guard document.isDirty, let url = document.url,
                  url == root || ProjectFiles.isDescendant(url, of: root) else { continue }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Save changes to \(document.displayName) before testing?"
            alert.informativeText =
                "Project tests execute files on disk. Unsaved changes would otherwise be excluded."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Don't Save")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                suppressAutomaticTestsOnSave = true
                let saved = save(document)
                suppressAutomaticTestsOnSave = false
                guard saved else { return (false, excluded) }
            case .alertThirdButtonReturn:
                excluded = true
            default:
                return (false, excluded)
            }
        }
        return (true, excluded)
    }

    func clearConsole() {
        if consoleMode == .tests {
            guard !isTesting else { return }
            testTranscript = ""
            testReport = nil
        } else if consoleMode == .console {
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
        guard consoleMode != .tests, let lastRun, !isConsoleRunning, !isRunning else { return }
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
        alert.messageText = "Save changes to \(document.displayName)?"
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
