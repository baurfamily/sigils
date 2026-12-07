import Combine
import CodeEditorView
import Foundation
import LanguageSupport
import StudioCore

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var document: StudioDocument
    @Published var editorPosition: CodeEditor.Position
    @Published var editorMessages: Set<TextLocated<Message>> = []
    @Published private(set) var error: String?
    @Published private(set) var executionLine: Int?
    let languageService: SigilsLanguageService
    let language: LanguageConfiguration

    init(sourceID: String = "untitled.sigils", source: String? = nil) {
        let service = SigilsLanguageService(sourceID: sourceID)
        service.setCompletionCandidates([
            .init(
                id: "variable:message",
                label: "message",
                kind: .variable,
                documentation: "A visible example binding."
            ),
            .init(
                id: "function:printGreeting",
                label: "printGreeting",
                kind: .function,
                detail: "function",
                documentation: "Example function available to the completion spike."
            ),
        ])
        document = StudioDocument(source: source ?? WorkspaceModel.sampleSource)
        editorPosition = CodeEditor.Position()
        languageService = service
        language = SigilsLanguage.configuration(service: service)
    }

    func sourceDidChange(_ source: String) {
        document.replaceSource(source)
    }

    func markSaved() {
        document.markSaved()
    }

    func replaceSource(_ source: String) {
        document.replaceSource(source)
        editorMessages = []
    }

    func editorPositionDidChange(_ position: CodeEditor.Position) {
        editorPosition = position
        document.selections = position.selections
        document.verticalScrollPosition = position.verticalScrollPosition
    }

    func showSampleDiagnostic() {
        do {
            try languageService.setDiagnostics([
                StudioDiagnostic(
                    sourceID: "untitled.sigils",
                    line: 4,
                    column: 1,
                    severity: .informational,
                    summary: "Editor diagnostic integration is active.",
                    detail: "This message is produced by the Studio language service."
                ),
            ])
            error = nil
        } catch {
            self.error = "Unable to present diagnostic: \(error)"
        }
    }

    func toggleExecutionLine() {
        do {
            executionLine = executionLine == nil ? 4 : nil
            try languageService.setExecutionLine(executionLine)
            error = nil
        } catch {
            self.error = "Unable to update execution decoration: \(error)"
        }
    }

    static let sampleSource = """
    // Native Sigils Studio
    {:greet<1
      ->name
      "Hello, {{name}}!" !print
    }>0

    "World" !greet
    """
}
