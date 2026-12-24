import Foundation

public struct REPLLineEditor {
    public enum Command: Equatable, Sendable {
        case insert(String)
        case moveLeft
        case moveRight
        case moveToStart
        case moveToEnd
        case deleteBackward
        case deleteForward
        case previousHistory
        case nextHistory
        case clear
        case cancel
        case submit
        case endOfTransmission
    }

    public enum Result: Equatable, Sendable {
        case updated
        case submitted(String)
        case cancelled
        case exit
    }

    public private(set) var history: [String] = []
    private(set) var characters: [Character] = []
    public private(set) var cursor = 0

    private var historyIndex: Int?
    private var historyDraft: String?

    public var text: String {
        String(characters)
    }

    public var displayText: String {
        text.replacingOccurrences(of: "\n", with: " ")
    }

    public var textBeforeCursor: String {
        String(characters[..<cursor])
    }

    public var textAfterCursor: String {
        String(characters[cursor...])
    }

    public var displayTextBeforeCursor: String {
        textBeforeCursor.replacingOccurrences(of: "\n", with: " ")
    }

    public var displayTextAfterCursor: String {
        textAfterCursor.replacingOccurrences(of: "\n", with: " ")
    }

    public init() {}

    public mutating func loadHistory(_ entries: [String]) {
        history = entries
    }

    public mutating func takeSubmittedLine() -> String {
        let line = text
        resetInput()
        return line
    }

    public mutating func recordSubmission(_ source: String) {
        if !source.isEmpty, history.last != source {
            history.append(source)
        }
    }

    public mutating func handle(_ command: Command) -> Result {
        switch command {
        case .insert(let text):
            insert(text)
        case .moveLeft:
            cursor = max(0, cursor - 1)
        case .moveRight:
            cursor = min(characters.count, cursor + 1)
        case .moveToStart:
            cursor = 0
        case .moveToEnd:
            cursor = characters.count
        case .deleteBackward:
            guard cursor > 0 else { break }
            characters.remove(at: cursor - 1)
            cursor -= 1
        case .deleteForward:
            guard cursor < characters.count else { break }
            characters.remove(at: cursor)
        case .previousHistory:
            selectPreviousHistory()
        case .nextHistory:
            selectNextHistory()
        case .clear:
            break
        case .cancel:
            resetInput()
            return .cancelled
        case .submit:
            let line = text
            if !line.isEmpty, history.last != line {
                history.append(line)
            }
            resetInput()
            return .submitted(line)
        case .endOfTransmission:
            if characters.isEmpty {
                resetInput()
                return .exit
            }
            if cursor < characters.count {
                characters.remove(at: cursor)
            }
        }
        return .updated
    }

    private mutating func insert(_ text: String) {
        let inserted = Array(text)
        characters.insert(contentsOf: inserted, at: cursor)
        cursor += inserted.count
    }

    private mutating func selectPreviousHistory() {
        guard !history.isEmpty else { return }
        if let historyIndex {
            if historyIndex > 0 {
                self.historyIndex = historyIndex - 1
                replaceInput(with: history[historyIndex - 1])
            }
        } else {
            historyDraft = text
            historyIndex = history.index(before: history.endIndex)
            replaceInput(with: history[history.index(before: history.endIndex)])
        }
    }

    private mutating func selectNextHistory() {
        guard let historyIndex else { return }
        if historyIndex < history.index(before: history.endIndex) {
            let nextIndex = historyIndex + 1
            self.historyIndex = nextIndex
            replaceInput(with: history[nextIndex])
        } else {
            replaceInput(with: historyDraft ?? "")
            self.historyIndex = nil
            historyDraft = nil
        }
    }

    private mutating func replaceInput(with text: String) {
        characters = Array(text)
        cursor = characters.count
    }

    private mutating func resetInput() {
        characters = []
        cursor = 0
        historyIndex = nil
        historyDraft = nil
    }
}
