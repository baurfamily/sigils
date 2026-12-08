import Foundation

internal enum StructFieldType: String, Sendable {
    case string, integer, boolean

    func accepts(_ value: Value) -> Bool {
        switch (self, value) {
        case (.string, .string), (.boolean, .boolean): return true
        case (.integer, .number(let number)): return number.isFinite && number.rounded(.towardZero) == number
        default: return false
        }
    }
}

internal struct StructField: Sendable {
    let name: String
    let type: StructFieldType
    let optional: Bool
    let defaultValue: FunctionBody?
}

internal struct StructOption: Sendable {
    let name: String
    let typeName: String
    let optional: Bool
    let defaultValue: FunctionBody?
}

internal struct StructMethod: Sendable {
    let function: FunctionValue
    let options: [StructOption]?
}

public struct StructDefinition: Hashable, Sendable {
    internal let identity: UUID
    public let name: String
    internal let fields: [StructField]
    internal let seed: FunctionBody
    internal let methods: [String: StructMethod]
    internal let captured: [String: Value]
    internal let parentScope: Int

    public var methodNames: [String] { methods.keys.sorted() }

    public static func == (lhs: StructDefinition, rhs: StructDefinition) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }
}

public struct StructValue: Hashable, Sendable {
    internal let definition: StructDefinition
    public let fields: RecordValue

    public var name: String { definition.name }
}
