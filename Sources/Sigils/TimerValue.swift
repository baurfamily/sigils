import Dispatch
import Foundation

public final class TimerValue: Hashable, @unchecked Sendable {
    public let identity = UUID()

    internal enum State {
        case running
        case stopped
        case failed(LanguageError)
    }

    private let lock = NSLock()
    private let source: DispatchSourceTimer
    private var state = State.running
    private var tick = 0
    private var callbacks: [TaskCallback] = []
    private var nextTasks: [TaskValue] = []
    private var readyCallbacks: [(TaskCallback, Int)] = []
    private let completionTask = TaskValue(external: true)
    private var callbackRunning = false
    private var stopped = false

    internal init(milliseconds: Int) {
        source = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        source.setEventHandler { [weak self] in self?.fire() }
        source.schedule(
            deadline: .now() + .milliseconds(milliseconds),
            repeating: .milliseconds(milliseconds)
        )
        source.resume()
    }

    public var status: String {
        lock.withLock {
            switch state {
            case .running: "running"
            case .stopped: "stopped"
            case .failed: "failed"
            }
        }
    }

    internal var completion: TaskValue { completionTask }

    internal func stop() {
        lock.withLock {
            guard case .running = state else { return }
            state = .stopped
            stopped = true
            callbacks = []
            readyCallbacks = []
            for task in nextTasks { task.cancel() }
            nextTasks = []
        }
        source.cancel()
        completionTask.completeExternally(.taskState(.stopped))
    }

    internal func fail(_ error: LanguageError) {
        lock.withLock {
            state = .failed(error)
            stopped = true
            callbacks = []
            nextTasks.forEach { $0.fail(error) }
            nextTasks = []
            readyCallbacks = []
            callbackRunning = false
        }
        source.cancel()
        completionTask.fail(error)
    }

    internal func attach(_ callback: TaskCallback) {
        lock.withLock {
            guard case .running = state else { return }
            callbacks.append(callback)
        }
    }

    internal func next() -> TaskValue {
        lock.withLock {
            let task = TaskValue(external: true)
            if case .running = state {
                nextTasks.append(task)
            } else {
                task.cancel()
            }
            return task
        }
    }

    internal func consumeCallbacks() -> [(TaskCallback, Value)] {
        lock.withLock {
            guard callbackRunning else { return [] }
            let ready = readyCallbacks
            readyCallbacks = []
            return ready.map { ($0.0, .number(Double($0.1))) }
        }
    }

    internal func callbackFinished() {
        lock.withLock { callbackRunning = false }
    }

    internal func references() -> [Value] {
        lock.withLock {
            var values: [Value] = callbacks.map { .function($0.plan.function) }
            values.append(contentsOf: callbacks.flatMap {
                $0.plan.capturedScopes.flatMap(\.values)
            })
            values.append(.task(completionTask))
            values.append(contentsOf: nextTasks.map(Value.task))
            return values
        }
    }

    private func fire() {
        lock.lock()
        guard case .running = state, !stopped else {
            lock.unlock()
            return
        }
        tick += 1
        while !nextTasks.isEmpty {
            let candidate = nextTasks.removeFirst()
            if candidate.completeExternally(.number(Double(tick))) { break }
        }
        if !callbackRunning, !callbacks.isEmpty {
            readyCallbacks.append(contentsOf: callbacks.map { ($0, tick) })
            callbackRunning = true
        }
        lock.unlock()
    }

    public static func == (lhs: TimerValue, rhs: TimerValue) -> Bool {
        lhs.identity == rhs.identity
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    deinit {
        let running = lock.withLock {
            if case .running = state { return true }
            return false
        }
        if running { source.cancel() }
    }
}
