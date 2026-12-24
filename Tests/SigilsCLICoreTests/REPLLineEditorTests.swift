import Testing
@testable import SigilsCLICore

@Test func lineEditingMovesAndDeletesWithinBuffer() {
    var editor = REPLLineEditor()

    #expect(editor.handle(.insert("hello")) == .updated)
    #expect(editor.handle(.moveLeft) == .updated)
    #expect(editor.handle(.moveLeft) == .updated)
    #expect(editor.handle(.insert("X")) == .updated)
    #expect(editor.text == "helXlo")
    #expect(editor.cursor == 4)

    #expect(editor.handle(.deleteBackward) == .updated)
    #expect(editor.text == "hello")
    #expect(editor.handle(.deleteForward) == .updated)
    #expect(editor.text == "helo")
    #expect(editor.handle(.moveToStart) == .updated)
    #expect(editor.handle(.deleteBackward) == .updated)
    #expect(editor.text == "helo")
    #expect(editor.handle(.moveToEnd) == .updated)
    #expect(editor.handle(.deleteForward) == .updated)
    #expect(editor.text == "helo")
}

@Test func editingUsesExtendedGraphemeClusters() {
    var editor = REPLLineEditor()

    _ = editor.handle(.insert("ae\u{301}👩🏽‍💻z"))
    #expect(editor.cursor == 4)
    _ = editor.handle(.moveLeft)
    _ = editor.handle(.moveLeft)
    #expect(editor.cursor == 2)
    _ = editor.handle(.deleteBackward)
    #expect(editor.text == "a👩🏽‍💻z")
    #expect(editor.cursor == 1)
    _ = editor.handle(.deleteForward)
    #expect(editor.text == "az")
}

@Test func submissionUpdatesHistoryAndResetsInput() {
    var editor = REPLLineEditor()

    _ = editor.handle(.insert("1 2 +"))
    #expect(editor.handle(.submit) == .submitted("1 2 +"))
    #expect(editor.text.isEmpty)
    #expect(editor.cursor == 0)
    #expect(editor.history == ["1 2 +"])

    _ = editor.handle(.insert("1 2 +"))
    _ = editor.handle(.submit)
    #expect(editor.history == ["1 2 +"])

    _ = editor.handle(.insert("3"))
    _ = editor.handle(.submit)
    _ = editor.handle(.insert("1 2 +"))
    _ = editor.handle(.submit)
    #expect(editor.history == ["1 2 +", "3", "1 2 +"])

    #expect(editor.handle(.submit) == .submitted(""))
    #expect(editor.history == ["1 2 +", "3", "1 2 +"])
}

@Test func historyNavigationPreservesCurrentDraft() {
    var editor = REPLLineEditor()
    submit("first", using: &editor)
    submit("second", using: &editor)
    _ = editor.handle(.insert("draft"))

    _ = editor.handle(.previousHistory)
    #expect(editor.text == "second")
    _ = editor.handle(.previousHistory)
    #expect(editor.text == "first")
    _ = editor.handle(.previousHistory)
    #expect(editor.text == "first")

    _ = editor.handle(.nextHistory)
    #expect(editor.text == "second")
    _ = editor.handle(.nextHistory)
    #expect(editor.text == "draft")
    _ = editor.handle(.nextHistory)
    #expect(editor.text == "draft")
}

@Test func editingHistoryItemDoesNotMutateHistory() {
    var editor = REPLLineEditor()
    submit("1", using: &editor)

    _ = editor.handle(.previousHistory)
    _ = editor.handle(.insert(" + 2"))
    #expect(editor.text == "1 + 2")
    #expect(editor.history == ["1"])

    #expect(editor.handle(.submit) == .submitted("1 + 2"))
    #expect(editor.history == ["1", "1 + 2"])
}

@Test func cancelClearsInputButPreservesHistory() {
    var editor = REPLLineEditor()
    submit("1", using: &editor)
    _ = editor.handle(.previousHistory)
    _ = editor.handle(.insert("2"))

    #expect(editor.handle(.cancel) == .cancelled)
    #expect(editor.text.isEmpty)
    #expect(editor.history == ["1"])

    _ = editor.handle(.previousHistory)
    #expect(editor.text == "1")
}

@Test func controlDExitsOnlyOnEmptyInput() {
    var editor = REPLLineEditor()
    _ = editor.handle(.insert("ab"))
    _ = editor.handle(.moveLeft)

    #expect(editor.handle(.endOfTransmission) == .updated)
    #expect(editor.text == "a")
    #expect(editor.handle(.moveToEnd) == .updated)
    #expect(editor.handle(.endOfTransmission) == .updated)
    #expect(editor.text == "a")
    #expect(editor.handle(.deleteBackward) == .updated)
    #expect(editor.handle(.endOfTransmission) == .exit)
}

@Test func clearDoesNotChangeInputOrHistoryNavigation() {
    var editor = REPLLineEditor()
    submit("1", using: &editor)
    _ = editor.handle(.insert("draft"))
    _ = editor.handle(.previousHistory)

    #expect(editor.handle(.clear) == .updated)
    #expect(editor.text == "1")
    #expect(editor.history == ["1"])
    _ = editor.handle(.nextHistory)
    #expect(editor.text == "draft")
}

@Test func multilineSubmissionCanBeRecordedAsOneHistoryItem() {
    var editor = REPLLineEditor()
    #expect(editor.takeSubmittedLine() == "")
    _ = editor.handle(.insert("{double<1"))
    #expect(editor.takeSubmittedLine() == "{double<1")
    _ = editor.handle(.insert("  2 *"))
    #expect(editor.takeSubmittedLine() == "  2 *")
    editor.recordSubmission("{double<1\n  2 *\n}>1")
    #expect(editor.history == ["{double<1\n  2 *\n}>1"])

    _ = editor.handle(.previousHistory)
    #expect(editor.text == "{double<1\n  2 *\n}>1")
    #expect(editor.displayText == "{double<1   2 * }>1")
}

private func submit(_ text: String, using editor: inout REPLLineEditor) {
    _ = editor.handle(.insert(text))
    _ = editor.handle(.submit)
}
