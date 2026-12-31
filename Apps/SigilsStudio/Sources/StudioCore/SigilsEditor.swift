import Foundation

public struct StudioDocument: Equatable {
    public let id: UUID
    public var source: String
    public private(set) var savedSource: String
    public var selections: [NSRange]
    public var verticalScrollPosition: Double

    public var isDirty: Bool { source != savedSource }

    public init(
        id: UUID = UUID(), source: String = "", savedSource: String? = nil,
        selections: [NSRange] = [NSRange(location: 0, length: 0)],
        verticalScrollPosition: Double = 0
    ) {
        self.id = id
        self.source = source
        self.savedSource = savedSource ?? source
        self.selections = selections
        self.verticalScrollPosition = verticalScrollPosition
    }

    public mutating func markSaved() {
        savedSource = source
    }

    public mutating func replaceSource(_ source: String) {
        self.source = source
    }
}

public enum SigilsTokenKind: String, Equatable, Sendable {
    case string
    case number
    case keyword
    case comment
    case identifier
    case declarationOperator
    case invocationOperator
    case namespaceOperator
    case interpolationDelimiter
    case structuralOperator
    case roundBracketOpen
    case roundBracketClose
    case squareBracketOpen
    case squareBracketClose
    case curlyBracketOpen
    case curlyBracketClose
}

public struct SigilsToken: Equatable, Sendable {
    public let kind: SigilsTokenKind
    public let range: NSRange

    public init(kind: SigilsTokenKind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

public enum SigilsTokenization {
    public static func tokens(in source: String) -> [SigilsToken] {
        let characters = Array(source)
        let utf16Offsets = characters.utf16Offsets()
        var tokens: [SigilsToken] = []
        var cursor = 0
        var inBlockComment = false

        func add(_ kind: SigilsTokenKind, from start: Int, to end: Int) {
            guard start < end else { return }
            tokens.append(
                SigilsToken(
                    kind: kind,
                    range: NSRange(location: utf16Offsets[start], length: utf16Offsets[end] - utf16Offsets[start])
                )
            )
        }

        while cursor < characters.count {
            if inBlockComment {
                let start = cursor
                var closed = false
                while cursor < characters.count {
                    if cursor + 1 < characters.count,
                       characters[cursor] == "*", characters[cursor + 1] == "/" {
                        cursor += 2
                        closed = true
                        break
                    }
                    cursor += 1
                }
                add(.comment, from: start, to: cursor)
                if closed { inBlockComment = false }
                continue
            }

            if startsWith(characters, at: cursor, text: "```") {
                let start = cursor
                cursor = consumeFence(in: characters, from: cursor)
                add(.string, from: start, to: cursor)
                continue
            }

            if isURIStart(characters, at: cursor) {
                cursor = consumeURI(
                    characters, from: cursor, utf16Offsets: utf16Offsets, tokens: &tokens
                )
                continue
            }

            if cursor + 1 < characters.count, characters[cursor] == "/", characters[cursor + 1] == "/" {
                let start = cursor
                while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
                add(.comment, from: start, to: cursor)
                continue
            }

            if cursor + 1 < characters.count, characters[cursor] == "/", characters[cursor + 1] == "*" {
                inBlockComment = true
                continue
            }

            if isRegexStart(characters, at: cursor) {
                let start = cursor
                if let end = regexEnd(characters, from: cursor) {
                    cursor = end + 1
                    while cursor < characters.count,
                          characters[cursor].isLetter || characters[cursor].isNumber
                            || characters[cursor] == "_" {
                        cursor += 1
                    }
                    add(.string, from: start, to: cursor)
                } else {
                    cursor += 1
                    while cursor < characters.count, !characters[cursor].isNewline {
                        cursor += 1
                    }
                    add(.string, from: start, to: cursor)
                }
                continue
            }

            if characters[cursor] == "\"" {
                cursor = consumeString(
                    characters, from: cursor, utf16Offsets: utf16Offsets, tokens: &tokens
                )
                continue
            }

            let character = characters[cursor]
            if character == "-" && cursor + 1 < characters.count, characters[cursor + 1].isSigilsDigit {
                let start = cursor
                cursor += 1
                while cursor < characters.count, characters[cursor].isSigilsDigit { cursor += 1 }
                if cursor + 1 < characters.count,
                   characters[cursor] == ".", characters[cursor + 1].isSigilsDigit {
                    cursor += 2
                    while cursor < characters.count, characters[cursor].isSigilsDigit { cursor += 1 }
                }
                add(.number, from: start, to: cursor)
                continue
            }

            if character.isSigilsDigit {
                let start = cursor
                while cursor < characters.count, characters[cursor].isSigilsDigit { cursor += 1 }
                if cursor + 1 < characters.count,
                   characters[cursor] == ".", characters[cursor + 1].isSigilsDigit {
                    cursor += 2
                    while cursor < characters.count, characters[cursor].isSigilsDigit { cursor += 1 }
                }
                add(.number, from: start, to: cursor)
                continue
            }

            if character.isSigilsIdentifierStart {
                let start = cursor
                cursor += 1
                while cursor < characters.count, characters[cursor].isSigilsIdentifierPart {
                    cursor += 1
                }
                let value = String(characters[start..<cursor])
                add(
                    ["true", "false", "null", "self"].contains(value) ? .keyword : .identifier,
                    from: start, to: cursor
                )
                continue
            }

            let operatorToken = longestOperator(in: characters, at: cursor)
            if let operatorToken {
                add(operatorToken.kind, from: cursor, to: cursor + operatorToken.length)
                cursor += operatorToken.length
                continue
            }

            switch character {
            case "(": add(.roundBracketOpen, from: cursor, to: cursor + 1)
            case ")": add(.roundBracketClose, from: cursor, to: cursor + 1)
            case "[": add(.squareBracketOpen, from: cursor, to: cursor + 1)
            case "]": add(.squareBracketClose, from: cursor, to: cursor + 1)
            case "{": add(.curlyBracketOpen, from: cursor, to: cursor + 1)
            case "}": add(.curlyBracketClose, from: cursor, to: cursor + 1)
            default: break
            }
            cursor += 1
        }

        return tokens
    }

    private static func isRegexStart(_ characters: [Character], at position: Int) -> Bool {
        guard position + 1 < characters.count, characters[position] == "/" else {
            return false
        }
        let next = characters[position + 1]
        if next.isNewline {
            guard regexEnd(characters, from: position) != nil else { return false }
        } else if next.isWhitespace || next == "/" || next == "*" {
            return false
        }
        guard position > 0 else { return true }
        let previous = characters[position - 1]
        return previous.isWhitespace || "([{,:;|".contains(previous)
    }

    private static func regexEnd(_ characters: [Character], from start: Int) -> Int? {
        var cursor = start + 1
        var escaped = false
        var inCharacterClass = false
        var crossedLine = false
        let extended = hasExtendedRegexClosing(characters, from: start)
        while cursor < characters.count {
            let character = characters[cursor]
            if character.isNewline {
                crossedLine = true
                escaped = false
            } else if extended, character == "#", !escaped, !inCharacterClass {
                while cursor < characters.count, !characters[cursor].isNewline {
                    cursor += 1
                }
                continue
            } else if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "[", !inCharacterClass {
                inCharacterClass = true
            } else if character == "]", inCharacterClass {
                inCharacterClass = false
            } else if character == "/", !inCharacterClass {
                let flagsStart = cursor + 1
                var flagsEnd = flagsStart
                while flagsEnd < characters.count,
                      characters[flagsEnd].isLetter || characters[flagsEnd].isNumber
                        || characters[flagsEnd] == "_" {
                    flagsEnd += 1
                }
                let flags = String(characters[flagsStart..<flagsEnd])
                if !crossedLine || flags.contains("x") { return cursor }
            }
            cursor += 1
        }
        return nil
    }

    private static func hasExtendedRegexClosing(
        _ characters: [Character], from start: Int
    ) -> Bool {
        var cursor = start + 1
        var escaped = false
        var inCharacterClass = false
        while cursor < characters.count {
            let character = characters[cursor]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "[", !inCharacterClass {
                inCharacterClass = true
            } else if character == "]", inCharacterClass {
                inCharacterClass = false
            } else if character == "/", !inCharacterClass {
                var flagsEnd = cursor + 1
                while flagsEnd < characters.count,
                      characters[flagsEnd].isLetter || characters[flagsEnd].isNumber
                        || characters[flagsEnd] == "_" {
                    flagsEnd += 1
                }
                if characters[(cursor + 1)..<flagsEnd].contains("x") {
                    return true
                }
            }
            cursor += 1
        }
        return false
    }

    private static func consumeString(
        _ characters: [Character],
        from start: Int,
        utf16Offsets: [Int],
        tokens: inout [SigilsToken]
    ) -> Int {
        let triple = startsWith(characters, at: start, text: "\"\"\"")
        let quoteLength = triple ? 3 : 1
        var cursor = start + quoteLength
        var stringStart = start

        func add(_ kind: SigilsTokenKind, from start: Int, to end: Int) {
            guard start < end else { return }
            tokens.append(
                SigilsToken(
                    kind: kind,
                    range: NSRange(location: utf16Offsets[start], length: utf16Offsets[end] - utf16Offsets[start])
                )
            )
        }

        while cursor < characters.count {
            if !triple, characters[cursor].isNewline {
                add(.string, from: stringStart, to: cursor)
                return cursor
            }
            if triple, startsWith(characters, at: cursor, text: "\"\"\"") {
                cursor += 3
                add(.string, from: stringStart, to: cursor)
                return cursor
            }
            if !triple, characters[cursor] == "\\", cursor + 1 < characters.count {
                cursor += 2
                continue
            }
            if !triple, characters[cursor] == "\"" {
                cursor += 1
                add(.string, from: stringStart, to: cursor)
                return cursor
            }
            if startsWith(characters, at: cursor, text: "{{"),
               !(cursor + 2 < characters.count && characters[cursor + 2] == "{"),
               let close = interpolationClose(in: characters, from: cursor + 2) {
                add(.string, from: stringStart, to: cursor)
                add(.interpolationDelimiter, from: cursor, to: cursor + 2)
                let bodyStart = cursor + 2
                tokenizeExpression(
                    characters, in: bodyStart..<close,
                    utf16Offsets: utf16Offsets, tokens: &tokens
                )
                add(.interpolationDelimiter, from: close, to: close + 2)
                cursor = close + 2
                stringStart = cursor
                continue
            }
            cursor += 1
        }

        add(.string, from: stringStart, to: characters.count)
        return characters.count
    }

    private static func consumeURI(
        _ characters: [Character],
        from start: Int,
        utf16Offsets: [Int],
        tokens: inout [SigilsToken]
    ) -> Int {
        var cursor = start
        var uriStart = start

        func add(_ kind: SigilsTokenKind, from start: Int, to end: Int) {
            guard start < end else { return }
            tokens.append(
                SigilsToken(
                    kind: kind,
                    range: NSRange(location: utf16Offsets[start], length: utf16Offsets[end] - utf16Offsets[start])
                )
            )
        }

        while cursor < characters.count, !characters[cursor].isWhitespace {
            if startsWith(characters, at: cursor, text: "{{"),
               !(cursor + 2 < characters.count && characters[cursor + 2] == "{"),
               let close = interpolationClose(in: characters, from: cursor + 2) {
                add(.string, from: uriStart, to: cursor)
                add(.interpolationDelimiter, from: cursor, to: cursor + 2)
                tokenizeExpression(
                    characters, in: (cursor + 2)..<close,
                    utf16Offsets: utf16Offsets, tokens: &tokens
                )
                add(.interpolationDelimiter, from: close, to: close + 2)
                cursor = close + 2
                uriStart = cursor
                continue
            }
            cursor += 1
        }
        add(.string, from: uriStart, to: cursor)
        return cursor
    }

    private static func isURIStart(_ characters: [Character], at start: Int) -> Bool {
        var cursor = start
        guard cursor < characters.count, characters[cursor].isSigilsIdentifierStart else {
            return false
        }
        cursor += 1
        while cursor < characters.count,
              characters[cursor].isSigilsIdentifierPart
                || ["+", "-", "."].contains(characters[cursor]) {
            cursor += 1
        }
        return cursor + 2 < characters.count
            && characters[cursor] == ":"
            && characters[cursor + 1] == "/"
            && characters[cursor + 2] == "/"
    }

    private static func interpolationClose(in characters: [Character], from start: Int) -> Int? {
        var cursor = start
        var brackets: [Character] = []
        while cursor < characters.count {
            if brackets.isEmpty, startsWith(characters, at: cursor, text: "}}") { return cursor }
            if characters[cursor] == "\"" {
                cursor = consumeQuotedSyntax(in: characters, from: cursor)
                continue
            }
            switch characters[cursor] {
            case "(", "[", "{": brackets.append(characters[cursor])
            case ")", "]", "}":
                if !brackets.isEmpty { brackets.removeLast() }
            default: break
            }
            cursor += 1
        }
        return nil
    }

    private static func consumeQuotedSyntax(in characters: [Character], from start: Int) -> Int {
        var cursor = start + 1
        while cursor < characters.count {
            if characters[cursor] == "\\", cursor + 1 < characters.count {
                cursor += 2
            } else if characters[cursor] == "\"" {
                return cursor + 1
            } else {
                cursor += 1
            }
        }
        return cursor
    }

    private static func consumeFence(in characters: [Character], from start: Int) -> Int {
        var cursor = start + 3
        while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
        guard cursor < characters.count else { return characters.count }
        cursor += 1
        while cursor < characters.count {
            let lineStart = cursor
            var lineEnd = cursor
            while lineEnd < characters.count, !characters[lineEnd].isNewline { lineEnd += 1 }
            let trimmed = characters[lineStart..<lineEnd].drop(
                while: { $0 == " " || $0 == "\t" }
            )
            if trimmed.count == 3, trimmed.allSatisfy({ $0 == "`" }) {
                return lineEnd
            }
            guard lineEnd < characters.count else { return characters.count }
            cursor = lineEnd + 1
        }
        return characters.count
    }

    private static func tokenizeExpression(
        _ characters: [Character],
        in range: Range<Int>,
        utf16Offsets: [Int],
        tokens: inout [SigilsToken]
    ) {
        let expression = String(characters[range])
        let shifted = Self.tokens(in: expression)
        for token in shifted {
            tokens.append(
                SigilsToken(
                    kind: token.kind,
                    range: NSRange(
                        location: utf16Offsets[range.lowerBound] + token.range.location,
                        length: token.range.length
                    )
                )
            )
        }
    }

    private static func startsWith(_ characters: [Character], at index: Int, text: String) -> Bool {
        let candidate = Array(text)
        guard index + candidate.count <= characters.count else { return false }
        return Array(characters[index..<(index + candidate.count)]) == candidate
    }

    private static func longestOperator(
        in characters: [Character], at cursor: Int
    ) -> (kind: SigilsTokenKind, length: Int)? {
        let operators: [(String, SigilsTokenKind)] = [
            ("(?::", .structuralOperator),
            ("?::", .structuralOperator),
            ("#<(", .structuralOperator),
            ("#/", .structuralOperator),
            ("#(", .structuralOperator),
            ("...", .structuralOperator),
            ("->", .declarationOperator),
            ("!!", .invocationOperator),
            ("(?!", .structuralOperator),
            ("!?", .invocationOperator),
            ("!~", .invocationOperator),
            ("~!", .invocationOperator),
            ("=", .structuralOperator),
            ("&!", .structuralOperator),
            ("&", .structuralOperator),
            ("!", .invocationOperator),
            (":", .namespaceOperator),
            ("?", .structuralOperator),
            ("@", .structuralOperator),
            ("^", .structuralOperator),
            ("#", .structuralOperator),
            ("`", .structuralOperator),
            ("|", .structuralOperator),
            (";", .structuralOperator),
            ("+", .structuralOperator),
            ("-", .structuralOperator),
            ("*", .structuralOperator),
            ("/", .structuralOperator),
            ("<", .structuralOperator),
            (">", .structuralOperator),
            (".", .namespaceOperator),
            ("%", .structuralOperator),
            ("~", .structuralOperator),
            (",", .structuralOperator),
        ]
        for (operatorText, kind) in operators {
            if startsWith(characters, at: cursor, text: operatorText) {
                return (kind, operatorText.count)
            }
        }
        return nil
    }
}

public enum StudioDiagnosticSeverity: String, Equatable, Sendable {
    case error
    case warning
    case informational
}

public struct StudioDiagnostic: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let sourceID: String
    public let line: Int
    public let column: Int
    public let severity: StudioDiagnosticSeverity
    public let summary: String
    public let detail: String?

    public init(
        id: UUID = UUID(), sourceID: String, line: Int, column: Int,
        severity: StudioDiagnosticSeverity, summary: String, detail: String? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.line = line
        self.column = column
        self.severity = severity
        self.summary = summary
        self.detail = detail
    }
}

public struct StudioDiagnosticLocation: Equatable, Sendable {
    public let diagnostic: StudioDiagnostic
    public let zeroBasedLine: Int
    public let zeroBasedColumn: Int
}

public enum StudioDiagnosticAdapterError: Error, Equatable {
    case sourceMismatch
    case lineOutOfRange(line: Int)
    case columnOutOfRange(line: Int, column: Int)
}

public enum StudioDiagnosticAdapter {
    public static func locations(
        for diagnostics: [StudioDiagnostic], source: String, sourceID: String
    ) throws -> [StudioDiagnosticLocation] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        return try diagnostics.map { diagnostic in
            guard diagnostic.sourceID == sourceID else {
                throw StudioDiagnosticAdapterError.sourceMismatch
            }
            guard diagnostic.line > 0, diagnostic.line <= lines.count else {
                throw StudioDiagnosticAdapterError.lineOutOfRange(line: diagnostic.line)
            }
            let line = lines[diagnostic.line - 1]
            guard diagnostic.column > 0, diagnostic.column <= line.count + 1 else {
                throw StudioDiagnosticAdapterError.columnOutOfRange(
                    line: diagnostic.line, column: diagnostic.column
                )
            }
            return StudioDiagnosticLocation(
                diagnostic: diagnostic,
                zeroBasedLine: diagnostic.line - 1,
                zeroBasedColumn: diagnostic.column - 1
            )
        }
    }
}

public enum StudioCompletionKind: String, Equatable, Sendable {
    case keyword
    case `operator`
    case variable
    case function
    case `struct`
    case method
    case `enum`
    case module
    case error
}

public struct StudioCompletionCandidate: Equatable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let kind: StudioCompletionKind
    public let filterText: String
    public let insertionText: String
    public let detail: String?
    public let documentation: String?

    public init(
        id: String, label: String, kind: StudioCompletionKind,
        filterText: String? = nil, insertionText: String? = nil,
        detail: String? = nil, documentation: String? = nil
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.filterText = filterText ?? label
        self.insertionText = insertionText ?? label
        self.detail = detail
        self.documentation = documentation
    }
}

public struct StudioCompletionItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let candidate: StudioCompletionCandidate
    public let replacementRange: NSRange
}

public struct SigilsCompletionProvider: Sendable {
    public var candidates: [StudioCompletionCandidate]

    public init(candidates: [StudioCompletionCandidate] = []) {
        self.candidates = candidates
    }

    public func completions(in source: String, at cursor: Int) -> [StudioCompletionItem] {
        guard cursor >= 0, cursor <= (source as NSString).length else { return [] }
        let prefixRange = completionPrefix(in: source, at: cursor)
        let prefix = (source as NSString).substring(with: prefixRange)
        let sourceCandidates = documentDeclarations(in: source)
        var seen = Set<String>()
        let available = (candidates + sourceCandidates + Self.languageCandidates).filter {
            seen.insert("\($0.kind.rawValue):\($0.label)").inserted
        }
        return available
            .filter { candidate in
                prefix.isEmpty || candidate.filterText.lowercased().hasPrefix(prefix.lowercased())
            }
            .sorted { $0.label < $1.label }
            .map {
                StudioCompletionItem(
                    id: $0.id,
                    candidate: $0,
                    replacementRange: prefixRange
                )
            }
    }

    private func completionPrefix(in source: String, at cursor: Int) -> NSRange {
        let cursorIndex = String.Index(utf16Offset: cursor, in: source)
        var startIndex = cursorIndex
        while startIndex > source.startIndex {
            let previous = source.index(before: startIndex)
            guard source[previous].isSigilsIdentifierPart else { break }
            startIndex = previous
        }
        let start = source[..<startIndex].utf16.count
        return NSRange(location: start, length: cursor - start)
    }

    private func documentDeclarations(in source: String) -> [StudioCompletionCandidate] {
        let characters = Array(source)
        var candidates: [StudioCompletionCandidate] = []
        var cursor = 0
        while cursor < characters.count {
            let isFunctionDeclaration = characters[cursor] == "{"
            let isExportedFunction = isFunctionDeclaration
                && cursor + 1 < characters.count && characters[cursor + 1] == ":"
            let isStructDeclaration = isFunctionDeclaration
                && cursor + 1 < characters.count && characters[cursor + 1] == "#"
            let isEnumDeclaration = isFunctionDeclaration
                && cursor + 1 < characters.count && characters[cursor + 1] == "."
            let declarationLength = isExportedFunction || isStructDeclaration
                || isEnumDeclaration ? 2 : 1
            guard isFunctionDeclaration, cursor + declarationLength <= characters.count else {
                cursor += 1
                continue
            }
            var nameStart = cursor + declarationLength
            if isEnumDeclaration, nameStart < characters.count, characters[nameStart] == ":" {
                nameStart += 1
            }
            guard nameStart < characters.count, characters[nameStart].isSigilsIdentifierStart else {
                cursor += 1
                continue
            }
            var end = nameStart + 1
            while end < characters.count, characters[end].isSigilsIdentifierPart { end += 1 }
            let name = String(characters[nameStart..<end])
            candidates.append(
                StudioCompletionCandidate(
                    id: "\(isStructDeclaration ? "struct" : isEnumDeclaration ? "enum" : "function"):\(name)",
                    label: name,
                    kind: isStructDeclaration ? .struct : isEnumDeclaration ? .enum : .function
                )
            )
            cursor = end
        }
        return candidates
    }

    private static let languageCandidates: [StudioCompletionCandidate] = [
        .init(id: "literal:true", label: ".true", kind: .keyword, filterText: "true",
              insertionText: "true"),
        .init(id: "literal:false", label: ".false", kind: .keyword, filterText: "false",
              insertionText: "false"),
        .init(id: "literal:null", label: ".null", kind: .keyword, filterText: "null",
              insertionText: "null"),
        .init(id: "operator:print", label: "!print", kind: .operator, filterText: "print",
              insertionText: "print"),
        .init(id: "operator:stack-clear", label: "!stack:clear", kind: .operator,
              filterText: "clear", insertionText: "clear"),
        .init(id: "operator:stack-clear-all", label: "!stack:clearAll", kind: .operator,
              filterText: "clearAll", insertionText: "clearAll"),
        .init(id: "operator:stack-wrap", label: "!stack:wrap", kind: .operator,
              filterText: "wrap", insertionText: "wrap"),
        .init(id: "operator:stack-drop", label: "!stack:drop", kind: .operator,
              filterText: "drop", insertionText: "drop"),
        .init(id: "operator:stack-duplicate", label: "!stack:duplicate", kind: .operator,
              filterText: "duplicate", insertionText: "duplicate"),
        .init(id: "operator:stack-swap", label: "!stack:swap", kind: .operator,
              filterText: "swap", insertionText: "swap"),
        .init(id: "operator:stack-reverse", label: "!stack:reverse", kind: .operator,
              filterText: "reverse", insertionText: "reverse"),
        .init(id: "operator:stack-depth", label: "!stack:depth", kind: .operator,
              filterText: "depth", insertionText: "depth"),
        .init(id: "operator:stack-peek", label: "!stack:peek", kind: .operator,
              filterText: "peek", insertionText: "peek"),
        .init(id: "operator:stack-dump", label: "!stack:dump", kind: .operator,
              filterText: "dump", insertionText: "dump"),
    ]
}

public struct StudioExecutionLine: Equatable, Sendable {
    public let sourceID: String
    public let oneBasedLine: Int
    public let zeroBasedLine: Int

    public init(
        sourceID: String, oneBasedLine: Int
    ) throws {
        guard oneBasedLine > 0 else {
            throw StudioExecutionDecorationError.invalidLine(oneBasedLine)
        }
        self.sourceID = sourceID
        self.oneBasedLine = oneBasedLine
        self.zeroBasedLine = oneBasedLine - 1
    }
}

public enum StudioExecutionDecorationError: Error, Equatable {
    case invalidLine(Int)
    case lineOutOfRange(Int)
}

public enum StudioExecutionDecoration {
    public static func line(
        _ oneBasedLine: Int, sourceID: String, source: String
    ) throws -> StudioExecutionLine {
        let result = try StudioExecutionLine(sourceID: sourceID, oneBasedLine: oneBasedLine)
        let lineCount = source.split(separator: "\n", omittingEmptySubsequences: false).count
        guard result.zeroBasedLine < lineCount else {
            throw StudioExecutionDecorationError.lineOutOfRange(oneBasedLine)
        }
        return result
    }
}

extension Array where Element == Character {
    func utf16Offsets() -> [Int] {
        var result = [Int]()
        result.reserveCapacity(count + 1)
        var offset = 0
        for character in self {
            result.append(offset)
            offset += String(character).utf16.count
        }
        result.append(offset)
        return result
    }
}

extension Character {
    var isSigilsDigit: Bool { self >= "0" && self <= "9" }
    var isSigilsIdentifierStart: Bool { isLetter || self == "_" }
    var isSigilsIdentifierPart: Bool { isSigilsIdentifierStart || isSigilsDigit }
}
