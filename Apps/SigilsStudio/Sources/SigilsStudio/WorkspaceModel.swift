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
}

@MainActor
final class OpenDocument: ObservableObject, Identifiable {
    let id: URL
    @Published var text: String
    @Published var position = CodeEditor.Position()
    @Published var messages: Set<TextLocated<Message>> = []
    @Published var diskStatus = ""
    private(set) var savedData: Data
    private(set) var savedText: String
    private(set) var hasBOM: Bool
    let language: LanguageConfiguration

    var isDirty: Bool { text != savedText }

    init(url: URL, data: Data) throws {
        let decoded = try ProjectFiles.decode(data, from: url)
        id = url
        text = decoded.text
        savedText = decoded.text
        savedData = data
        hasBOM = decoded.hasBOM
        if SigilsLanguage.supportedExtensions.contains(url.pathExtension.lowercased()) {
            language = SigilsLanguage.configuration(service: SigilsLanguageService(sourceID: url.path))
        } else {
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
    @Published private(set) var consoleTranscript = ""
    @Published private(set) var consoleResult: ScriptRun?
    @Published private(set) var isConsoleRunning = false
    @Published var consoleInput = ""
    private var runtime: StudioRuntime?

    var activeDocument: OpenDocument? { documents.first { $0.id == activeID } }
    var canRun: Bool {
        guard let document = activeDocument else { return false }
        return !isRunning && SigilsLanguage.supportedExtensions.contains(document.id.pathExtension.lowercased())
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

    func openProject(_ url: URL) {
        do {
            let newEntries = try ProjectFiles.entries(in: url)
            guard resolveUnsavedDocuments() else { return }
            root = url
            entries = newEntries
            documents = []
            activeID = nil
            runtime = nil
            consoleTranscript = ""
            consoleResult = nil
            isConsoleRunning = false
            isRunning = false
            error = nil
        } catch {
            self.error = "Unable to open project: \(error.localizedDescription)"
        }
    }

    func refresh() {
        guard let root else { return }
        do {
            let updated = try ProjectFiles.entries(in: root)
            if updated != entries { entries = updated }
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

    func open(_ url: URL) {
        let url = url.standardizedFileURL
        if documents.contains(where: { $0.id == url }) {
            activeID = url
            return
        }
        do {
            let document = try OpenDocument(url: url, data: Data(contentsOf: url))
            documents.append(document)
            activeID = url
            error = nil
        } catch {
            self.error = "Unable to open \(url.lastPathComponent): \(error.localizedDescription)"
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
        documents.removeAll { $0.id == document.id }
        if activeID == document.id { activeID = documents.last?.id }
    }

    func runActive() {
        guard canRun, let document = activeDocument else { return }
        let url = document.id
        let source = document.text
        let importRoot = url.deletingLastPathComponent()
        let allowsFrontmatter = url.pathExtension.lowercased() == "rune"
        let runtime = StudioRuntime(importRoot: importRoot, allowsFrontmatter: allowsFrontmatter)
        self.runtime = runtime
        isRunning = true
        consoleMode = .run
        lastRun = nil
        runOutputCleared = false
        Task {
            let result = await runtime.run(source)
            guard self.runtime === runtime else { return }
            lastRun = RunSnapshot(url: url, source: source, result: result)
            consoleResult = result
            isRunning = false
        }
    }

    func submitConsole() {
        guard let runtime, !isConsoleRunning, !isRunning,
              !consoleInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let source = consoleInput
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

    func resetConsole() {
        guard let lastRun, !isConsoleRunning, !isRunning else { return }
        let runtime = StudioRuntime(
            importRoot: lastRun.url.deletingLastPathComponent(),
            allowsFrontmatter: lastRun.url.pathExtension.lowercased() == "rune"
        )
        self.runtime = runtime
        consoleTranscript = ""
        consoleResult = nil
        isConsoleRunning = true
        Task {
            let result = await runtime.run(lastRun.source)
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
