import Foundation
import Sigils

struct REPLTerminalSize: Equatable {
    let columns: Int
    let rows: Int
}

final class REPLStackSidebar {
    static let minimumColumns = 100
    static let defaultWidth = 32
    static let minimumWidth = 20
    static let maximumWidth = 80
    private(set) var width = defaultWidth
    private(set) var enabled = true

    private let terminal: REPLTerminal
    private var previousHeight: Int?
    private var colorsEnabled: Bool { terminal.supportsColor() }

    init(terminal: REPLTerminal, enabled: Bool = true, width: Int = defaultWidth) {
        self.terminal = terminal
        self.enabled = enabled
        self.width = width
    }

    var isVisible: Bool {
        guard let size = terminal.size() else { return false }
        return enabled && size.columns >= Self.minimumColumns && size.rows >= 4
    }

    @discardableResult
    func setEnabled(_ value: Bool) -> Bool {
        clear()
        enabled = value
        return enabled
    }

    @discardableResult
    func toggleEnabled() -> Bool {
        setEnabled(!enabled)
    }

    func setWidth(_ value: Int) throws -> Int {
        guard (Self.minimumWidth...Self.maximumWidth).contains(value) else {
            throw SidebarWidthError(
                description: "Stack width must be between \(Self.minimumWidth) and \(Self.maximumWidth)"
            )
        }
        clear()
        width = value
        return width
    }

    static func width(from text: String) -> Int? {
        switch text.lowercased() {
        case "small": 24
        case "medium": defaultWidth
        case "large": 48
        default: Int(text)
        }
    }

    func render(_ stack: [Value]) {
        guard enabled, let size = terminal.size(),
              size.columns >= Self.minimumColumns + max(0, width - Self.defaultWidth),
              size.rows >= 4 else {
            clear()
            return
        }

        clear()

        let panelHeight = min(size.rows, max(4, stack.count + 2))
        let rows = sidebarRows(for: stack, height: panelHeight)
        previousHeight = panelHeight
        writeOutput("\u{1B}7")
        for row in 0..<panelHeight {
            writeOutput("\u{1B}8")
            positionRelativeToCursor(
                rowOffset: row - panelHeight + 1,
                column: size.columns - width + 1
            )
            writeOutput(String(repeating: " ", count: width))
            writeOutput("\u{1B}8")
            positionRelativeToCursor(
                rowOffset: row - panelHeight + 1,
                column: size.columns - width + 1
            )
            writeOutput(rows.indices.contains(row) ? rows[row] : " " + String(
                repeating: " ", count: width - 2
            ))
        }
        writeOutput("\u{1B}8")
    }

    func clear() {
        guard let previousHeight,
              let size = terminal.size(),
              size.columns >= width else {
            previousHeight = nil
            return
        }
        self.previousHeight = nil
        writeOutput("\u{1B}7")
        for rowOffset in 1...previousHeight {
            writeOutput("\u{1B}8")
            positionRelativeToCursor(
                rowOffset: rowOffset - previousHeight,
                column: max(1, size.columns - width + 1)
            )
            writeOutput(String(repeating: " ", count: width))
        }
        writeOutput("\u{1B}8")
    }

    private func sidebarRows(for stack: [Value], height: Int) -> [String] {
        var rows = [
            panelRow(" STACK  (\(stack.count))"),
            panelRow(" #  TYPE       VALUE"),
        ]
        let values = Array(stack.reversed())
        var available = max(0, height - rows.count)
        if values.count > available {
            available = max(0, available - 1)
        }
        for (index, value) in values.prefix(available).enumerated() {
            rows.append(valueRow(index: index, value: value))
        }
        if values.count > available {
            rows.append(panelRow(" +\(values.count - available) more"))
        }
        if stack.isEmpty {
            rows.append(panelRow(" (empty)"))
        }
        return rows
    }

    private func valueRow(index: Int, value: Value) -> String {
        let indexText = String(index)
        let kind = REPLStackDisplay.runtimeType(of: value)
        let typeText = truncated(kind, to: 9)
        let valueWidth = max(8, width - 16)
        let valueText = truncated(displayText(for: value), to: valueWidth)
        let prefix = " \(indexText.padding(toLength: 2, withPad: " ", startingAt: 0)) "
        let plain = prefix
            + typeText.padding(toLength: 9, withPad: " ", startingAt: 0)
            + " " + valueText
        let remainder = max(0, width - 2 - Array(plain).count)
        return "|" + prefix
            + REPLStackDisplay.style(
                typeText.padding(toLength: 9, withPad: " ", startingAt: 0),
                kind: REPLStackDisplay.colorKind(of: value), enabled: colorsEnabled
            )
            + " "
            + REPLStackDisplay.style(
                valueText, kind: REPLStackDisplay.colorKind(of: value),
                enabled: colorsEnabled
            )
            + String(repeating: " ", count: remainder) + "|"
    }

    private func panelRow(_ content: String) -> String {
        "|" + truncated(content, to: width - 2).padding(
            toLength: width - 2, withPad: " ", startingAt: 0
        ) + "|"
    }

    struct SidebarWidthError: Error, CustomStringConvertible {
        let description: String
    }

    private func displayText(for value: Value) -> String {
        let text: String
        if case .string(let string) = value {
            text = String(reflecting: string)
        } else {
            text = value.description
        }
        return String(
            String.UnicodeScalarView(text.unicodeScalars.filter {
                $0.value >= 0x20 && !(
                    $0.value >= 0x7F && $0.value <= 0x9F
                )
            })
        )
    }

    private func truncated(_ text: String, to length: Int) -> String {
        let characters = Array(text)
        guard characters.count > length else { return text }
        guard length > 3 else { return String(characters.prefix(length)) }
        return String(characters.prefix(length - 3)) + "..."
    }

    private func positionRelativeToCursor(rowOffset: Int, column: Int) {
        if rowOffset < 0 {
            writeOutput("\u{1B}[\(-rowOffset)A")
        } else if rowOffset > 0 {
            writeOutput("\u{1B}[\(rowOffset)B")
        }
        writeOutput("\u{1B}[\(column)G")
    }
}

enum REPLStackDisplay {
    static func runtimeType(of value: Value) -> String {
        switch value {
        case .number: return "number"
        case .string: return "string"
        case .bytes: return "bytes"
        case .regex: return "regex"
        case .null: return "null"
        case .error: return "error"
        case .function: return "function"
        case .module: return "module"
        case .boolean: return "boolean"
        case .symbol: return "symbol"
        case .enumeration(let value): return value.typeName
        case .array: return "array"
        case .tuple: return "tuple"
        case .record: return "record"
        case .type: return "type"
        case .shape: return "shape"
        case .fenceTemplate: return "template"
        case .errorType: return "error-type"
        case .structType: return "struct-type"
        case .structure(let structure): return structure.name
        case .resource: return "resource"
        case .fileHandle: return "file"
        case .stdioHandle: return "stream"
        case .task: return "task"
        case .taskState: return "task-state"
        case .httpRequest: return "http-request"
        case .timer: return "timer"
        case .tcpListener: return "tcp-listener"
        case .tcpStream: return "tcp-stream"
        case .boundary: return "boundary"
        }
    }

    enum REPLSyntaxDisplay {
        static func highlight(_ source: String, enabled: Bool) -> String {
            guard enabled else { return source }
            let characters = Array(source)
            var result = ""
            var cursor = 0
            while cursor < characters.count {
                let start = cursor
                if characters[cursor] == "\"", cursor + 1 <= characters.count {
                    cursor += 1
                    var escaped = false
                    while cursor < characters.count {
                        let character = characters[cursor]
                        cursor += 1
                        if character == "\"", !escaped { break }
                        if character == "\\", !escaped {
                            escaped = true
                        } else {
                            escaped = false
                        }
                    }
                    append(String(characters[start..<cursor]), code: 92, to: &result)
                    continue
                }
                if characters[cursor] == "/", cursor + 1 < characters.count,
                   characters[cursor + 1] == "/" {
                    while cursor < characters.count, characters[cursor] != "\n" { cursor += 1 }
                    append(String(characters[start..<cursor]), code: 90, to: &result)
                    continue
                }
                if isNumberStart(characters, at: cursor) {
                    cursor += characters[cursor] == "-" ? 1 : 0
                    while cursor < characters.count, characters[cursor].isNumber { cursor += 1 }
                    if cursor + 1 < characters.count,
                       characters[cursor] == ".", characters[cursor + 1].isNumber {
                        cursor += 2
                        while cursor < characters.count, characters[cursor].isNumber { cursor += 1 }
                    }
                    append(String(characters[start..<cursor]), code: 93, to: &result)
                    continue
                }
                if characters[cursor].isLetter || characters[cursor] == "_" {
                    cursor += 1
                    while cursor < characters.count,
                          characters[cursor].isLetter
                            || characters[cursor].isNumber
                            || characters[cursor] == "_" {
                        cursor += 1
                    }
                    let token = String(characters[start..<cursor])
                    let code = ["true", "false", "null", "self"].contains(token) ? 95 : 94
                    append(token, code: code, to: &result)
                    continue
                }
                if characters[cursor].isWhitespace {
                    cursor += 1
                    result.append(characters[start])
                    continue
                }
                cursor += 1
                append(String(characters[start..<cursor]), code: 95, to: &result)
            }
            return result
        }

        private static func isNumberStart(_ characters: [Character], at index: Int) -> Bool {
            if characters[index].isNumber { return true }
            return characters[index] == "-"
                && index + 1 < characters.count
                && characters[index + 1].isNumber
        }

        private static func append(_ text: String, code: Int, to output: inout String) {
            output += "\u{1B}[\(code)m\(text)\u{1B}[0m"
        }
    }

    static func colorKind(of value: Value) -> String {
        switch value {
        case .structure: return "struct"
        default: return runtimeType(of: value)
        }
    }

    static func highlightedCommand(_ source: String, enabled: Bool) -> String {
        REPLSyntaxDisplay.highlight(source, enabled: enabled)
    }

    static func style(_ text: String, kind: String, enabled: Bool) -> String {
        guard enabled, let code = ansiCode(for: kind) else { return text }
        return "\u{1B}[\(code)m\(text)\u{1B}[0m"
    }

    private static func ansiCode(for kind: String) -> Int? {
        switch kind {
        case "string": return 92
        case "number", "boolean": return 93
        case "null", "keyword", "operator": return 95
        case "function": return 94
        case "struct", "module", "type", "shape", "error-type", "struct-type": return 96
        case "error": return 91
        default:
            return nil
        }
    }
}
