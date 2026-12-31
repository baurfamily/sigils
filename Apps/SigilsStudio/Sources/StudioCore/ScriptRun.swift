import Sigils
import Foundation

public struct StackEntry: Sendable {
    public let index: Int
    public let kind: String
    public let text: String
    public let detail: String?
    public let children: [InspectorValue]
}

public struct InspectorValue: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let kind: String
    public let text: String
    public let children: [InspectorValue]
}

public enum InspectorColorKind: String, Sendable {
    case text
    case string
    case number
    case boolean
    case null
    case function
    case `struct`
    case module
    case error
    case `operator`

    public init(valueKind: String) {
        switch valueKind {
        case "string": self = .string
        case "number": self = .number
        case "boolean": self = .boolean
        case "null": self = .null
        case "function", "method": self = .function
        case "struct", "struct type", "type", "shape": self = .struct
        case "module": self = .module
        case "error": self = .error
        case "operator", "keyword": self = .operator
        default: self = .text
        }
    }
}

public struct BindingEntry: Sendable {
    public let name: String
    public let kind: String
    public let text: String
    public let detail: String?
    public let children: [InspectorValue]
}

public struct TypeEntry: Sendable {
    public let name: String
    public let kind: String
    public let detail: String
    public let members: [String]
}

public struct TaskEntry: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let kind: String
    public let state: String
    public let cancellable: Bool
}

public struct ScriptWarning: Sendable {
    public let message: String
    public let url: URL?
    public let line: Int
    public let column: Int

    public var displayMessage: String {
        guard let url else { return message }
        let absolutePrefix = "\(url.path):"
        let location = message.hasPrefix(absolutePrefix)
            ? String(message.dropFirst(absolutePrefix.count))
            : message
        return "\(url.lastPathComponent):\(location)"
    }

}

public struct ScriptRun: Sendable {
    public let stack: [StackEntry]
    public let bindings: [BindingEntry]
    public let types: [TypeEntry]
    public let tasks: [TaskEntry]
    public let output: String
    public let standardError: String
    public let diagnostic: String?
    public let diagnosticURL: URL?
    public let diagnosticLine: Int?
    public let diagnosticColumn: Int?
    public let notices: String
    public let warnings: String
    public let warningEntries: [ScriptWarning]

    public var displayDiagnostic: String? {
        guard let diagnostic else { return nil }
        guard let diagnosticURL else { return diagnostic }
        let absolutePrefix = "\(diagnosticURL.path):"
        let location = diagnostic.hasPrefix(absolutePrefix)
            ? String(diagnostic.dropFirst(absolutePrefix.count))
            : diagnostic
        return "\(diagnosticURL.lastPathComponent):\(location)"
    }

    public func replacingTasks(_ tasks: [TaskEntry]) -> ScriptRun {
        ScriptRun(
            stack: stack, bindings: bindings, types: types, tasks: tasks,
            output: output, standardError: standardError, diagnostic: diagnostic,
            diagnosticURL: diagnosticURL, diagnosticLine: diagnosticLine,
            diagnosticColumn: diagnosticColumn, notices: notices, warnings: warnings,
            warningEntries: warningEntries
        )
    }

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
        interpreter.stdoutSupportsANSI = true
        interpreter.allowsFrontmatter = allowsFrontmatter
        let result = interpreter.evaluate(source)
        return snapshot(
            stack: interpreter.stack, bindings: interpreter.variables, output: result.output,
            standardError: result.standardError, diagnostic: result.error?.description,
            notices: result.diagnostics, handledErrors: result.handledErrors,
            tasks: interpreter.taskSnapshots()
        )
    }

    public static func snapshot(
        stack: [Value], bindings: [String: Value] = [:],
        output: String, standardError: String = "", diagnostic: String?, notices: String = "",
        warnings: String = "", handledErrors: [LanguageError] = [],
        completeOutput: String = "", completeStandardError: String = "",
        diagnosticURL: URL? = nil, diagnosticLine: Int? = nil, diagnosticColumn: Int? = nil,
        fallbackSourceURL: URL? = nil, tasks: [RuntimeTaskSnapshot] = []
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
            case .bytes:
                kind = "bytes"
                text = value.description
            case .regex:
                kind = "regex"
                text = value.description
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
            case .symbol:
                kind = "symbol"
                text = value.description
            case .enumeration(let enumeration):
                kind = enumeration.typeName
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
            case .type:
                kind = "type"
                text = value.description
            case .shape:
                kind = "shape"
                text = value.description
            case .fenceTemplate:
                kind = "template"
                text = value.description
            case .errorType:
                kind = "error type"
                text = value.description
            case .structType:
                kind = "struct type"
                text = value.description
            case .structure:
                kind = "struct"
                text = value.description
            case .resource:
                kind = "resource"
                text = value.description
            case .fileHandle:
                kind = "file handle"
                text = value.description
            case .stdioHandle:
                kind = "standard stream"
                text = value.description
            case .task:
                kind = "task"
                text = value.description
            case .timer:
                kind = "timer"
                text = value.description
            case .tcpListener:
                kind = "TCP listener"
                text = value.description
            case .tcpStream:
                kind = "TCP stream"
                text = value.description
            case .taskState:
                kind = "task state"
                text = value.description
            case .httpRequest:
                kind = "HTTP request"
                text = value.description
            case .boundary:
                kind = "boundary"
                text = value.description
            }
            let detail = if case .function(let function) = value {
                function.source
            } else {
                nil as String?
            }
            return StackEntry(
                index: index, kind: kind, text: text, detail: detail,
                children: inspect(value)
            )
        }
        let bindingEntries = bindings.map {
            let (kind, text) = display($0.value)
            let detail = if case .function(let function) = $0.value {
                function.source
            } else {
                nil as String?
            }
            return BindingEntry(
                name: $0.key, kind: kind, text: text, detail: detail,
                children: inspect($0.value)
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var typeEntries = bindings.compactMap { name, value -> TypeEntry? in
            switch value {
            case .function:
                return TypeEntry(name: name, kind: "function", detail: value.description, members: [])
            case .structType(let definition):
                return TypeEntry(
                    name: definition.name, kind: "struct",
                    detail: "<struct \(definition.name)>", members: definition.methodNames
                )
            case .module:
                return TypeEntry(name: name, kind: "module", detail: value.description, members: [])
            case .type, .shape:
                return TypeEntry(name: name, kind: "shape", detail: value.description, members: [])
            default:
                return nil
            }
        }
        typeEntries.append(contentsOf: stack.compactMap { value -> TypeEntry? in
            switch value {
            case .structType(let definition):
                return TypeEntry(
                    name: definition.name, kind: "struct",
                    detail: "<struct \(definition.name)>", members: definition.methodNames
                )
            case .structure(let structure):
                return TypeEntry(
                    name: structure.name, kind: "struct",
                    detail: structure.name, members: []
                )
            case .function:
                return TypeEntry(name: value.description, kind: "function", detail: value.description, members: [])
            case .type, .shape:
                return TypeEntry(name: value.description, kind: "shape", detail: value.description, members: [])
            default:
                return nil
            }
        })
        let types = typeEntries.reduce(into: [String: TypeEntry]()) { result, entry in
            result["\(entry.kind):\(entry.name)"] = entry
        }.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return ScriptRun(
            stack: entries, bindings: bindingEntries, types: types,
            tasks: tasks.map {
                TaskEntry(
                    id: $0.id, name: $0.name, kind: $0.kind,
                    state: $0.state, cancellable: $0.cancellable
                )
            },
            output: completeOutput + output, standardError: completeStandardError + standardError,
            diagnostic: diagnostic, diagnosticURL: diagnosticURL ?? fallbackSourceURL,
            diagnosticLine: diagnosticLine, diagnosticColumn: diagnosticColumn, notices: notices,
            warnings: warnings.isEmpty
                ? handledErrors.map { "warning: \($0.description)\n" }.joined()
                : warnings,
            warningEntries: handledErrors.map {
                ScriptWarning(
                    message: $0.description,
                    url: $0.sourceURL ?? fallbackSourceURL,
                    line: $0.line,
                    column: $0.column
                )
            }
        )
    }

    private static func display(_ value: Value) -> (kind: String, text: String) {
        switch value {
        case .number: ("number", value.description)
        case .string(let string): ("string", String(reflecting: string))
        case .bytes: ("bytes", value.description)
        case .regex: ("regex", value.description)
        case .null: ("null", "null")
        case .error: ("error", value.description)
        case .function: ("function", value.description)
        case .module: ("module", value.description)
        case .boolean: ("boolean", value.description)
        case .symbol: ("symbol", value.description)
        case .enumeration(let enumeration): (enumeration.typeName, value.description)
        case .array: ("array", value.description)
        case .tuple: ("tuple", value.description)
        case .record: ("record", value.description)
        case .type: ("type", value.description)
        case .shape: ("shape", value.description)
        case .fenceTemplate: ("template", value.description)
        case .errorType: ("error type", value.description)
        case .structType: ("struct type", value.description)
        case .structure: ("struct", value.description)
        case .resource: ("resource", value.description)
        case .fileHandle: ("file handle", value.description)
        case .stdioHandle: ("standard stream", value.description)
        case .task: ("task", value.description)
        case .timer: ("timer", value.description)
        case .tcpListener: ("TCP listener", value.description)
        case .tcpStream: ("TCP stream", value.description)
        case .taskState: ("task state", value.description)
        case .httpRequest: ("HTTP request", value.description)
        case .boundary: ("boundary", value.description)
        }
    }

    private static func inspect(_ value: Value, path: String = "root") -> [InspectorValue] {
        switch value {
        case .array(let values), .tuple(let values):
            return values.enumerated().map { index, value in
                inspectorValue(label: "[\(index)]", value: value, path: "\(path):\(index)")
            }
        case .record(let record):
            return inspectFields(record.fields, path: path)
        case .structure(let structure):
            return inspectFields(structure.fields.fields, path: path)
        default:
            return []
        }
    }

    private static func inspectFields(
        _ fields: [Value: Value], path: String
    ) -> [InspectorValue] {
        fields.map { key, value in
            let label = if case .string(let text) = key {
                text
            } else {
                key.description
            }
            return inspectorValue(label: label, value: value, path: "\(path):\(label)")
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    private static func inspectorValue(
        label: String, value: Value, path: String
    ) -> InspectorValue {
        let (kind, text) = display(value)
        return InspectorValue(
            id: path, label: label, kind: kind, text: text,
            children: inspect(value, path: path)
        )
    }

}
