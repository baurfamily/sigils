import Testing
import Sigils

@Test func sourceCompletenessDistinguishesIncompleteAndInvalidSyntax() {
    guard case .incomplete(let expected) = SourceCompletenessChecker.classify("{double<1") else {
        Issue.record("Expected incomplete function")
        return
    }
    #expect(expected == "}")
    guard case .complete = SourceCompletenessChecker.classify("{double<1 2 * }>1") else {
        Issue.record("Expected complete function")
        return
    }
    guard case .invalid(let error) = SourceCompletenessChecker.classify("(1 2]") else {
        Issue.record("Expected mismatched delimiter error")
        return
    }
    #expect(error.code == .syntaxError)
}

@Test func sourceCompletenessTreatsOrdinaryAndMultilineStringsDifferently() {
    guard case .incomplete(let newline) = SourceCompletenessChecker.classify("\"\"\"") else {
        Issue.record("Expected multiline opener to await its newline")
        return
    }
    #expect(newline == "newline")
    guard case .invalid = SourceCompletenessChecker.classify("\"hello") else {
        Issue.record("Expected ordinary string to be invalid")
        return
    }
    guard case .incomplete = SourceCompletenessChecker.classify("\"\"\"\nhello") else {
        Issue.record("Expected multiline string to continue")
        return
    }
    guard case .complete = SourceCompletenessChecker.classify("\"\"\"\nhello\n\"\"\"") else {
        Issue.record("Expected closed multiline string")
        return
    }
}

@Test func sourceCompletenessDetectsStructuredAndMismatchedInput() {
    guard case .incomplete(let recordClose) =
        SourceCompletenessChecker.classify("#(\n  name: \"Ada\",") else {
        Issue.record("Expected incomplete record")
        return
    }
    #expect(recordClose == ")")
    guard case .invalid(let recordError) =
        SourceCompletenessChecker.classify("#(name: \"Ada\"]") else {
        Issue.record("Expected mismatched record closer")
        return
    }
    #expect(recordError.line == 1)
    guard case .invalid =
        SourceCompletenessChecker.classify("#(name: \"Ada\",,)") else {
        Issue.record("Malformed record should be invalid immediately")
        return
    }
    guard case .invalid =
        SourceCompletenessChecker.classify("1 2 -> x") else {
        Issue.record("Detached destination should be invalid immediately")
        return
    }
}

@Test func sourceCompletenessHandlesCommentsAndRegexes() {
    guard case .incomplete(let expected) =
        SourceCompletenessChecker.classify("/* comment") else {
        Issue.record("Expected block comment continuation")
        return
    }
    #expect(expected == "*/")
    guard case .complete =
        SourceCompletenessChecker.classify("/* comment */ 1") else {
        Issue.record("Expected closed block comment")
        return
    }
    guard case .complete = SourceCompletenessChecker.classify("/pattern/ 1") else {
        Issue.record("Expected closed regex")
        return
    }
}

@Test func sourceCompletenessIgnoresShebangContents() {
    for source in [
        "#!/usr/bin/env sigils --args='['\n1",
        "\u{FEFF}#!/usr/bin/env sigils --args='['\n1",
    ] {
        guard case .complete = SourceCompletenessChecker.classify(source) else {
            Issue.record("Shebang contents should not affect completeness")
            return
        }
    }
}

@Test func sourceCompletenessWaitsForFencedLiteralClosers() {
    guard case .complete = SourceCompletenessChecker.classify(
        "```text\n{\"key\":\"value\"}\n```"
    ) else {
        Issue.record("Closed fence should be complete")
        return
    }
    guard case .incomplete(let expected) = SourceCompletenessChecker.classify(
        "```text\n{\"key\":\"value\"}"
    ) else {
        Issue.record("Open fence should remain incomplete")
        return
    }
    #expect(expected == "```")
}
