internal struct EvaluationStack: Sendable {
    private(set) var values: [Value]
    private var origins: [Int]
    private(set) var nextOrigin: Int

    init(_ values: [Value]) {
        self.values = values
        origins = Array(values.indices)
        nextOrigin = values.count
    }

    var count: Int { values.count }
    var segmentStart: Int { values.lastIndex(of: .boundary).map { $0 + 1 } ?? 0 }
    var segmentCount: Int { count - segmentStart }
    var availableSegments: Int { values.reduce(1) { $0 + ($1 == .boundary ? 1 : 0) } }
    var last: Value? { values.last == .boundary ? .null : values.last }

    subscript(index: Int) -> Value {
        get { values[index] }
        set {
            values[index] = newValue
        }
    }

    mutating func append(_ value: Value) {
        values.append(value)
        origins.append(nextOrigin)
        nextOrigin += 1
    }

    mutating func append(contentsOf values: some Sequence<Value>) {
        for value in values { append(value) }
    }

    @discardableResult
    mutating func removeLast() -> Value {
        origins.removeLast()
        return values.removeLast()
    }

    mutating func removeLast(_ count: Int) {
        guard count > 0 else { return }
        origins.removeLast(count)
        values.removeLast(count)
    }

    mutating func popLast() -> Value? {
        guard !values.isEmpty else { return nil }
        if values.last == .boundary { return .null }
        return removeLast()
    }

    mutating func takeSegment(consuming: Bool) -> [Value] {
        let start = segmentStart
        let segment = Array(values[start...])
        if consuming { removeLast(count - start + (start > 0 ? 1 : 0)) }
        return segment
    }

    @discardableResult
    mutating func remove(at index: Int) -> Value {
        origins.remove(at: index)
        return values.remove(at: index)
    }

    mutating func insert(_ value: Value, at index: Int) {
        values.insert(value, at: index)
        origins.insert(nextOrigin, at: index)
        nextOrigin += 1
    }

    func suffix(_ count: Int) -> ArraySlice<Value> { values.suffix(count) }

    // Identify a selected branch's result even when it consumed caller inputs.
    func producedCallable(since origin: Int) -> FunctionValue? {
        guard origins.filter({ $0 >= origin }).count == 1,
              let lastOrigin = origins.last, lastOrigin >= origin,
              case .function(let function) = values.last else { return nil }
        return function
    }
}
