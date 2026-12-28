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
            diagnostic: session.error?.description, notices: session.diagnostics,
            warnings: session.warnings, handledErrors: session.handledErrors,
            diagnosticURL: session.error?.sourceURL,
            diagnosticLine: session.error?.line,
            diagnosticColumn: session.error?.column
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
    public let callStack: [String]
    public let sourceURL: URL?
    public let depth: Int
    public let isFinished: Bool
}

public actor StudioDebugSession {
    private var run: ExecutionSession.ResumableExecutionSession
    private var consoleInterpreter: Interpreter?

    public init(
        source: String, importRoot: URL?, sourceURL: URL? = nil,
        allowsFrontmatter: Bool = false
    ) {
        run = ExecutionSession.ResumableExecutionSession(
            source: source, importRoot: importRoot, sourceURL: sourceURL,
            allowsFrontmatter: allowsFrontmatter
        )
    }

    public func snapshot() -> StudioDebugSnapshot {
        let snapshot = run.snapshot
        return StudioDebugSnapshot(
            result: .snapshot(
                stack: snapshot.stack,
                bindings: snapshot.variables,
                output: snapshot.output,
                diagnostic: snapshot.error?.description,
                handledErrors: snapshot.handledErrors,
                diagnosticURL: snapshot.error?.sourceURL,
                diagnosticLine: snapshot.error?.line,
                diagnosticColumn: snapshot.error?.column,
                fallbackSourceURL: snapshot.error == nil ? nil : snapshot.sourceURL
            ),
            nextLine: snapshot.location?.line,
            failureLine: snapshot.error.map(\.line),
            callStack: snapshot.callStack,
            sourceURL: snapshot.sourceURL,
            depth: snapshot.depth,
            isFinished: snapshot.isFinished
        )
    }

    public func step() -> StudioDebugSnapshot {
        consoleInterpreter = nil
        run.stepOver()
        return snapshot()
    }

    public func stepInto() -> StudioDebugSnapshot {
        consoleInterpreter = nil
        run.stepInto()
        return snapshot()
    }

    public func stepOut() -> StudioDebugSnapshot {
        consoleInterpreter = nil
        run.stepOut()
        return snapshot()
    }

    public func continueExecution() -> StudioDebugSnapshot {
        consoleInterpreter = nil
        run.continueExecution()
        return snapshot()
    }

    public func runToLine(_ line: Int) -> StudioDebugSnapshot {
        consoleInterpreter = nil
        run.runToLine(line)
        return snapshot()
    }

    public func evaluate(_ source: String) -> ScriptRun {
        var interpreter = consoleInterpreter ?? Interpreter(
            stack: run.snapshot.stack,
            variables: run.snapshot.variables
        )
        interpreter.importRoot = run.snapshot.sourceURL?.deletingLastPathComponent()
        interpreter.sourceURL = run.snapshot.sourceURL
        if consoleInterpreter == nil {
            for prelude in ["&:stack", "&:console"] {
                let preload = interpreter.executeInteractive(prelude)
                precondition(
                    preload.error == nil,
                    "The bundled \(prelude) library must load: \(preload.error?.description ?? "")"
                )
            }
        }
        let result = interpreter.executeInteractive(source)
        consoleInterpreter = interpreter
        return ScriptRun.snapshot(
            stack: interpreter.stack,
            bindings: interpreter.variables,
            output: result.output,
            standardError: result.standardError,
            diagnostic: result.error?.description,
            notices: result.diagnostics,
            warnings: result.warnings,
            handledErrors: result.handledErrors,
            diagnosticURL: result.error?.sourceURL,
            diagnosticLine: result.error?.line,
            diagnosticColumn: result.error?.column,
            fallbackSourceURL: run.snapshot.sourceURL
        )
    }
}
