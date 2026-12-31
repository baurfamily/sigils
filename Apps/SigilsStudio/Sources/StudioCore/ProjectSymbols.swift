import Foundation

public struct StudioSymbol: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let kind: StudioCompletionKind
    public let url: URL
    public let line: Int
    public let column: Int
    public let range: NSRange
    public let isExported: Bool
    public let isTopLevel: Bool
    public let thrownErrors: [String]
    public let calledFunctions: [String]

    public init(
        name: String, kind: StudioCompletionKind, url: URL,
        line: Int, column: Int, range: NSRange,
        isExported: Bool = false, isTopLevel: Bool = false,
        thrownErrors: [String] = [], calledFunctions: [String] = []
    ) {
        self.id = "\(url.standardizedFileURL.path):\(line):\(column):\(kind.rawValue):\(name)"
        self.name = name
        self.kind = kind
        self.url = url.standardizedFileURL
        self.line = line
        self.column = column
        self.range = range
        self.isExported = isExported
        self.isTopLevel = isTopLevel
        self.thrownErrors = thrownErrors
        self.calledFunctions = calledFunctions
    }

    public func completionCandidate(relativeTo root: URL) -> StudioCompletionCandidate {
        let relativePath = url.path.replacingOccurrences(
            of: root.standardizedFileURL.path + "/",
            with: ""
        )
        return StudioCompletionCandidate(
            id: "project:\(id)",
            label: name,
            kind: kind,
            detail: "\(relativePath):\(line)",
            documentation: "Defined in \(relativePath) at line \(line), column \(column)."
        )
    }
}

public struct ProjectSymbolIndexResult: Sendable {
    public let symbols: [StudioSymbol]
    public let errors: [String]
    public let modificationDates: [URL: Date]
}

public enum ProjectSymbolIndex {
    public static func build(at root: URL) -> ProjectSymbolIndexResult {
        var symbols: [StudioSymbol] = []
        var errors: [String] = []
        var modificationDates: [URL: Date] = [:]
        do {
            for entry in flatten(try ProjectFiles.entries(in: root)) where entry.children == nil {
                let extensionValue = entry.url.pathExtension.lowercased()
                guard StudioCompletionKind.allFileExtensions.contains(extensionValue) else {
                    continue
                }
                do {
                    let values = try entry.url.resourceValues(forKeys: [.contentModificationDateKey])
                    modificationDates[entry.url.standardizedFileURL] = values.contentModificationDate
                    let data = try Data(contentsOf: entry.url)
                    let decoded = try ProjectFiles.decode(data, from: entry.url)
                    symbols.append(contentsOf: scan(decoded.text, url: entry.url))
                } catch {
                    errors.append("\(entry.url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        } catch {
            errors.append("Unable to enumerate project: \(error.localizedDescription)")
        }
        symbols.sort {
            if $0.name != $1.name { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return $0.id < $1.id
        }
        return ProjectSymbolIndexResult(
            symbols: symbols, errors: errors, modificationDates: modificationDates
        )
    }

    public static func scan(_ source: String, url: URL) -> [StudioSymbol] {
        let characters = Array(source)
        let utf16Offsets = characters.utf16Offsets()
        var symbols: [StudioSymbol] = []
        enum BraceContext: Equatable {
            case other
            case function(Int)
            case `struct`
        }
        var braceContexts: [BraceContext] = []
        var inString = false
        var escaped = false
        var inLineComment = false
        var inBlockComment = false
        if url.pathExtension.lowercased() == "rune" {
            symbols.append(
                makeSymbol(
                    name: url.deletingPathExtension().lastPathComponent,
                    kind: .module,
                    characterOffset: 0,
                    characters: characters,
                    utf16Offsets: utf16Offsets,
                    url: url,
                    isExported: false,
                    isTopLevel: true
                )
            )
        }

        var cursor = 0
        while cursor < characters.count {
            if inLineComment {
                if characters[cursor].isNewline { inLineComment = false }
                cursor += 1
                continue
            }
            if inBlockComment {
                if cursor + 1 < characters.count,
                   characters[cursor] == "*", characters[cursor + 1] == "/" {
                    inBlockComment = false
                    cursor += 2
                } else {
                    cursor += 1
                }
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                } else if characters[cursor] == "\\" {
                    escaped = true
                } else if characters[cursor] == "\"" {
                    inString = false
                }
                cursor += 1
                continue
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "/", characters[cursor + 1] == "/" {
                inLineComment = true
                cursor += 2
                continue
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "/", characters[cursor + 1] == "*" {
                inBlockComment = true
                cursor += 2
                continue
            }
            if characters[cursor] == "\"" {
                inString = true
                cursor += 1
                continue
            }
            if characters[cursor] == "}" {
                if !braceContexts.isEmpty { braceContexts.removeLast() }
                cursor += 1
                continue
            }

            var kind: StudioCompletionKind?
            var nameStart = cursor
            var isExported = false
            var opensFunction = false
            var opensStruct = false
            var opensEnum = false
            let isTopLevel = !braceContexts.contains {
                if case .function = $0 { return true }
                return $0 == .struct
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "!", characters[cursor + 1] == "$" {
                var end = cursor + 2
                let nameStart = end
                while end < characters.count,
                      characters[end].isSigilsIdentifierPart
                        || (characters[end] == "-" && end + 1 < characters.count
                            && characters[end + 1].isSigilsIdentifierStart) {
                    end += 1
                }
                if end > nameStart {
                    let name = String(characters[nameStart..<end])
                    if let functionIndex = braceContexts.reversed().compactMap({ context in
                        if case .function(let index) = context { return index }
                        return nil
                    }).first {
                        var symbol = symbols[functionIndex]
                        if !symbol.thrownErrors.contains(name) {
                            symbol = StudioSymbol(
                                name: symbol.name, kind: symbol.kind, url: symbol.url,
                                line: symbol.line, column: symbol.column, range: symbol.range,
                                isExported: symbol.isExported, isTopLevel: symbol.isTopLevel,
                                thrownErrors: symbol.thrownErrors + [name],
                                calledFunctions: symbol.calledFunctions
                            )
                            symbols[functionIndex] = symbol
                        }
                    }
                }
                cursor = max(end, cursor + 1)
                continue
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "!", characters[cursor + 1] != "!" {
                var end = cursor + 1
                let nameStart = end
                while end < characters.count,
                      characters[end].isSigilsIdentifierPart || characters[end] == ":" {
                    end += 1
                }
                if end > nameStart,
                   let functionIndex = braceContexts.reversed().compactMap({ context in
                       if case .function(let index) = context { return index }
                       return nil
                   }).first {
                    let reference = String(characters[nameStart..<end])
                    let called = reference.split(separator: ":").last.map(String.init) ?? reference
                    var symbol = symbols[functionIndex]
                    if !symbol.calledFunctions.contains(called) {
                        symbol = StudioSymbol(
                            name: symbol.name, kind: symbol.kind, url: symbol.url,
                            line: symbol.line, column: symbol.column, range: symbol.range,
                            isExported: symbol.isExported, isTopLevel: symbol.isTopLevel,
                            thrownErrors: symbol.thrownErrors,
                            calledFunctions: symbol.calledFunctions + [called]
                        )
                        symbols[functionIndex] = symbol
                    }
                }
                cursor = max(end, cursor + 1)
                continue
            }
            if characters[cursor] == "{",
               cursor + 2 < characters.count,
               characters[cursor + 1] == ":" {
                let enclosing = braceContexts.reversed().first {
                    if case .function = $0 { return true }
                    return $0 == .struct
                }
                kind = enclosing == .struct ? .method : .function
                opensFunction = true
                nameStart = cursor + 2
                isExported = true
            } else if characters[cursor] == "{",
                      cursor + 2 < characters.count,
                      characters[cursor + 1] == "#" {
                kind = .struct
                opensStruct = true
                nameStart = cursor + 2
                if nameStart < characters.count, characters[nameStart] == ":" {
                    isExported = true
                    nameStart += 1
                }
            } else if characters[cursor] == "{",
                      cursor + 1 < characters.count,
                      characters[cursor + 1] == "." {
                kind = .enum
                opensEnum = true
                nameStart = cursor + 2
                if nameStart < characters.count, characters[nameStart] == ":" {
                    isExported = true
                    nameStart += 1
                }
            } else if characters[cursor] == "{",
                      cursor + 1 < characters.count,
                      characters[cursor + 1] == "$" {
                kind = .error
                nameStart = cursor + 2
            } else if characters[cursor] == "-", cursor + 1 < characters.count,
                      characters[cursor + 1] == ">" {
                kind = .variable
                nameStart = cursor + 2
                if nameStart < characters.count, characters[nameStart] == ":" {
                    isExported = true
                    nameStart += 1
                }
                if nameStart < characters.count,
                   (characters[nameStart] == "?" || characters[nameStart] == "!") {
                    nameStart += 1
                }
                while nameStart < characters.count, characters[nameStart].isWhitespace {
                    nameStart += 1
                }
            }
            guard let kind, nameStart < characters.count,
                  characters[nameStart].isSigilsIdentifierStart else {
                if characters[cursor] == "{" { braceContexts.append(.other) }
                cursor += 1
                continue
            }
            var end = nameStart + 1
            while end < characters.count,
                  characters[end].isSigilsIdentifierPart
                    || (kind == .error && characters[end] == "-"
                        && end + 1 < characters.count
                        && characters[end + 1].isSigilsIdentifierStart) {
                end += 1
            }
            symbols.append(
                makeSymbol(
                    name: String(characters[nameStart..<end]),
                    kind: kind,
                    characterOffset: nameStart,
                    characters: characters,
                    utf16Offsets: utf16Offsets,
                    url: url,
                    isExported: isExported,
                    isTopLevel: isTopLevel
                )
            )
            if opensFunction {
                braceContexts.append(.function(symbols.count - 1))
            } else if opensStruct {
                braceContexts.append(.struct)
            } else if opensEnum {
                braceContexts.append(.other)
            } else if characters[cursor] == "{" {
                braceContexts.append(.other)
            }
            cursor = end
        }
        var changed = true
        while changed {
            changed = false
            for index in symbols.indices {
                let inherited = symbols[index].calledFunctions.flatMap { called in
                    symbols.filter { $0.name == called }.flatMap(\.thrownErrors)
                }
                let combined = Array(Set(symbols[index].thrownErrors + inherited)).sorted()
                guard combined != symbols[index].thrownErrors else { continue }
                let symbol = symbols[index]
                symbols[index] = StudioSymbol(
                    name: symbol.name, kind: symbol.kind, url: symbol.url,
                    line: symbol.line, column: symbol.column, range: symbol.range,
                    isExported: symbol.isExported, isTopLevel: symbol.isTopLevel,
                    thrownErrors: combined, calledFunctions: symbol.calledFunctions
                )
                changed = true
            }
        }
        return symbols
    }

    private static func flatten(_ entries: [ProjectEntry]) -> [ProjectEntry] {
        entries.flatMap { entry in
            guard let children = entry.children else { return [entry] }
            return [entry] + flatten(children)
        }
    }

    private static func makeSymbol(
        name: String,
        kind: StudioCompletionKind,
        characterOffset: Int,
        characters: [Character],
        utf16Offsets: [Int],
        url: URL,
        isExported: Bool,
        isTopLevel: Bool
    ) -> StudioSymbol {
        let prefix = String(characters[..<characterOffset])
        let line = prefix.reduce(into: 1) { line, character in
            if character == "\n" { line += 1 }
        }
        let lineStart = prefix.lastIndex(of: "\n").map { prefix.index(after: $0) } ?? prefix.startIndex
        let column = prefix[lineStart...].utf16.count + 1
        let utf16Location = utf16Offsets[min(characterOffset, utf16Offsets.count - 1)]
        return StudioSymbol(
            name: name,
            kind: kind,
            url: url,
            line: line,
            column: column,
            range: NSRange(location: utf16Location, length: name.utf16.count),
            isExported: isExported,
            isTopLevel: isTopLevel
        )
    }
}

private extension StudioCompletionKind {
    static let allFileExtensions: Set<String> = ["sigils", "rune"]
}

