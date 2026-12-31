internal enum BinaryOperation: String, Sendable {
    case add = "+"
    case subtract = "-"
    case multiply = "*"
    case divide = "/"
    case modulo = "%"
    case less = "<"
    case lessOrEqual = "<="
    case greater = ">"
    case greaterOrEqual = ">="
    case equal = "=="
    case notEqual = "<>"
    case and = "&&"
    case or = "||"
    case conforms = "?#"
}

internal indirect enum ParsedExpression: Sendable {
    case literal(Value, Int)
    case dot(String, Int)
    case symbol(ParsedExpression, Int)
    case reference(String, Int, Int)
    case referenceExists(String, Int, [String], Int)
    case stack(IndexSelector, Bool, Int)
    case stackCount(Bool, Int)
    case taskState(Int)
    case rootContext(Int)
    case pop(Int)
    case tuple([ParsedExpression], Int)
    case record([ParsedRecordEntry], Int)
    case structConstruction(ParsedExpression, ParsedExpression, Int)
    case field(ParsedExpression, String, Int)
    case binary(BinaryOperation, ParsedExpression, ParsedExpression, Int)
    case boolean(ParsedExpression, Int)
    case defaultValue(ParsedExpression, ParsedExpression, Int)
}

internal struct ParsedRecordField: Sendable {
    let key: ParsedExpression
    let value: ParsedExpression
}

internal enum ParsedDispatchGateCriterion: Sendable {
    case equal(ParsedExpression, ParsedExpression)
    case predicate(ParsedExpression)
}

internal enum ParsedRecordEntry: Sendable {
    case field(ParsedRecordField)
    case spread(ParsedExpression, Int)
}
