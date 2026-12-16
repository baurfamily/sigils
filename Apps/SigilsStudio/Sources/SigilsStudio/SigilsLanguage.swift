import Combine
import Foundation
import LanguageSupport
import StudioCore
import SwiftUI

public enum SigilsLanguage {
    public static let supportedExtensions: Set<String> = ["sigils", "rune"]

    public static func configuration(
        service: SigilsLanguageService
    ) -> LanguageConfiguration {
        LanguageConfiguration(
            name: "Sigils",
            supportsSquareBrackets: true,
            supportsCurlyBrackets: true,
            stringRegex: /"(?:\\.|[^"\\\n])*"?/,
            characterRegex: nil,
            numberRegex: /-?[0-9]+(?:\.[0-9]+)?/,
            singleLineComment: "//",
            nestedComment: (open: "/*", close: "*/"),
            identifierRegex: /[A-Za-z_][A-Za-z0-9_]*/,
            operatorRegex: /[\{\}\(\)\[\]!#?:=+\-*\/<>&|;,@^%.~]+/,
            reservedIdentifiers: ["true", "false", "null", "self"],
            reservedOperators: [
                "{", "}", "(", ")", "[", "]", "->", "->?", "->!", "!!", "!?", "!~",
                "~!", "!", "?", "@", "^", "&", "#", ":", ";", ",", ".", "+", "-",
                "*", "/", "=", "<", ">", "|", "%",
            ],
            languageService: service
        )
    }
}

public final class SigilsLanguageService: LanguageService, @unchecked Sendable {
    public let events = PassthroughSubject<LanguageServiceEvent, Never>()
    public let diagnostics = CurrentValueSubject<Set<TextLocated<Message>>, Never>([])
    public let completionTriggerCharacters = CurrentValueSubject<[Character], Never>(["!", ".", ":"])
    public let extraActions = CurrentValueSubject<[ExtraAction], Never>([])
    public let definitionRequests = PassthroughSubject<StudioSymbol, Never>()

    private let lock = NSLock()
    private var source = ""
    private var sourceID = "untitled.sigils"
    private var locationService: LocationService?
    private var completionProvider: SigilsCompletionProvider
    private var storedDiagnostics: [StudioDiagnostic] = []
    private var executionLine: StudioExecutionLine?
    private var projectSymbols: [StudioSymbol] = []
    private var projectCompletionCandidates: [StudioCompletionCandidate] = []

    public var isOpen: Bool {
        lock.withLock { locationService != nil }
    }

    public init(
        sourceID: String = "untitled.sigils",
        completionProvider: SigilsCompletionProvider = SigilsCompletionProvider()
    ) {
        self.sourceID = sourceID
        self.completionProvider = completionProvider
    }

    public func openDocument(
        with text: String, locationService: LocationService
    ) async throws {
        let messages = try lock.withLock {
            source = text
            self.locationService = locationService
            return try messagesLocked()
        }
        diagnostics.send(messages)
        events.send(.tokensAvailable(lineRange: nil))
    }

    public func documentDidChange(
        position changeLocation: Int,
        changeInLength delta: Int,
        lineChange deltaLine: Int,
        columnChange deltaColumn: Int,
        newText text: String
    ) async throws {
        let messages = try lock.withLock {
            let nsSource = source as NSString
            let replacementLength = text.utf16.count - delta
            guard changeLocation >= 0,
                  replacementLength >= 0,
                  changeLocation + replacementLength <= nsSource.length else {
                throw StudioLanguageServiceError.invalidEdit
            }
            source = nsSource.replacingCharacters(
                in: NSRange(location: changeLocation, length: replacementLength),
                with: text
            )
            storedDiagnostics.removeAll { diagnostic in
                diagnostic.line == changedLine(in: source, at: changeLocation)
            }
            return try messagesLocked()
        }
        diagnostics.send(messages)
        events.send(.tokensAvailable(lineRange: nil))
    }

    public func closeDocument() async throws {
        lock.withLock {
            locationService = nil
            storedDiagnostics = []
            executionLine = nil
        }
        diagnostics.send([])
    }

    public func completions(
        at location: Int, reason: CompletionTriggerReason
    ) async throws -> Completions {
        let (source, provider, projectCandidates) = lock.withLock {
            (self.source, completionProvider, projectCompletionCandidates)
        }
        var projectProvider = provider
        projectProvider.candidates.append(contentsOf: projectCandidates)
        let items = projectProvider.completions(in: source, at: location)
        return Completions(
            isIncomplete: false,
            items: items.enumerated().map { index, item in
                let candidate = item.candidate
                return Completions.Completion(
                    id: index,
                    rowView: { selected in
                        HStack(spacing: 8) {
                            Image(systemName: candidate.kind.symbolName)
                            Text(candidate.label)
                            if let detail = candidate.detail {
                                Text(detail).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(selected ? .white : .primary)
                    },
                    documentationView: Text(
                        candidate.documentation ?? candidate.detail ?? candidate.label
                    ),
                    selected: index == 0,
                    sortText: candidate.label,
                    filterText: candidate.filterText,
                    insertText: candidate.insertionText,
                    insertRange: item.replacementRange,
                    commitCharacters: [],
                    refine: { nil }
                )
            }
        )
    }

    public func tokens(
        for lineRange: Range<Int>
    ) async throws -> [[(token: LanguageConfiguration.Token, range: NSRange)]] {
        let (source, symbols) = lock.withLock { (self.source, self.projectSymbols) }
        let lineStarts = source.lineStartsUTF16
        let tokens = SigilsTokenization.tokens(in: source)
        return lineRange.map { line in
            guard line >= 0, line < lineStarts.count else { return [] }
            let lineStart = lineStarts[line]
            let lineEnd = line + 1 < lineStarts.count
                ? lineStarts[line + 1]
                : (source as NSString).length
            return tokens.compactMap { token -> (LanguageConfiguration.Token, NSRange)? in
                let range = NSRange(location: token.range.location, length: token.range.length)
                let intersection = range.intersection(
                    NSRange(location: lineStart, length: lineEnd - lineStart)
                )
                guard let intersection, intersection.length > 0 else { return nil }
                let text = (source as NSString).substring(with: token.range)
                let symbol = symbols.first {
                    $0.name == text
                }
                return (
                    symbol.map(\.kind.languageToken) ?? token.kind.languageToken,
                    NSRange(
                        location: intersection.location - lineStart,
                        length: intersection.length
                    )
                )
            }
        }
    }

    public func info(
        at location: Int
    ) async throws -> (view: any View, anchor: NSRange?)? {
        let (source, symbols) = lock.withLock { (self.source, projectSymbols) }
        guard let identifier = source.identifierRange(containing: location),
              let symbol = symbols.first(where: {
                  $0.name == (source as NSString).substring(with: identifier)
              }) else {
            return nil
        }
        let view = VStack(alignment: .leading, spacing: 6) {
            Text(symbol.name).font(.headline.monospaced())
            Text("\(symbol.kind.rawValue) · \(symbol.url.lastPathComponent):\(symbol.line)")
                .foregroundStyle(.secondary)
            Button("Go to Definition") {
                self.definitionRequests.send(symbol)
            }
        }
        .padding(8)
        return (view, identifier)
    }

    public func capabilities() async throws -> (any View)? {
        Text("Sigils lexical highlighting and symbol completion")
    }

    public func setDiagnostics(_ values: [StudioDiagnostic]) throws {
        let messages = try lock.withLock {
            _ = try StudioDiagnosticAdapter.locations(
                for: values, source: source, sourceID: sourceID
            )
            storedDiagnostics = values
            return try messagesLocked()
        }
        diagnostics.send(messages)
    }

    public func setCompletionCandidates(_ candidates: [StudioCompletionCandidate]) {
        lock.withLock {
            completionProvider.candidates = candidates
        }
    }

    public func setProjectSymbols(
        _ symbols: [StudioSymbol],
        completionRoot: URL
    ) {
        lock.withLock {
            projectSymbols = symbols
            projectCompletionCandidates = symbols.map {
                $0.completionCandidate(relativeTo: completionRoot)
            }
        }
        events.send(.tokensAvailable(lineRange: nil))
    }

    public func setExecutionLine(_ oneBasedLine: Int?) throws {
        let messages = try lock.withLock {
            executionLine = try oneBasedLine.map {
                try StudioExecutionDecoration.line($0, sourceID: sourceID, source: source)
            }
            return try messagesLocked()
        }
        diagnostics.send(messages)
    }

    private func messagesLocked() throws -> Set<TextLocated<Message>> {
        let locations = try StudioDiagnosticAdapter.locations(
            for: storedDiagnostics, source: source, sourceID: sourceID
        )
        var messages = Set(
            locations.map {
                TextLocated(
                    location: TextLocation(
                        zeroBasedLine: $0.zeroBasedLine,
                        column: $0.zeroBasedColumn
                    ),
                    entity: Message(
                        category: $0.diagnostic.severity.messageCategory,
                        length: 1,
                        summary: $0.diagnostic.summary,
                        description: $0.diagnostic.detail.map(AttributedString.init)
                    )
                )
            }
        )
        if let executionLine {
            messages.insert(
                TextLocated(
                    location: TextLocation(zeroBasedLine: executionLine.zeroBasedLine, column: 0),
                    entity: Message(
                        category: .live,
                        length: 0,
                        summary: "Paused before line \(executionLine.oneBasedLine).",
                        description: nil
                    )
                )
            )
        }
        return messages
    }

    private func changedLine(in source: String, at offset: Int) -> Int {
        let prefix = (source as NSString).substring(
            to: min(max(0, offset), (source as NSString).length)
        )
        return prefix.reduce(into: 1) { line, scalar in
            if scalar == "\n" { line += 1 }
        }
    }
}

public enum StudioLanguageServiceError: Error {
    case invalidEdit
}

private extension StudioCompletionKind {
    var symbolName: String {
        switch self {
        case .keyword: "k.circle"
        case .operator: "function"
        case .variable: "v.circle"
        case .function: "f.cursive"
        case .struct: "shippingbox"
        case .method: "m.circle"
        case .module: "folder"
        case .error: "exclamationmark.triangle"
        }
    }

    var languageToken: LanguageConfiguration.Token {
        switch self {
        case .variable: .identifier(.variable)
        case .function: .identifier(.function)
        case .struct: .identifier(.type(.struct))
        case .method: .identifier(.method)
        case .module: .identifier(.module)
        case .error: .identifier(.type(.enum))
        case .keyword: .keyword
        case .operator: .operator(nil)
        }
    }
}

private extension StudioDiagnosticSeverity {
    var messageCategory: Message.Category {
        switch self {
        case .error: .error
        case .warning: .warning
        case .informational: .informational
        }
    }
}

private extension SigilsTokenKind {
    var languageToken: LanguageConfiguration.Token {
        switch self {
        case .string: .string
        case .number: .number
        case .keyword: .keyword
        case .comment: .singleLineComment
        case .identifier: .identifier(nil)
        case .declarationOperator, .invocationOperator, .namespaceOperator,
             .interpolationDelimiter, .structuralOperator:
            .operator(nil)
        case .roundBracketOpen: .roundBracketOpen
        case .roundBracketClose: .roundBracketClose
        case .squareBracketOpen: .squareBracketOpen
        case .squareBracketClose: .squareBracketClose
        case .curlyBracketOpen: .curlyBracketOpen
        case .curlyBracketClose: .curlyBracketClose
        }
    }
}

private extension String {
    var lineStartsUTF16: [Int] {
        var starts = [0]
        var offset = 0
        for scalar in unicodeScalars {
            offset += String(scalar).utf16.count
            if scalar == "\n" { starts.append(offset) }
        }
        return starts
    }

    func identifierRange(containing offset: Int) -> NSRange? {
        let ns = self as NSString
        guard offset >= 0, offset <= ns.length else { return nil }
        let candidate = min(offset, max(0, ns.length - 1))
        guard ns.length > 0 else { return nil }
        let utf16Index = String.Index(utf16Offset: candidate, in: self)
        guard
              utf16Index < endIndex else {
            return nil
        }
        func isIdentifierStart(_ character: Character) -> Bool {
            character.isLetter || character == "_"
        }
        func isIdentifierPart(_ character: Character) -> Bool {
            isIdentifierStart(character) || character.isNumber
        }
        var cursor = utf16Index
        if !isIdentifierPart(self[cursor]), offset > 0,
           let previous = index(cursor, offsetBy: -1, limitedBy: startIndex) {
            cursor = previous
        }
        guard isIdentifierPart(self[cursor]) else { return nil }
        var start = cursor
        while start > startIndex {
            let previous = index(before: start)
            guard isIdentifierPart(self[previous]) else { break }
            start = previous
        }
        var end = index(after: cursor)
        while end < endIndex, isIdentifierPart(self[end]) { end = index(after: end) }
        return NSRange(start..<end, in: self)
    }
}
