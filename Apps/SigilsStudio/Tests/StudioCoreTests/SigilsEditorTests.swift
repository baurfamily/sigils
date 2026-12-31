import Foundation
import Testing
@testable import StudioCore

@Test func studioDocumentTracksEditsAndSavedState() {
    var document = StudioDocument(source: "1 2 +")
    #expect(!document.isDirty)

    document.replaceSource("1 2 +\n!print")
    document.selections = [NSRange(location: 12, length: 0)]
    document.verticalScrollPosition = 24
    #expect(document.isDirty)

    document.markSaved()
    #expect(!document.isDirty)
    #expect(document.selections == [NSRange(location: 12, length: 0)])
    #expect(document.verticalScrollPosition == 24)
}

@Test func tokenizerRecognizesStringsInterpolationAndComments() {
    let source = """
    "Hello, {{name}}!" // greeting
    /* note */
    12.5 -3 value !print
    7 3 %
    """
    let tokens = lexemes(in: source)

    #expect(tokens.contains { $0.kind == .string && $0.text == "\"Hello, " })
    #expect(tokens.contains { $0.kind == .interpolationDelimiter && $0.text == "{{" })
    #expect(tokens.contains { $0.kind == .identifier && $0.text == "name" })
    #expect(tokens.contains { $0.kind == .interpolationDelimiter && $0.text == "}}" })
    #expect(tokens.contains { $0.kind == .comment && $0.text == "// greeting" })
    #expect(tokens.contains { $0.kind == .comment && $0.text == "/* note */" })
    #expect(tokens.contains { $0.kind == .number && $0.text == "12.5" })
    #expect(tokens.contains { $0.kind == .number && $0.text == "-3" })
    #expect(tokens.contains { $0.kind == .invocationOperator && $0.text == "!" })
    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "%" })
}

@Test func tokenizerRecognizesURIsBeforeComments() {
    let source = "file://reports/{{name}}.txt // note"
    let tokens = lexemes(in: source)
    #expect(tokens.contains { $0.kind == .string && $0.text == "file://reports/" })
    #expect(tokens.contains { $0.kind == .interpolationDelimiter && $0.text == "{{" })
    #expect(tokens.contains { $0.kind == .identifier && $0.text == "name" })
    #expect(tokens.contains { $0.kind == .interpolationDelimiter && $0.text == "}}" })
    #expect(tokens.contains { $0.kind == .string && $0.text == ".txt" })
    #expect(tokens.contains { $0.kind == .comment && $0.text == "// note" })
    #expect(!tokens.contains { $0.kind == .comment && $0.text.contains("reports") })
}

@Test func tokenizerRecognizesExistenceAndUnlessOperators() {
    let tokens = lexemes(in: "?person.age person^?\"age\" (?! ?ready !{ 1 }) #/ ?@0:path /")

    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "?" })
    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "^" })
    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "(?!" })
    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "#/" })
}

@Test func tokenizerTreatsFenceContentsAsEmbeddedText() {
    let source = """
    ```html
    <p>// not a comment {{name}}</p>
    ```
    42
    """
    let tokens = lexemes(in: source)

    #expect(tokens.contains {
        $0.kind == .string
            && $0.text.contains("<p>// not a comment {{name}}</p>")
    })
    #expect(!tokens.contains { $0.kind == .comment && $0.text.contains("not a comment") })
    #expect(tokens.contains { $0.kind == .number && $0.text == "42" })
}

@Test func tokenizerRecoversAfterIncompleteStringsAndMalformedTokens() {
    let source = """
    "unterminated
    @ 42
    next "complete"
    """
    let tokens = lexemes(in: source)

    #expect(tokens.contains { $0.kind == .string && $0.text == "\"unterminated" })
    #expect(tokens.contains { $0.kind == .structuralOperator && $0.text == "@" })
    #expect(tokens.contains { $0.kind == .number && $0.text == "42" })
    #expect(tokens.contains { $0.kind == .identifier && $0.text == "next" })
    #expect(tokens.contains { $0.kind == .string && $0.text == "\"complete\"" })
}

@Test func tokenizerHandlesEscapesAndBlockCommentRecovery() {
    let source = "\"quoted: \\\"yes\\\"\" /* open\nstill open */ 7"
    let tokens = lexemes(in: source)

    #expect(tokens.contains { $0.kind == .string && $0.text == "\"quoted: \\\"yes\\\"\"" })
    #expect(tokens.contains { $0.kind == .comment && $0.text == "/* open\nstill open */" })
    #expect(tokens.contains { $0.kind == .number && $0.text == "7" })
}

@Test func diagnosticAdapterConvertsOneBasedLocations() throws {
    let diagnostic = StudioDiagnostic(
        sourceID: "sample.sigils",
        line: 2,
        column: 3,
        severity: .error,
        summary: "broken"
    )
    let locations = try StudioDiagnosticAdapter.locations(
        for: [diagnostic], source: "1\nabc", sourceID: "sample.sigils"
    )

    #expect(locations.count == 1)
    #expect(locations[0].zeroBasedLine == 1)
    #expect(locations[0].zeroBasedColumn == 2)
}

@Test func diagnosticAdapterRejectsInvalidLocationsAndSources() {
    let diagnostic = StudioDiagnostic(
        sourceID: "other.sigils",
        line: 3,
        column: 1,
        severity: .warning,
        summary: "broken"
    )

    #expect(throws: StudioDiagnosticAdapterError.sourceMismatch) {
        try StudioDiagnosticAdapter.locations(
            for: [diagnostic], source: "one\ntwo", sourceID: "sample.sigils"
        )
    }

    let outOfRange = StudioDiagnostic(
        sourceID: "sample.sigils",
        line: 3,
        column: 1,
        severity: .warning,
        summary: "broken"
    )
    #expect(throws: StudioDiagnosticAdapterError.lineOutOfRange(line: 3)) {
        try StudioDiagnosticAdapter.locations(
            for: [outOfRange], source: "one\ntwo", sourceID: "sample.sigils"
        )
    }
}

@Test func completionProviderUsesIdentifierPrefixAndReplacementRange() {
    let provider = SigilsCompletionProvider(candidates: [
        .init(id: "variable:message", label: "message", kind: .variable),
        .init(id: "function:method", label: "methodName", kind: .method),
    ])
    let source = "{:greet<1\n}>0\n!mess"
    let items = provider.completions(in: source, at: (source as NSString).length)

    #expect(items.map(\.candidate.label) == ["message"])
    #expect(items.first?.replacementRange == NSRange(location: source.utf16.count - 4, length: 4))
}

@Test func completionProviderIndexesActiveDocumentDeclarations() {
    let provider = SigilsCompletionProvider()
    let source = "{:greet<1\n}>0\n{#Person<#(name:string)\n  ;\n}>0\n gre"
    let items = provider.completions(in: source, at: (source as NSString).length)

    #expect(items.map(\.candidate.label) == ["greet"])
}

@Test func tokenizerRecognizesInlineScriptExecutionOperator() {
    #expect(lexemes(in: "&!setup &module").contains {
        $0.kind == .structuralOperator && $0.text == "&!"
    })
}

@Test func tokenizerRecognizesRootExecutionContext() {
    #expect(lexemes(in: "?:: (?:: 42)").contains {
        $0.kind == .structuralOperator && $0.text == "?::"
    })
    #expect(lexemes(in: "(?:: 42)").contains {
        $0.kind == .structuralOperator && $0.text == "(?::"
    })
}

@Test func completionProviderIndexesEnumDeclarations() {
    let provider = SigilsCompletionProvider()
    let source = "{.:RequestMethod<(.get, .post)}\n Reque"
    let items = provider.completions(in: source, at: (source as NSString).length)

    #expect(items.map(\.candidate.label) == ["RequestMethod"])
    #expect(items.first?.candidate.kind == .enum)
}

@Test func completionProviderRejectsInvalidCursors() {
    let provider = SigilsCompletionProvider()
    #expect(provider.completions(in: "value", at: -1).isEmpty)
    #expect(provider.completions(in: "value", at: 6).isEmpty)
}

@Test func tokenizationKeepsRegexesDistinctFromDivisionAndComments() {
    let source = #"""
    "42" /\d+$/i
    12 3 /
    // comment
    /unterminated
    """#
    #expect(lexemes(in: source).map(\.kind) == [
        .string, .string, .number, .number, .structuralOperator,
        .comment, .string,
    ])
    #expect(lexemes(in: source).map(\.text) == [
        "\"42\"", #"/\d+$/i"#, "12", "3", "/", "// comment", "/unterminated",
    ])
}

@Test func tokenizationKeepsMultilineExtendedRegexesTogether() {
    let source = #"""
    "Order 42" /
      ^ Order     # label
      \s+ (\d+)
    /x
    """#

    let lexemes = lexemes(in: source)
    #expect(lexemes.map(\.kind) == [.string, .string])
    #expect(lexemes.last?.text.contains("# label") == true)
    #expect(lexemes.last?.text.hasSuffix("/x") == true)
}

@Test func completionProviderReplacesUnicodeIdentifierPrefixes() {
    let provider = SigilsCompletionProvider(candidates: [
        .init(id: "variable:sigils", label: "ålesund", kind: .variable),
    ])
    let source = "!åle"
    let items = provider.completions(in: source, at: (source as NSString).length)

    #expect(items.map(\.candidate.label) == ["ålesund"])
    #expect(items.first?.replacementRange == NSRange(location: 1, length: "åle".utf16.count))
}

@Test func executionDecorationUsesOneBasedLinesAndCanRejectInvalidLines() throws {
    let line = try StudioExecutionDecoration.line(
        2, sourceID: "sample.sigils", source: "one\ntwo\nthree"
    )
    #expect(line.zeroBasedLine == 1)
    #expect(throws: StudioExecutionDecorationError.invalidLine(0)) {
        try StudioExecutionDecoration.line(
            0, sourceID: "sample.sigils", source: "one"
        )
    }
    #expect(throws: StudioExecutionDecorationError.lineOutOfRange(3)) {
        try StudioExecutionDecoration.line(
            3, sourceID: "sample.sigils", source: "one\ntwo"
        )
    }
}

private func lexemes(in source: String) -> [(kind: SigilsTokenKind, text: String)] {
    SigilsTokenization.tokens(in: source).map {
        (kind: $0.kind, text: (source as NSString).substring(with: $0.range))
    }
}
