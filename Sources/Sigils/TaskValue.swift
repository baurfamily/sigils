import Foundation

internal struct TaskExecutionPlan: Sendable {
    let function: FunctionValue
    let capturedScopes: [[String: Value]]
}

internal struct TaskCallback: Sendable {
    let plan: TaskExecutionPlan
}

internal enum TaskRecovery: Sendable {
    case callback(TaskCallback)
    case value(Value)
}

public final class TaskValue: Hashable, @unchecked Sendable {
    public let identity = UUID()

    internal enum PendingExecution {
        case pending(TaskExecutionPlan, inputs: [Value])
        case external
        case completed(Value)
        case failed(LanguageError)
        case cancelled
    }

    internal enum Execution {
        case start(TaskExecutionPlan, [Value])
        case external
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

    private let lock = NSCondition()
    private var pendingExecution: PendingExecution
    private var successCallbacks: [TaskCallback] = []
    private var failureRecoveries: [TaskRecovery] = []
    private var isRunning = false
    private var cancellationRequested = false
    private var automaticFailureHandled = false
    private var automaticCancellationHandled = false
    private let producesValue: Bool
    internal init(plan: TaskExecutionPlan, inputs: [Value]) {
        producesValue = plan.function.outputs != .fixed(0)
        pendingExecution = .pending(plan, inputs: inputs)
    }

    internal init(external: Bool) {
        producesValue = true
        pendingExecution = .external
    }

    internal func waitForSettlement() {
        lock.lock()
        defer { lock.unlock() }
        while case .external = pendingExecution {
            lock.wait()
        }
    }

    internal var isExternalPending: Bool {
        lock.withLock {
            if case .external = pendingExecution { return true }
            return false
        }
    }

    @discardableResult
    internal func completeExternally(_ value: Value) -> Bool {
        lock.withLock {
            guard case .external = pendingExecution else { return false }
            pendingExecution = .completed(value)
            cancellationActions = []
            lock.broadcast()
            return true
        }
    }

    internal func failExternally(_ error: LanguageError) -> Bool {
        lock.withLock {
            guard case .external = pendingExecution else { return false }
            pendingExecution = .failed(error)
            successCallbacks = []
            cancellationActions = []
            lock.broadcast()
            return true
        }
    }

    public var state: String {
        lock.withLock {
            if isRunning { return "running" }
            return switch pendingExecution {
            case .pending, .external: "pending"
            case .completed: "completed"
            case .failed: "failed"
            case .cancelled: "cancelled"
            }
        }
    }

    internal var hasValue: Bool { producesValue }

    internal var hasAsyncObservers: Bool {
        lock.withLock {
            !successCallbacks.isEmpty || !failureRecoveries.isEmpty
        }
    }

    internal var isSettled: Bool {
        lock.withLock {
            switch pendingExecution {
            case .completed, .failed, .cancelled: return true
            default: return false
            }
        }
    }

    internal func onCancel(_ action: @escaping @Sendable () -> Void) {
        lock.withLock { cancellationActions.append(action) }
        if state == "cancelled" { action() }
    }

    private var cancellationActions: [@Sendable () -> Void] = []

    internal func claim() -> Execution {
        lock.withLock {
            if isRunning { return .running }
            return switch pendingExecution {
            case .pending(let plan, let inputs):
                {
                    isRunning = true
                    return .start(plan, inputs)
                }()
            case .external:
                .external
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
            case .external:
                .external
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
                failureRecoveries = []
                return []
            }
            pendingExecution = .completed(value)
            let callbacks = successCallbacks
            successCallbacks = []
            lock.broadcast()
            return callbacks
        }
    }

    internal func fail(_ error: LanguageError) {
        lock.withLock {
            isRunning = false
            if cancellationRequested {
                pendingExecution = .cancelled
                successCallbacks = []
                failureRecoveries = []
                lock.broadcast()
                return
            }
            pendingExecution = .failed(error)
            successCallbacks = []
            lock.broadcast()
        }
    }

    internal func cancel() {
        lock.withLock {
            if isRunning {
                cancellationRequested = true
                successCallbacks = []
                cancellationActions.forEach { $0() }
                cancellationActions = []
            } else if case .pending = pendingExecution {
                pendingExecution = .cancelled
                successCallbacks = []
                cancellationActions.forEach { $0() }
                cancellationActions = []
                lock.broadcast()
            } else if case .external = pendingExecution {
                pendingExecution = .cancelled
                successCallbacks = []
                cancellationActions.forEach { $0() }
                cancellationActions = []
                lock.broadcast()
            }
        }
    }

    internal func attachSuccessCallback(_ callback: TaskCallback) -> CallbackRegistration {
        lock.withLock {
            switch pendingExecution {
            case .completed(let value):
                return .invoke(callback, value)
            case .pending, .external:
                successCallbacks.append(callback)
                return .deferred
            case .failed, .cancelled:
                return .ignored
            }
        }
    }

    internal func attachDeferredSuccessCallback(_ callback: TaskCallback) {
        lock.withLock {
            switch pendingExecution {
            case .completed, .pending, .external:
                successCallbacks.append(callback)
            case .failed, .cancelled:
                break
            }
        }
    }

    internal func attachFailureRecovery(_ recovery: TaskRecovery) {
        lock.withLock {
            failureRecoveries.append(recovery)
            if isFailureSettled {
                automaticFailureHandled = false
            } else if isCancellationSettled {
                automaticCancellationHandled = false
            }
        }
    }

    internal var isFailureSettled: Bool {
        if case .failed = pendingExecution { return true }
        return false
    }

    internal var isCancellationSettled: Bool {
        if case .cancelled = pendingExecution { return true }
        return false
    }

    internal func takeFailureRecoveries() -> (LanguageError, [TaskRecovery])? {
        lock.withLock {
            guard case .failed(let error) = pendingExecution else { return nil }
            let recoveries = failureRecoveries
            failureRecoveries = []
            return (error, recoveries)
        }
    }

    internal func takeUnhandledFailureRecoveries() -> (
        LanguageError, [TaskRecovery]
    )? {
        lock.withLock {
            guard !automaticFailureHandled,
                  case .failed(let error) = pendingExecution else { return nil }
            automaticFailureHandled = true
            return (error, failureRecoveries)
        }
    }

    internal func takeCancellationRecoveries() -> [TaskRecovery] {
        lock.withLock {
            guard case .cancelled = pendingExecution else { return [] }
            let recoveries = failureRecoveries
            failureRecoveries = []
            return recoveries
        }
    }

    internal func takeUnhandledCancellationRecoveries() -> [TaskRecovery] {
        lock.withLock {
            guard !automaticCancellationHandled,
                  case .cancelled = pendingExecution else { return [] }
            automaticCancellationHandled = true
            return failureRecoveries
        }
    }

    internal var isCompleted: Bool {
        lock.withLock {
            if case .completed = pendingExecution { return true }
            return false
        }
    }

    internal func takeReadyCallbacks() -> [(TaskCallback, Value)] {
        lock.withLock {
            guard case .completed(let value) = pendingExecution else { return [] }
            let callbacks = successCallbacks
            successCallbacks = []
            return callbacks.map { ($0, value) }
        }
    }

    internal func references() -> [Value] {
        lock.withLock {
            var values = successCallbacks.flatMap { callback in
                [Value.function(callback.plan.function)]
                    + callback.plan.capturedScopes.flatMap(\.values)
            }
            for recovery in failureRecoveries {
                switch recovery {
                case .callback(let callback):
                    values.append(.function(callback.plan.function))
                    values.append(contentsOf: callback.plan.capturedScopes.flatMap(\.values))
                case .value(let value):
                    values.append(value)
                }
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
