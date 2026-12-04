import Foundation

internal struct SanitizedSource: Sendable {
    let characters: [Character]
    let locations: [SourceLocation]
    let error: LanguageError?
}

internal func sanitizeSource(_ source: String, allowingFrontmatter: Bool) -> SanitizedSource {
    var characters = Array(source)
    var locations = sourceLocations(source)

    let hasBOM = characters.first == "\u{FEFF}"
    if hasBOM {
        characters[0] = " "
    }

    if allowingFrontmatter {
        let frontmatter = frontmatterRange(in: characters, startingAt: hasBOM ? 1 : 0)
        if frontmatter.started && frontmatter.range == nil {
            let position = hasBOM ? 1 : 0
            return SanitizedSource(
                characters: characters,
                locations: locations,
                error: LanguageError(
                    code: .syntaxError,
                    line: locations[position].line,
                    column: locations[position].column,
                    message: "Unterminated rune frontmatter"
                )
            )
        }
        for index in frontmatter.range ?? (0..<0) where !characters[index].isNewline {
            characters[index] = " "
        }
    }

    var cursor = 0
    var lexicalError: LanguageError?
    while cursor < characters.count {
        if characterStartsWithQuote(characters[cursor]) {
            cursor += 1
            while cursor < characters.count, characters[cursor] != "\"" {
                if characters[cursor].isNewline { break }
                cursor += 1
            }
            if cursor < characters.count, characters[cursor] == "\"" { cursor += 1 }
            continue
        }

        if cursor + 1 < characters.count,
           characters[cursor] == "/", characters[cursor + 1] == "/" {
            characters[cursor] = " "
            characters[cursor + 1] = " "
            cursor += 2
            while cursor < characters.count, !characters[cursor].isNewline {
                characters[cursor] = " "
                cursor += 1
            }
            continue
        }

        if cursor + 1 < characters.count,
           characters[cursor] == "/", characters[cursor + 1] == "*" {
            let opening = cursor
            characters[cursor] = " "
            characters[cursor + 1] = " "
            cursor += 2
            var closed = false
            while cursor < characters.count {
                if cursor + 1 < characters.count,
                   characters[cursor] == "*", characters[cursor + 1] == "/" {
                    characters[cursor] = " "
                    characters[cursor + 1] = " "
                    cursor += 2
                    closed = true
                    break
                }
                if !characters[cursor].isNewline { characters[cursor] = " " }
                cursor += 1
            }
            if !closed {
                lexicalError = LanguageError(
                    code: .syntaxError,
                    line: locations[opening].line,
                    column: locations[opening].column,
                    message: "Unterminated block comment"
                )
                break
            }
            continue
        }

        cursor += 1
    }

    if locations.isEmpty { locations = [SourceLocation(line: 1, column: 1)] }
    return SanitizedSource(characters: characters, locations: locations, error: lexicalError)
}

internal func characterStartsWithQuote(_ character: Character) -> Bool {
    character.unicodeScalars.first == "\""
}

private func frontmatterRange(
    in characters: [Character], startingAt start: Int
) -> (started: Bool, range: Range<Int>?) {
    var cursor = start
    guard cursor + 3 < characters.count,
          characters[cursor] == "-", characters[cursor + 1] == "-",
          characters[cursor + 2] == "-", characters[cursor + 3].isNewline else {
        return (false, nil)
    }
    let openingStart = cursor
    cursor += 3
    while cursor < characters.count {
        if characters[cursor].isNewline {
            cursor += 1
            continue
        }
        let lineStart = cursor
        while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
        if characters[lineStart..<cursor].allSatisfy({ $0 == "-" }) && cursor - lineStart == 3 {
            if cursor < characters.count { cursor += 1 }
            return (true, openingStart..<cursor)
        }
    }
    return (true, nil)
}

private func sourceLocations(_ source: String) -> [SourceLocation] {
    var locations: [SourceLocation] = []
    var line = 1
    var column = 1
    for character in source {
        locations.append(SourceLocation(line: line, column: column))
        if character.isNewline { line += 1; column = 1 }
        else { column += 1 }
    }
    locations.append(SourceLocation(line: line, column: column))
    return locations
}
