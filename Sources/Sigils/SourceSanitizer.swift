import Foundation

internal struct SanitizedSource: Sendable {
    let characters: [Character]
    let locations: [SourceLocation]
    let error: LanguageError?
}

internal func sanitizeSource(
    _ source: String, allowingFrontmatter: Bool, allowingShebang: Bool = true
) -> SanitizedSource {
    var characters = Array(source)
    var locations = sourceLocations(source)

    let hasBOM = characters.first == "\u{FEFF}"
    let shebang = allowingShebang ? shebangRange(in: characters) : nil
    if hasBOM {
        characters[0] = " "
    }
    if let shebang {
        for index in shebang where !characters[index].isNewline {
            characters[index] = " "
        }
    }
    let leadingMetadataStart = shebang?.upperBound ?? (hasBOM ? 1 : 0)

    if allowingFrontmatter {
        let frontmatter = frontmatterRange(
            in: characters, startingAt: leadingMetadataStart
        )
        if frontmatter.started && frontmatter.range == nil {
            let position = leadingMetadataStart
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
        if startsFenceLiteral(in: characters, at: cursor) {
            if let end = fenceLiteralEnd(in: characters, from: cursor) {
                if let error = sanitizeInterpolationBodies(in: &characters, range: cursor...end) {
                    lexicalError = error
                    break
                }
                cursor = end + 1
            } else {
                cursor = characters.count
            }
            continue
        }
        if characterStartsWithQuote(characters[cursor]) {
            if let end = quotedLiteralEnd(in: characters, from: cursor) {
                if let error = sanitizeInterpolationBodies(in: &characters, range: cursor...end) {
                    lexicalError = error
                    break
                }
                cursor = end + 1
            } else {
                cursor += startsWithTripleQuote(characters, at: cursor) ? 3 : 1
                while cursor < characters.count {
                    if !characters[cursor].isNewline { break }
                    cursor += 1
                }
            }
            continue
        }

        if isURIStart(in: characters, at: cursor) {
            cursor = uriEnd(in: characters, from: cursor)
            continue
        }

        if startsRegexLiteral(in: characters, at: cursor),
           let end = regexLiteralEnd(in: characters, from: cursor) {
            cursor = end + 1
            while cursor < characters.count,
                  characters[cursor].isLetter || characters[cursor].isNumber
                    || characters[cursor] == "_" {
                cursor += 1
            }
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

internal func isURIStart(in characters: [Character], at position: Int) -> Bool {
    var cursor = position
    guard cursor < characters.count,
          (characters[cursor] == "_" || characters[cursor].isLetter) else { return false }
    while cursor < characters.count,
          characters[cursor] == "_" || characters[cursor].isLetter
            || characters[cursor].isNumber || characters[cursor] == "+" || characters[cursor] == "-" {
        cursor += 1
    }
    return cursor + 2 < characters.count
        && characters[cursor] == ":"
        && characters[cursor + 1] == "/"
        && characters[cursor + 2] == "/"
}

internal func uriEnd(in characters: [Character], from position: Int) -> Int {
    var cursor = position
    while cursor < characters.count {
        if cursor + 1 < characters.count,
           characters[cursor] == "{", characters[cursor + 1] == "{",
           !(cursor + 2 < characters.count && characters[cursor + 2] == "{"),
           let end = interpolationEnd(in: characters, from: cursor) {
            cursor = end + 1
            continue
        }
        if characters[cursor].isWhitespace { break }
        cursor += 1
    }
    return cursor
}

internal func characterStartsWithQuote(_ character: Character) -> Bool {
    character.unicodeScalars.first == "\""
}

internal func startsRegexLiteral(in characters: [Character], at position: Int) -> Bool {
    guard position + 1 < characters.count, characters[position] == "/" else {
        return false
    }
    let next = characters[position + 1]
    if next.isNewline {
        guard regexLiteralEnd(in: characters, from: position) != nil else { return false }
    } else if next.isWhitespace || next == "/" || next == "*" {
        return false
    }
    guard position == 0 else {
        let previous = characters[position - 1]
        return previous.isWhitespace || "([{,:;|".contains(previous)
    }
    return true
}

internal func regexLiteralEnd(in characters: [Character], from start: Int) -> Int? {
    guard start < characters.count, characters[start] == "/" else { return nil }
    var cursor = start + 1
    var escaped = false
    var inCharacterClass = false
    var crossedLine = false
    let extended = hasExtendedRegexClosing(in: characters, from: start)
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
            if !crossedLine || flags.contains("x") {
                return cursor
            }
        }
        cursor += 1
    }
    return nil
}

private func hasExtendedRegexClosing(in characters: [Character], from start: Int) -> Bool {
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

internal func startsWithTripleQuote(_ characters: [Character], at position: Int) -> Bool {
    position + 2 < characters.count
        && characters[position] == "\""
        && characters[position + 1] == "\""
        && characters[position + 2] == "\""
}

internal func startsFenceLiteral(in characters: [Character], at position: Int) -> Bool {
    position + 2 < characters.count
        && characters[position] == "`"
        && characters[position + 1] == "`"
        && characters[position + 2] == "`"
}

internal func fenceLiteralEnd(in characters: [Character], from start: Int) -> Int? {
    guard startsFenceLiteral(in: characters, at: start) else { return nil }
    var lineStart = start
    while lineStart > 0, !characters[lineStart - 1].isNewline { lineStart -= 1 }
    let indentation = start - lineStart
    var cursor = start + 3
    while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
    guard cursor < characters.count else { return nil }
    cursor += 1

    while cursor < characters.count {
        let closingStart = cursor + indentation
        var lineEnd = cursor
        while lineEnd < characters.count, !characters[lineEnd].isNewline { lineEnd += 1 }
        if closingStart + 3 <= lineEnd,
           characters[cursor..<closingStart].allSatisfy({ $0 == " " }),
           startsFenceLiteral(in: characters, at: closingStart),
           characters[(closingStart + 3)..<lineEnd].allSatisfy({ $0 == " " || $0 == "\t" }) {
            return closingStart + 2
        }
        guard lineEnd < characters.count else { return nil }
        cursor = lineEnd + 1
    }
    return nil
}

internal func quotedLiteralEnd(in characters: [Character], from start: Int) -> Int? {
    guard characterStartsWithQuote(characters[start]) else { return nil }
    if startsWithTripleQuote(characters, at: start) {
        var cursor = start + 3
        while cursor + 2 < characters.count {
            if startsWithTripleQuote(characters, at: cursor) { return cursor + 2 }
            cursor += 1
        }
        return nil
    }

    var cursor = start + 1
    while cursor < characters.count {
        if characters[cursor] == "\\" {
            cursor += min(2, characters.count - cursor)
            continue
        }
        if cursor + 2 < characters.count,
           characters[cursor] == "{", characters[cursor + 1] == "{",
           characters[cursor + 2] != "{" {
            guard let end = interpolationEnd(in: characters, from: cursor) else { return nil }
            cursor = end + 1
            continue
        }
        if characters[cursor] == "\"" { return cursor }
        if characters[cursor].isNewline { return nil }
        cursor += 1
    }
    return nil
}

private func interpolationEnd(in characters: [Character], from opening: Int) -> Int? {
    var pending: [Character] = []
    var cursor = opening + 2
    while cursor < characters.count {
        if cursor + 1 < characters.count,
           characters[cursor] == "/", characters[cursor + 1] == "/" {
            cursor += 2
            while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
            continue
        }
        if cursor + 1 < characters.count,
           characters[cursor] == "/", characters[cursor + 1] == "*" {
            cursor += 2
            var closed = false
            while cursor + 1 < characters.count {
                if characters[cursor] == "*", characters[cursor + 1] == "/" {
                    cursor += 2
                    closed = true
                    break
                }
                cursor += 1
            }
            if !closed { return nil }
            continue
        }
        if characterStartsWithQuote(characters[cursor]) {
            guard let end = quotedLiteralEnd(in: characters, from: cursor) else { return nil }
            cursor = end + 1
            continue
        }
        if startsRegexLiteral(in: characters, at: cursor) {
            guard let end = regexLiteralEnd(in: characters, from: cursor) else { return nil }
            cursor = end + 1
            while cursor < characters.count,
                  characters[cursor].isLetter || characters[cursor].isNumber
                    || characters[cursor] == "_" {
                cursor += 1
            }
            continue
        }
        if pending.isEmpty, cursor + 1 < characters.count,
           characters[cursor] == "}", characters[cursor + 1] == "}" {
            return cursor + 1
        }
        switch characters[cursor] {
        case "{", "[", "(":
            pending.append(["{": "}", "[": "]", "(": ")"][characters[cursor]]!)
        case "}", "]", ")":
            guard pending.popLast() == characters[cursor] else { return nil }
        default:
            break
        }
        cursor += 1
    }
    return nil
}

private func sanitizeInterpolationBodies(
    in characters: inout [Character], range: ClosedRange<Int>
) -> LanguageError? {
    var cursor = range.lowerBound
    while cursor <= range.upperBound {
        if cursor + 2 <= range.upperBound,
           characters[cursor] == "{", characters[cursor + 1] == "{",
           characters[cursor + 2] != "{" {
            guard let closing = interpolationEnd(in: characters, from: cursor),
                  closing <= range.upperBound else {
                return nil
            }
            let bodyStart = cursor + 2
            let bodyEnd = closing - 1
            let sanitized = sanitizeSource(
                String(characters[bodyStart..<bodyEnd]), allowingFrontmatter: false,
                allowingShebang: false
            )
            if let error = sanitized.error { return error }
            for index in bodyStart..<bodyEnd {
                characters[index] = sanitized.characters[index - bodyStart]
            }
            cursor = closing + 1
            continue
        }
        cursor += 1
    }
    return nil
}

internal func shebangRange(in characters: [Character]) -> Range<Int>? {
    let start = characters.first == "\u{FEFF}" ? 1 : 0
    guard start + 1 < characters.count,
          characters[start] == "#", characters[start + 1] == "!" else {
        return nil
    }
    var end = start + 2
    while end < characters.count, !characters[end].isNewline { end += 1 }
    if end < characters.count { end += 1 }
    return start..<end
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

internal func sourceLocations(_ source: String) -> [SourceLocation] {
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
