import Sigils
import Foundation

public struct StackEntry: Sendable {
    public let index: Int
    public let kind: String
    public let text: String
}

public struct ScriptRun: Sendable {
    public let stack: [StackEntry]
    public let output: String
    public let diagnostic: String?
    public let notices: String

    public static func execute(
        _ source: String, importRoot: URL? = nil, allowsFrontmatter: Bool = false
    ) -> ScriptRun {
        if allowsFrontmatter {
            do {
                _ = try RuneCatalog.metadata(in: source)
            } catch {
                return snapshot(stack: [], output: "", diagnostic: String(describing: error))
            }
        }
        var interpreter = Interpreter()
        interpreter.importRoot = importRoot
        interpreter.allowsFrontmatter = allowsFrontmatter
        let result = interpreter.evaluate(source)
        return snapshot(
            stack: interpreter.stack, output: result.output,
            diagnostic: result.error?.description, notices: result.diagnostics
        )
    }

    public static func snapshot(
        stack: [Value], output: String, diagnostic: String?, notices: String = ""
    ) -> ScriptRun {
        let entries = stack.reversed().enumerated().map { index, value in
            let kind: String
            let text: String
            switch value {
            case .number:
                kind = "number"
                text = value.description
            case .string(let string):
                kind = "string"
                text = String(reflecting: string)
            case .null:
                kind = "null"
                text = "null"
            case .error:
                kind = "error"
                text = value.description
            case .function:
                kind = "function"
                text = value.description
            case .module:
                kind = "module"
                text = value.description
            case .boolean:
                kind = "boolean"
                text = value.description
            case .array:
                kind = "array"
                text = value.description
            case .tuple:
                kind = "tuple"
                text = value.description
            case .record:
                kind = "record"
                text = value.description
            case .structType:
                kind = "struct type"
                text = value.description
            case .structure:
                kind = "struct"
                text = value.description
            case .boundary:
                kind = "boundary"
                text = value.description
            }
            return StackEntry(index: index, kind: kind, text: text)
        }
        return ScriptRun(stack: entries, output: output, diagnostic: diagnostic, notices: notices)
    }
}
