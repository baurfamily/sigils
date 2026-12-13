import Foundation

public final class StudioRunIO: @unchecked Sendable {
    private enum State: Equatable {
        case running
        case endOfFile
        case cancelled
    }

    private let condition = NSCondition()
    private var state = State.running
    private var inputLines: [String] = []
    private var awaitingInput = false
    private var collectedOutput = ""
    private var collectedStandardError = ""
    private let outputHandler: @Sendable (String) -> Void
    private let standardErrorHandler: @Sendable (String) -> Void
    private let inputStateHandler: @Sendable (Bool) -> Void

    public init(
        output: @escaping @Sendable (String) -> Void = { _ in },
        standardError: @escaping @Sendable (String) -> Void = { _ in },
        inputState: @escaping @Sendable (Bool) -> Void = { _ in }
    ) {
        outputHandler = output
        standardErrorHandler = standardError
        inputStateHandler = inputState
    }

    public var isAwaitingInput: Bool {
        condition.withLock { awaitingInput }
    }

    public var isCancelled: Bool {
        condition.withLock { state == .cancelled }
    }

    public var flushedOutput: String {
        condition.withLock { collectedOutput }
    }

    public var flushedStandardError: String {
        condition.withLock { collectedStandardError }
    }

    func flushOutput(_ output: String) {
        guard !output.isEmpty else { return }
        condition.withLock { collectedOutput += output }
        outputHandler(output)
    }

    func flushStandardError(_ output: String) {
        guard !output.isEmpty else { return }
        condition.withLock { collectedStandardError += output }
        standardErrorHandler(output)
    }

    func readLine() -> String? {
        condition.lock()
        awaitingInput = true
        condition.unlock()
        inputStateHandler(true)

        condition.lock()
        defer {
            condition.unlock()
            inputStateHandler(false)
        }
        while inputLines.isEmpty, state == .running {
            condition.wait()
        }
        awaitingInput = false
        guard state != .cancelled else { return nil }
        if !inputLines.isEmpty { return inputLines.removeFirst() }
        return nil
    }

    @discardableResult
    public func submit(_ line: String) -> Bool {
        let submitted = condition.withLock {
            guard state == .running, awaitingInput else { return false }
            inputLines.append(line)
            condition.signal()
            return true
        }
        return submitted
    }

    public func endInput() {
        condition.withLock {
            guard state == .running else { return }
            state = .endOfFile
            condition.broadcast()
        }
    }

    public func cancel() {
        condition.withLock {
            guard state == .running else { return }
            state = .cancelled
            condition.broadcast()
        }
    }
}
