import CodeEditorView
import Foundation
import LanguageSupport
import Testing
@testable import SigilsStudio
@testable import StudioCore

@Test func sigilsLanguageSupportsStudioFileExtensionsAndBrackets() {
    let service = SigilsLanguageService()
    let language = SigilsLanguage.configuration(service: service)

    #expect(SigilsLanguage.supportedExtensions == ["sigils", "rune"])
    #expect(language.name == "Sigils")
    #expect(language.supportsSquareBrackets)
    #expect(language.supportsCurlyBrackets)
    #expect(language.languageService === service)
}

@Test func languageServiceReturnsPerLineSemanticTokens() async throws {
    let service = SigilsLanguageService()
    let source = "value // note\n\"text {{value}}\"\n"
    try await service.openDocument(with: source, locationService: TestLocationService(source: source))

    let tokens = try await service.tokens(for: 0..<2)
    #expect(tokens.count == 2)
    #expect(tokens[0].contains { $0.token == .identifier(nil) })
    #expect(tokens[0].contains { $0.token == .singleLineComment })
    #expect(tokens[1].contains { $0.token == .string })
    #expect(tokens[1].contains { $0.token == .operator(nil) })
}

@Test func languageServiceHighlightsAnEntireURIAsStringSyntax() async throws {
    let service = SigilsLanguageService()
    let source = "file://reports/{{name}}.txt // note"
    try await service.openDocument(with: source, locationService: TestLocationService(source: source))

    let tokens = try await service.tokens(for: 0..<1)
    #expect(tokens[0].contains {
        $0.token == .string && $0.range == NSRange(location: 0, length: 15)
    })
    #expect(tokens[0].contains {
        $0.token == .string && $0.range == NSRange(location: 23, length: 4)
    })
    #expect(tokens[0].contains { $0.token == .singleLineComment })
}

@Test func languageServiceReturnsTheTrailingEmptyLine() async throws {
    let service = SigilsLanguageService()
    let source = "value\n"
    try await service.openDocument(with: source, locationService: TestLocationService(source: source))

    let tokens = try await service.tokens(for: 0..<2)
    #expect(tokens.count == 2)
    #expect(tokens[1].isEmpty)
}

@Test func languageServiceAppliesIncrementalTextUpdatesAndFiltersCompletion() async throws {
    let service = SigilsLanguageService(
        completionProvider: SigilsCompletionProvider(candidates: [
            .init(id: "variable:message", label: "message", kind: .variable),
        ])
    )
    try await service.openDocument(
        with: "!mes",
        locationService: TestLocationService(source: "!mes")
    )
    try await service.documentDidChange(
        position: 1,
        changeInLength: 1,
        lineChange: 0,
        columnChange: 1,
        newText: "mess"
    )

    let completions = try await service.completions(
        at: 5, reason: .standard
    )
    #expect(completions.items.map(\.filterText) == ["message"])
    #expect(completions.items.first?.insertRange == NSRange(location: 1, length: 4))
    #expect(completions.items.first?.insertText == "message")
}

@Test func languageServicePublishesAndClearsDiagnosticsAndExecutionLine() async throws {
    let service = SigilsLanguageService(sourceID: "sample.sigils")
    try await service.openDocument(
        with: "one\nfailure\nthree",
        locationService: TestLocationService(source: "one\nfailure\nthree")
    )

    try service.setDiagnostics([
        StudioDiagnostic(
            sourceID: "sample.sigils",
            line: 2,
            column: 1,
            severity: .error,
            summary: "Failure"
        ),
    ])
    #expect(service.diagnostics.value.count == 1)
    #expect(service.diagnostics.value.contains {
        $0.entity.category == .error && $0.entity.summary == "Failure"
    })

    try service.setExecutionLine(3)
    #expect(service.diagnostics.value.contains { $0.entity.category == .live })

    try service.setExecutionLine(nil)
    #expect(!service.diagnostics.value.contains { $0.entity.category == .live })
}

@Test func projectSymbolsEnrichCompletionAndSemanticTokens() async throws {
    let service = SigilsLanguageService()
    let source = "dou"
    try await service.openDocument(
        with: source,
        locationService: TestLocationService(source: source)
    )
    service.setProjectSymbols(
        [
            StudioSymbol(
                name: "double", kind: .function,
                url: URL(fileURLWithPath: "/project/math.rune"),
                line: 2, column: 3, range: NSRange(location: 2, length: 6)
            )
        ],
        completionRoot: URL(fileURLWithPath: "/project")
    )
    let completions = try await service.completions(at: 3, reason: .standard)
    #expect(completions.items.map(\.filterText) == ["double"])
    #expect(completions.items.first?.sortText == "double")

    let tokenSource = "double 1"
    try await service.documentDidChange(
        position: 0,
        changeInLength: tokenSource.utf16.count - source.utf16.count,
        lineChange: 0,
        columnChange: 0,
        newText: tokenSource
    )
    let tokens = try await service.tokens(for: 0..<1)
    #expect(tokens[0].contains { $0.token == .identifier(.function) })
}

private final class TestLocationService: LocationService {
    private let source: String

    init(source: String) {
        self.source = source
    }

    func length(of zeroBasedLine: Int) -> Int? {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.indices.contains(zeroBasedLine) else { return nil }
        return lines[zeroBasedLine].utf16.count
    }

    func textLocation(from location: Int) -> Result<TextLocation, Error> {
        guard location >= 0, location <= source.utf16.count else {
            return .failure(TestLocationServiceError.invalidLocation)
        }
        let prefix = (source as NSString).substring(to: location)
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        let line = max(0, lines.count - 1)
        let column = lines.last?.utf16.count ?? 0
        return .success(TextLocation(zeroBasedLine: line, column: column))
    }

    func location(from textLocation: TextLocation) -> Result<Int, Error> {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.indices.contains(textLocation.zeroBasedLine) else {
            return .failure(TestLocationServiceError.invalidLocation)
        }
        let prior = lines[..<textLocation.zeroBasedLine].reduce(0) {
            $0 + $1.utf16.count + 1
        }
        guard textLocation.zeroBasedColumn <= lines[textLocation.zeroBasedLine].utf16.count else {
            return .failure(TestLocationServiceError.invalidLocation)
        }
        return .success(prior + textLocation.zeroBasedColumn)
    }
}

private enum TestLocationServiceError: Error {
    case invalidLocation
}
