import Testing
@testable import StudioCore

@Test func ansiTextParsesConsoleStylesAndReset() {
    let spans = ANSIText.spans(
        in: "\u{1B}[92mname\u{1B}[0m: \u{1B}[2m(\u{1B}[0m)"
    )
    #expect(spans == [
        ANSITextSpan(text: "name", colour: .brightGreen, dim: false),
        ANSITextSpan(text: ": ", colour: .defaultColour, dim: false),
        ANSITextSpan(text: "(", colour: .defaultColour, dim: true),
        ANSITextSpan(text: ")", colour: .defaultColour, dim: false),
    ])
}

@Test func ansiTextIgnoresIncompleteTrailingSequence() {
    #expect(ANSIText.spans(in: "prefix \u{1B}[9").map(\.text) == ["prefix "])
}
