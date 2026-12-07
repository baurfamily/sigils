import Foundation
import Sigils

public actor StudioREPL {
    private var interpreter = Interpreter()

    public init(importRoot: URL) {
        interpreter.importRoot = importRoot
    }

    public func evaluate(_ source: String) -> ScriptRun {
        let result = interpreter.executeInteractive(source)
        return ScriptRun.snapshot(
            stack: interpreter.stack, output: result.output,
            diagnostic: result.error?.description, notices: result.diagnostics
        )
    }
}
