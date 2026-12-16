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

    public init(
        name: String, kind: StudioCompletionKind, url: URL,
        line: Int, column: Int, range: NSRange,
        isExported: Bool = false, isTopLevel: Bool = false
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
        enum BraceContext { case other, function, `struct` }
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
            let isTopLevel = !braceContexts.contains { $0 == .function || $0 == .struct }
            if characters[cursor] == "{",
               cursor + 2 < characters.count,
               characters[cursor + 1] == ":" {
                let enclosing = braceContexts.reversed().first {
                    $0 == .struct || $0 == .function
                }
                kind = enclosing == .struct ? .method : .function
                braceContexts.append(.function)
                nameStart = cursor + 2
                isExported = true
            } else if characters[cursor] == "{",
                      cursor + 2 < characters.count,
                      characters[cursor + 1] == "#" {
                kind = .struct
                braceContexts.append(.struct)
                nameStart = cursor + 2
                if nameStart < characters.count, characters[nameStart] == ":" {
                    isExported = true
                    nameStart += 1
                }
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
            if characters[cursor] == "{", kind == nil {
                braceContexts.append(.other)
            }
            guard let kind, nameStart < characters.count,
                  characters[nameStart].isSigilsIdentifierStart else {
                cursor += 1
                continue
            }
            var end = nameStart + 1
            while end < characters.count, characters[end].isSigilsIdentifierPart { end += 1 }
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
            cursor = end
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

