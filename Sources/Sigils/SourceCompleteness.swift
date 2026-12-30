import Foundation

public enum SourceCompleteness: Sendable {
    case complete
    case incomplete(expected: String)
    case invalid(LanguageError)
}

public enum SourceCompletenessChecker {
    public static func classify(_ source: String) -> SourceCompleteness {
        let characters = Array(source)
        let locations = sourceLocations(source)
        var pending: [(closer: Character, location: SourceLocation)] = []
        var pendingInvalid: LanguageError?
        let closers: [Character: Character] = ["{": "}", "[": "]", "(": ")"]
        var cursor = shebangRange(in: characters)?.upperBound ?? 0

        while cursor < characters.count {
            if startsFenceLiteral(in: characters, at: cursor) {
                guard let end = fenceLiteralEnd(in: characters, from: cursor) else {
                    return .incomplete(expected: "```")
                }
                cursor = end + 1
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
                if !closed {
                    return .incomplete(expected: "*/")
                }
                continue
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "/", characters[cursor + 1] == "/" {
                while cursor < characters.count, !characters[cursor].isNewline { cursor += 1 }
                continue
            }
            if startsWithTripleQuote(characters, at: cursor) {
                let opening = cursor
                cursor += 3
                if cursor == characters.count {
                    return .incomplete(expected: "newline")
                }
                guard characters[cursor].isNewline else {
                    return .invalid(error(
                        "A multiline string opener requires a newline",
                        at: locations[opening]
                    ))
                }
                cursor += 1
                var closed = false
                while cursor < characters.count {
                    if startsWithTripleQuote(characters, at: cursor) {
                        cursor += 3
                        closed = true
                        break
                    }
                    cursor += 1
                }
                if !closed { return .incomplete(expected: "\"\"\"") }
                continue
            }
            if characters[cursor] == "\"" {
                let opening = cursor
                cursor += 1
                var escaped = false
                var closed = false
                while cursor < characters.count {
                    let character = characters[cursor]
                    cursor += 1
                    if character.isNewline {
                        return .invalid(error("Unterminated string", at: locations[opening]))
                    }
                    if character == "\"", !escaped {
                        closed = true
                        break
                    }
                    if character == "\\", !escaped {
                        escaped = true
                    } else {
                        escaped = false
                    }
                }
                if !closed {
                    return .invalid(error("Unterminated string", at: locations[opening]))
                }
                continue
            }
            if startsRegexLiteral(in: characters, at: cursor) {
                let opening = cursor
                if let end = regexLiteralEnd(in: characters, from: cursor) {
                    cursor = end + 1
                    while cursor < characters.count,
                          characters[cursor].isLetter || characters[cursor].isNumber
                            || characters[cursor] == "_" {
                        cursor += 1
                    }
                    continue
                }
                if characters[opening...].contains(where: \.isNewline) {
                    return .invalid(error("Unterminated regex literal", at: locations[opening]))
                }
                return .incomplete(expected: "/")
            }
            if cursor + 1 < characters.count,
               characters[cursor] == "-", characters[cursor + 1] == ">",
               cursor + 2 < characters.count, characters[cursor + 2].isWhitespace {
                let failure = error(
                    "Attach a destination name to ->", at: locations[cursor]
                )
                if pending.isEmpty { return .invalid(failure) }
                pendingInvalid = pendingInvalid ?? failure
            }
            if characters[cursor] == "," {
                var next = cursor + 1
                while next < characters.count, characters[next].isWhitespace { next += 1 }
                if next < characters.count,
                   characters[next] == "," || characters[next] == ")"
                    || characters[next] == "]" || characters[next] == "}" {
                    let failure = error(
                        "Malformed collection separator", at: locations[cursor]
                    )
                    if pending.isEmpty { return .invalid(failure) }
                    pendingInvalid = pendingInvalid ?? failure
                }
            }
            if let closer = closers[characters[cursor]] {
                pending.append((closer, locations[cursor]))
            } else if characters[cursor] == "}" || characters[cursor] == "]"
                        || characters[cursor] == ")" {
                guard let expected = pending.last?.closer,
                      expected == characters[cursor] else {
                    return .invalid(error(
                        "Mismatched closing delimiter", at: locations[cursor]
                    ))
                }
                pending.removeLast()
            }
            cursor += 1
        }
        if let expected = pending.last?.closer {
            return .incomplete(expected: String(expected))
        }
        if let pendingInvalid { return .invalid(pendingInvalid) }
        return .complete
    }

    private static func error(_ message: String, at location: SourceLocation) -> LanguageError {
        LanguageError(
            code: .syntaxError, line: location.line, column: location.column,
            message: message
        )
    }
}
