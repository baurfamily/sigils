import Foundation

public struct RegexValue: Hashable, Sendable, CustomStringConvertible {
    public let pattern: String
    public let flags: String

    internal init(pattern: String, flags: String) {
        self.pattern = pattern
        self.flags = flags
    }

    public var description: String {
        var escaped = ""
        var precedingBackslashes = 0
        for character in pattern {
            if character == "/" {
                if precedingBackslashes.isMultiple(of: 2) { escaped.append("\\") }
                escaped.append(character)
                precedingBackslashes = 0
            } else {
                escaped.append(character)
                precedingBackslashes = character == "\\"
                    ? precedingBackslashes + 1
                    : 0
            }
        }
        return "/\(escaped)/\(flags)"
    }

    internal var options: NSRegularExpression.Options {
        var options: NSRegularExpression.Options = [.useUnicodeWordBoundaries]
        if flags.contains("i") { options.insert(.caseInsensitive) }
        if flags.contains("m") { options.insert(.anchorsMatchLines) }
        if flags.contains("s") { options.insert(.dotMatchesLineSeparators) }
        if flags.contains("x") { options.insert(.allowCommentsAndWhitespace) }
        return options
    }

    internal func expression() throws -> NSRegularExpression {
        try NSRegularExpression(pattern: pattern, options: options)
    }
}
