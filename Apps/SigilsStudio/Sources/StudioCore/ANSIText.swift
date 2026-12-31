import Foundation

public enum ANSITextColour: Equatable, Sendable {
    case defaultColour
    case brightGreen
    case brightYellow
    case brightMagenta
    case brightCyan
}

public struct ANSITextSpan: Equatable, Sendable {
    public let text: String
    public let colour: ANSITextColour
    public let dim: Bool
}

public enum ANSIText {
    public static func spans(in source: String) -> [ANSITextSpan] {
        let characters = Array(source)
        var spans: [ANSITextSpan] = []
        var colour = ANSITextColour.defaultColour
        var dim = false
        var plain = ""
        var cursor = 0

        func flush() {
            guard !plain.isEmpty else { return }
            spans.append(ANSITextSpan(text: plain, colour: colour, dim: dim))
            plain = ""
        }

        while cursor < characters.count {
            if characters[cursor] == "\u{1B}",
               cursor + 1 < characters.count, characters[cursor + 1] == "[" {
                var end = cursor + 2
                while end < characters.count,
                      characters[end].isNumber || characters[end] == ";" {
                    end += 1
                }
                guard end < characters.count, characters[end] == "m" else {
                    if end == characters.count {
                        break
                    }
                    plain.append(characters[cursor])
                    cursor += 1
                    continue
                }
                flush()
                let parameters = String(characters[(cursor + 2)..<end])
                for parameter in parameters.split(separator: ";").compactMap({ Int($0) }) {
                    switch parameter {
                    case 0:
                        colour = .defaultColour
                        dim = false
                    case 2: dim = true
                    case 22: dim = false
                    case 92: colour = .brightGreen
                    case 93: colour = .brightYellow
                    case 95: colour = .brightMagenta
                    case 96: colour = .brightCyan
                    default: break
                    }
                }
                cursor = end + 1
                continue
            }
            plain.append(characters[cursor])
            cursor += 1
        }
        if cursor < characters.count, characters[cursor] == "\u{1B}" {
            flush()
        } else {
            while cursor < characters.count {
                plain.append(characters[cursor])
                cursor += 1
            }
            flush()
        }
        return spans
    }
}
