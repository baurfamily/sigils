import Foundation
import Sigils

public actor StudioRuntime {
    private var interpreter = Interpreter()
    private let allowsFrontmatter: Bool

    public init(importRoot: URL, allowsFrontmatter: Bool = false) {
        interpreter.importRoot = importRoot
        interpreter.allowsFrontmatter = allowsFrontmatter
        self.allowsFrontmatter = allowsFrontmatter
    }

    public func run(_ source: String) -> ScriptRun {
        var freshInterpreter = Interpreter()
        freshInterpreter.importRoot = interpreter.importRoot
        freshInterpreter.allowsFrontmatter = allowsFrontmatter
        let result = freshInterpreter.evaluate(source)
        interpreter = freshInterpreter
        return ScriptRun.snapshot(
            stack: interpreter.stack, bindings: interpreter.variables, output: result.output,
            diagnostic: result.error?.description, notices: result.diagnostics
        )
    }

    public func evaluate(_ source: String) -> ScriptRun {
        let result = interpreter.executeInteractive(source)
        return ScriptRun.snapshot(
            stack: interpreter.stack, bindings: interpreter.variables, output: result.output,
            diagnostic: result.error?.description, notices: result.diagnostics
        )
    }
}
