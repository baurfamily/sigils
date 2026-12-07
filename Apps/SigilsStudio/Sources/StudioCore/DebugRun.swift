import Sigils
import Foundation

public struct DebugRun: Sendable {
    public let source: String
    public let importRoot: URL?
    private var session: ExecutionSession

    public var nextLocation: SourceLocation? { session.nextLocation }
    public var lastInstruction: SourceSpan? { session.lastInstruction }
    public var failureLocation: SourceLocation? { session.failureLocation }
    public var isFinished: Bool { session.isFinished }
    public var result: ScriptRun {
        .snapshot(
            stack: session.stack, bindings: session.variables, output: session.output,
            diagnostic: session.error?.description, notices: session.diagnostics
        )
    }

    public init(
        source: String, importRoot: URL? = nil, allowsFrontmatter: Bool = false
    ) {
        self.source = source
        self.importRoot = importRoot
        session = ExecutionSession(
            source: source, importRoot: importRoot, allowsFrontmatter: allowsFrontmatter
        )
    }

    public mutating func stepInstruction() { session.step() }

    public mutating func stepLine() {
        guard let line = nextLocation?.line else { return }
        repeat { session.step() }
        while nextLocation?.line == line
    }

    /// Stops before the first instruction on or after the editor cursor's line.
    public mutating func runToLine(_ line: Int) {
        while let next = nextLocation, next.line < line { session.step() }
    }
}

public struct StudioDebugSnapshot: Sendable {
    public let result: ScriptRun
    public let nextLine: Int?
    public let failureLine: Int?
    public let isFinished: Bool
}

public actor StudioDebugSession {
    private var run: DebugRun

    public init(
        source: String, importRoot: URL?, allowsFrontmatter: Bool = false
    ) {
        run = DebugRun(
            source: source, importRoot: importRoot, allowsFrontmatter: allowsFrontmatter
        )
    }

    public func snapshot() -> StudioDebugSnapshot {
        StudioDebugSnapshot(
            result: run.result,
            nextLine: run.nextLocation?.line,
            failureLine: run.failureLocation?.line,
            isFinished: run.isFinished
        )
    }

    public func step() -> StudioDebugSnapshot {
        run.stepLine()
        return snapshot()
    }

    public func continueExecution() async -> StudioDebugSnapshot {
        while !run.isFinished, !Task.isCancelled {
            run.stepInstruction()
            await Task.yield()
        }
        return snapshot()
    }

    public func runToLine(_ line: Int) async -> StudioDebugSnapshot {
        while let next = run.nextLocation, next.line < line, !Task.isCancelled {
            run.stepInstruction()
            await Task.yield()
        }
        return snapshot()
    }
}
