import Foundation

internal struct TaskExecutionPlan: Sendable {
    let function: FunctionValue
    let capturedScopes: [[String: Value]]
}

internal struct TaskCallback: Sendable {
    let plan: TaskExecutionPlan
}

public final class TaskValue: Hashable, @unchecked Sendable {
    public let identity = UUID()

    internal enum PendingExecution {
        case pending(TaskExecutionPlan, inputs: [Value])
        case completed(Value)
        case failed(LanguageError)
        case cancelled
    }

    internal enum Execution {
        case start(TaskExecutionPlan, [Value])
        case completed(Value)
        case failed(LanguageError)
        case cancelled
        case running
    }

    internal enum CallbackRegistration {
        case deferred
        case invoke(TaskCallback, Value)
        case ignored
    }

    private let lock = NSLock()
    private var pendingExecution: PendingExecution
    private var successCallbacks: [TaskCallback] = []
    private var isRunning = false
    private var cancellationRequested = false

    internal init(plan: TaskExecutionPlan, inputs: [Value]) {
        pendingExecution = .pending(plan, inputs: inputs)
    }

    public var state: String {
        lock.withLock {
            if isRunning { return "running" }
            return switch pendingExecution {
            case .pending: "pending"
            case .completed: "completed"
            case .failed: "failed"
            case .cancelled: "cancelled"
            }
        }
    }

    internal func claim() -> Execution {
        lock.withLock {
            if isRunning { return .running }
            return switch pendingExecution {
            case .pending(let plan, let inputs):
                {
                    isRunning = true
                    return .start(plan, inputs)
                }()
            case .completed(let value):
                .completed(value)
            case .failed(let error):
                .failed(error)
            case .cancelled:
                .cancelled
            }
        }
    }

    internal func execution() -> Execution {
        lock.withLock {
            if isRunning { return .running }
            return switch pendingExecution {
            case .pending(let plan, let inputs):
                .start(plan, inputs)
            case .completed(let value):
                .completed(value)
            case .failed(let error):
                .failed(error)
            case .cancelled:
                .cancelled
            }
        }
    }

    internal func complete(_ value: Value) -> [TaskCallback] {
        lock.withLock {
            isRunning = false
            if cancellationRequested {
                pendingExecution = .cancelled
                successCallbacks = []
                return []
            }
            pendingExecution = .completed(value)
            let callbacks = successCallbacks
            successCallbacks = []
            return callbacks
        }
    }

    internal func fail(_ error: LanguageError) {
        lock.withLock {
            isRunning = false
            if cancellationRequested {
                pendingExecution = .cancelled
                successCallbacks = []
                return
            }
            pendingExecution = .failed(error)
            successCallbacks = []
        }
    }

    internal func cancel() {
        lock.withLock {
            if isRunning {
                cancellationRequested = true
                successCallbacks = []
            } else if case .pending = pendingExecution {
                pendingExecution = .cancelled
                successCallbacks = []
            }
        }
    }

    internal func attachSuccessCallback(_ callback: TaskCallback) -> CallbackRegistration {
        lock.withLock {
            switch pendingExecution {
            case .completed(let value):
                return .invoke(callback, value)
            case .pending where !isRunning:
                successCallbacks.append(callback)
                return .deferred
            case .pending:
                successCallbacks.append(callback)
                return .deferred
            case .failed, .cancelled:
                return .ignored
            }
        }
    }

    internal func references() -> [Value] {
        lock.withLock {
            var values = successCallbacks.flatMap { callback in
                [Value.function(callback.plan.function)]
                    + callback.plan.capturedScopes.flatMap(\.values)
            }
            if case .pending(let plan, let inputs) = pendingExecution {
                values.append(.function(plan.function))
                values.append(contentsOf: plan.capturedScopes.flatMap(\.values))
                values.append(contentsOf: inputs)
            } else if case .completed(let value) = pendingExecution {
                values.append(value)
            } else if case .failed(let error) = pendingExecution {
                values.append(contentsOf: error.context.fields.keys)
                values.append(contentsOf: error.context.fields.values)
            }
            return values
        }
    }

    public static func == (lhs: TaskValue, rhs: TaskValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }
}
