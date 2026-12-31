import Foundation
import Sigils

private final class StudioRunBox: @unchecked Sendable {
    let completion = DispatchSemaphore(value: 0)
    var interpreter: Interpreter?
    var run: ScriptRun?
}

public actor StudioRuntime {
    private var interpreter = Interpreter()
    private let allowsFrontmatter: Bool
    private var consolePreloaded = false

    public init(importRoot: URL, sourceURL: URL? = nil, allowsFrontmatter: Bool = false) {
        interpreter.importRoot = importRoot
        interpreter.sourceURL = sourceURL
        interpreter.allowsFrontmatter = allowsFrontmatter
        self.allowsFrontmatter = allowsFrontmatter
    }

    public func run(
        _ source: String, standardInput: String = "", io: StudioRunIO? = nil
    ) -> ScriptRun {
        let importRoot = interpreter.importRoot
        let sourceURL = interpreter.sourceURL
        let box = StudioRunBox()
        let thread = Thread {
            var freshInterpreter = Interpreter()
            freshInterpreter.importRoot = importRoot
            freshInterpreter.stdoutSupportsANSI = true
            freshInterpreter.sourceURL = sourceURL
            freshInterpreter.allowsFrontmatter = self.allowsFrontmatter
            freshInterpreter.interactivePrelude = false
            freshInterpreter.standardInput = standardInput
            freshInterpreter.standardInputReader = io.map { io in { io.readLine() } }
            freshInterpreter.standardOutputFlusher = io.map { io in { io.flushOutput($0) } }
            freshInterpreter.standardErrorFlusher = io.map { io in { io.flushStandardError($0) } }
            freshInterpreter.standardInputCancellation = io.map { io in { io.isCancelled } }
            let result = freshInterpreter.evaluate(source)
            box.run = ScriptRun.snapshot(
                stack: freshInterpreter.stack, bindings: freshInterpreter.variables,
                output: result.output,
                standardError: result.standardError, diagnostic: result.error?.description,
                notices: result.diagnostics, warnings: result.warnings,
                handledErrors: result.handledErrors,
                completeOutput: io?.flushedOutput ?? "",
                completeStandardError: io?.flushedStandardError ?? "",
                diagnosticURL: result.error?.sourceURL,
                diagnosticLine: result.error?.line,
                diagnosticColumn: result.error?.column,
                fallbackSourceURL: freshInterpreter.sourceURL,
                tasks: freshInterpreter.taskSnapshots()
            )
            box.interpreter = freshInterpreter
            box.completion.signal()
        }
        thread.name = "Sigils Studio run"
        thread.stackSize = 8 * 1024 * 1024
        thread.start()
        box.completion.wait()
        guard let freshInterpreter = box.interpreter, let run = box.run else {
            preconditionFailure("Studio run thread did not publish its result")
        }
        interpreter = freshInterpreter
        consolePreloaded = false
        return run
    }

    public func evaluate(_ source: String) -> ScriptRun {
        interpreter.stdoutSupportsANSI = true
        if !consolePreloaded {
            for prelude in ["&:stack", "&:console"] {
                let preload = interpreter.executeInteractive(prelude)
                precondition(
                    preload.error == nil,
                    "The bundled \(prelude) library must load: \(preload.error?.description ?? "")"
                )
            }
            consolePreloaded = true
        }
        interpreter.standardInput = ""
        interpreter.standardInputReader = nil
        interpreter.standardOutputFlusher = nil
        interpreter.standardErrorFlusher = nil
        interpreter.standardInputCancellation = nil
        let result = interpreter.executeInteractive(source)
        return ScriptRun.snapshot(
            stack: interpreter.stack, bindings: interpreter.variables, output: result.output,
            standardError: result.standardError, diagnostic: result.error?.description,
            notices: result.diagnostics, warnings: result.warnings,
            handledErrors: result.handledErrors,
            diagnosticURL: result.error?.sourceURL,
            diagnosticLine: result.error?.line, diagnosticColumn: result.error?.column,
            fallbackSourceURL: interpreter.sourceURL,
            tasks: interpreter.taskSnapshots()
        )
    }

    public func pumpTimers() -> ScriptRun {
        let result = interpreter.pumpTimers()
        return ScriptRun.snapshot(
            stack: interpreter.stack, bindings: interpreter.variables,
            output: result.output, diagnostic: result.error?.description,
            tasks: interpreter.taskSnapshots()
        )
    }

    public func cancelTask(id: UUID) -> ScriptRun {
        _ = interpreter.cancelTask(id: id)
        return ScriptRun.snapshot(
            stack: interpreter.stack, bindings: interpreter.variables,
            output: "", diagnostic: nil, tasks: interpreter.taskSnapshots()
        )
    }
}
