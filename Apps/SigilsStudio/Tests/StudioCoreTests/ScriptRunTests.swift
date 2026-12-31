import Testing
import Foundation
@testable import StudioCore

@Test func scriptRunsAreFreshAndStackIsTopFirst() {
    let first = ScriptRun.execute("10 ->x 20 30")
    #expect(first.stack.map(\.text) == ["30", "20"])
    #expect(first.stack.map(\.index) == [0, 1])
    let next = ScriptRun.execute("x")
    #expect(next.stack.isEmpty)
    #expect(next.diagnostic?.contains("undefined-variable") == true)
}

@Test func taskHandlesAppearInTheRuntimeTaskInspector() {
    let run = ScriptRun.execute("""
    &:time
    !time:delay#(milliseconds: 1000) ->later
    later !cancel
    """)
    #expect(run.bindings.contains { $0.name == "later" && $0.kind == "task" })
    #expect(run.tasks.contains {
        $0.name == "later" && $0.kind == "task" && $0.state == "cancelled"
    })
}

@Test func scriptFailureKeepsPrefixOutputAndNoREPLErrorValue() {
    let run = ScriptRun.execute("7\n!print\n1\n+")
    #expect(run.output == "7\n")
    #expect(run.stack.map(\.text) == ["1"])
    #expect(run.diagnostic?.hasPrefix("4:1: stack-underflow:") == true)
}

@Test func stringsAndNullRemainVisuallyDistinct() {
    let run = ScriptRun.execute("\"null\" 1 0 /")
    #expect(run.stack.map(\.kind) == ["null", "string"])
    #expect(run.stack.map(\.text) == ["null", "\"null\""])
}

@Test func functionValuesHaveTheirOwnStackDisplayType() {
    let run = ScriptRun.execute("{<0 10 }>1")
    #expect(run.stack.map(\.kind) == ["function"])
    #expect(run.stack.map(\.text) == ["{<0 >1}"])
    #expect(run.stack.first?.detail == "10")
    #expect(run.diagnostic == nil)
}

@Test func booleansHaveATypeDistinctFromStringsAndNull() {
    let run = ScriptRun.execute(".true \".true\" .null")
    #expect(run.stack.map(\.kind) == ["null", "string", "boolean"])
    #expect(run.stack.map(\.text) == ["null", "\".true\"", ".true"])
    #expect(run.diagnostic == nil)
}

@Test func regexValuesHaveTheirOwnStackDisplayType() {
    let run = ScriptRun.execute(#"/https?:\/\/example\.com/i"#)
    #expect(run.diagnostic == nil)
    #expect(run.stack.map(\.kind) == ["regex"])
    #expect(run.stack.map(\.text) == [#"/https?:\/\/example\.com/i"#])
}

@Test func arraysAndBoundariesHaveDistinctStackDisplays() {
    let run = ScriptRun.execute("99 | | \"null\" .null .true |<")
    #expect(run.stack.map(\.kind) == ["array", "boundary", "number"])
    #expect(run.stack.map(\.text) == ["[\"null\", null, .true]", "|", "99"])
    #expect(run.diagnostic == nil)
}

@Test func recordsHaveTheirOwnStackDisplayType() {
    let run = ScriptRun.execute("#(name: \"Ada\")")
    #expect(run.stack.map(\.kind) == ["record"])
    #expect(run.stack.map(\.text) == ["#(name: \"Ada\")"])
    #expect(run.diagnostic == nil)
}

@Test func structsHaveTheirOwnStackDisplayType() {
    let run = ScriptRun.execute("{#Animal<#(sound:string); } Animal Animal#(sound: \"Bark\")")
    #expect(run.stack.map(\.kind) == ["struct", "struct type"])
    #expect(run.stack.map(\.text) == ["Animal#(sound: \"Bark\")", "<struct Animal>"])
    #expect(run.diagnostic == nil)
}

@Test func compositeValuesExposeNestedInspectorChildren() throws {
    let array = ScriptRun.execute("| 7 #(name: \"Ada\") |<")
    #expect(array.stack.first?.children.count == 2)
    #expect(array.stack.first?.children.map(\.label) == ["[0]", "[1]"])
    #expect(array.stack.first?.children[1].kind == "record")
    #expect(array.stack.first?.children[1].children.map(\.label) == ["name"])

    let structRun = ScriptRun.execute("""
    {#Animal<#(sound:string, legs:integer); }
    Animal#(sound: "Bark", legs: 4) ->animal
    """)
    let animal = try #require(structRun.bindings.first { $0.name == "animal" })
    #expect(animal.children.map(\.label) == ["legs", "sound"])
    #expect(animal.children.map(\.text).contains("\"Bark\""))
}

@Test func scriptRunSnapshotsRootBindingsAndDefinitions() {
    let run = ScriptRun.execute("""
    3 ->threshold
    {:double<1 2 * }>1
    {#Animal<#(name:string); {:speak name !print} } Animal
    """)
    #expect(run.bindings.contains { $0.name == "threshold" && $0.kind == "number" && $0.text == "3" })
    #expect(run.types.contains { $0.name == "double" && $0.kind == "function" })
    #expect(run.types.contains {
        $0.name == "Animal" && $0.kind == "struct" && $0.members == ["speak"]
    })
}

@Test func scriptImportsResolveAgainstTheOpenedFileDirectory() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-studio-import-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try "{:double<1 2 * }>1".write(
        to: directory.appendingPathComponent("mathy.rune"),
        atomically: true, encoding: .utf8
    )

    let run = ScriptRun.execute("&mathy\n5 !mathy:double", importRoot: directory)
    #expect(run.diagnostic == nil)
    #expect(run.stack.map(\.text) == ["10"])
}

@Test func studioRuntimeResolvesNativeRandomIntegerExport() {
    let run = ScriptRun.execute(
        "&:numbers\n!numbers:randomInt#(min: 7, max: 7)"
    )
    #expect(run.diagnostic == nil)
    #expect(run.stack.map(\.text) == ["7"])
}

@Test func runeRunsValidateAndAcceptFrontmatter() {
    let valid = ScriptRun.execute("---\nauthor: Ada\n---\n42", allowsFrontmatter: true)
    #expect(valid.diagnostic == nil)
    #expect(valid.stack.map(\.text) == ["42"])
    let invalid = ScriptRun.execute("---\nunknown: value\n---\n42", allowsFrontmatter: true)
    #expect(invalid.diagnostic?.contains("Unknown rune metadata field") == true)
    #expect(invalid.stack.isEmpty)
}

@Test func runtimeConsolePreservesRunBindingsAndReportsInteractiveErrors() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let run = await runtime.run("10 ->x")
    #expect(run.diagnostic == nil)
    let second = await runtime.evaluate("x 5 +")
    #expect(second.stack.map(\.text) == ["15"])
    let failed = await runtime.evaluate("unknown")
    #expect(failed.diagnostic?.contains("undefined-variable") == true)
    #expect(failed.stack.map(\.kind) == ["error", "number"])
    let next = await runtime.evaluate("x")
    #expect(next.stack.map(\.text).first == "10")
}

@Test func runtimeConsolePreloadsStackHelpers() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let first = await runtime.evaluate("1 2 !stack:swap")
    #expect(first.diagnostic == nil)
    #expect(first.stack.map(\.text) == ["1", "2"])
    let second = await runtime.evaluate("!stack:depth")
    #expect(second.diagnostic == nil)
    #expect(second.stack.map(\.text) == ["2", "1", "2"])
}

@Test func studioRuntimeRunsInteractivePrograms() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let io = StudioRunIO()
    let run = Task {
        await runtime.run(
            "&:console\n\"Name? \" !console:prompt ->name\n\"Hi {{name}}\" !console:print",
            io: io
        )
    }
    while !io.isAwaitingInput { await Task.yield() }
    #expect(io.submit("Ada"))
    let result = await run.value
    #expect(result.output == "Name? Hi Ada\n")
    #expect(result.standardError.isEmpty)
    #expect(result.diagnostic == nil)
}

@Test func studioRuntimeFlushesStandardStreamsBeforeInput() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let io = StudioRunIO()
    let run = Task {
        await runtime.run(
            "&:console\n\"warning\" stdio://err !write\n\"> \" !console:prompt",
            io: io
        )
    }
    while !io.isAwaitingInput { await Task.yield() }
    #expect(io.flushedOutput == "> ")
    #expect(io.flushedStandardError == "warning")
    #expect(io.submit("ok"))
    let result = await run.value
    #expect(result.output == "> ")
    #expect(result.standardError == "warning")
    #expect(result.stack.map(\.text) == ["\"ok\""])
}

@Test func studioRuntimeTreatsEndOfInputAsEOF() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let io = StudioRunIO()
    let run = Task {
        await runtime.run("&:console\n\"> \" !console:prompt", io: io)
    }
    while !io.isAwaitingInput { await Task.yield() }
    io.endInput()
    let result = await run.value
    #expect(result.output == "> ")
    #expect(result.stack.map(\.text) == ["null"])
    #expect(result.diagnostic == nil)
}

@Test func studioRuntimeCancellationUnblocksInput() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let io = StudioRunIO()
    let run = Task {
        await runtime.run("&:console\n\"> \" !console:prompt", io: io)
    }
    while !io.isAwaitingInput { await Task.yield() }
    io.cancel()
    let result = await run.value
    #expect(result.diagnostic?.contains("Execution cancelled") == true)
    #expect(!io.isAwaitingInput)
}

@Test func consoleEvaluationDoesNotInheritCancelledRunIO() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let io = StudioRunIO()
    let run = Task {
        await runtime.run(
            "&:collections\n&:console\n\"> \" !console:prompt",
            io: io
        )
    }
    while !io.isAwaitingInput { await Task.yield() }
    io.cancel()
    _ = await run.value

    let result = await runtime.evaluate(
        "| 1 2 |< !collections:map%{<1}>1"
    )
    #expect(result.diagnostic == nil)
    #expect(result.stack.map(\.text) == ["[1, 2]"])
}

@Test func importOutputIsReturnedAsANotice() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try "\"library output\" !print".write(
        to: directory.appendingPathComponent("noisy.rune"),
        atomically: true, encoding: .utf8
    )
    let run = ScriptRun.execute("&noisy", importRoot: directory)
    #expect(run.diagnostic == nil)
    #expect(run.output.isEmpty)
    #expect(run.notices.contains("library output"))
    #expect(run.warnings.isEmpty)
}

@Test func handledErrorsAreReturnedAsWarnings() {
    let run = ScriptRun.execute(
        "&:numbers\n\"not a number\" !numbers:parse$0"
    )
    #expect(run.diagnostic == nil)
    #expect(run.stack.map(\.text) == ["0"])
    #expect(run.warnings.contains("warning: 2:16: argument-error:"))
    #expect(run.warningEntries.count == 1)
    #expect(run.warningEntries.first?.line == 2)
    #expect(run.warningEntries.first?.column == 16)
}

@Test func handledWarningsRetainTheirSourceLocation() async {
    let sourceURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("warning-source.rune")
    let runtime = StudioRuntime(
        importRoot: sourceURL.deletingLastPathComponent(),
        sourceURL: sourceURL
    )
    let run = await runtime.run(
        "&:numbers\n\"not a number\" !numbers:parse$0"
    )
    #expect(run.warningEntries.count == 1)
    #expect(run.warningEntries.first?.url == sourceURL)
    #expect(run.warningEntries.first?.line == 2)
    #expect(run.warningEntries.first?.column == 16)
}

@Test func diagnosticDisplaysIncludeTheirSourceFilename() {
    let sourceURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("ordering.invoke.sigils")
    let run = ScriptRun.snapshot(
        stack: [], output: "",
        diagnostic: "51:12: undefined-variable: Undefined variable user_partial",
        diagnosticURL: sourceURL, diagnosticLine: 51, diagnosticColumn: 12
    )
    #expect(run.displayDiagnostic ==
        "ordering.invoke.sigils:51:12: undefined-variable: Undefined variable user_partial")

    let warning = ScriptWarning(
        message: "8:4: argument-error: warning",
        url: sourceURL, line: 8, column: 4
    )
    #expect(warning.displayMessage ==
        "ordering.invoke.sigils:8:4: argument-error: warning")
}

@Test func studioRuntimeUsesRunURLWhenDiagnosticLosesItsSource() async {
    let sourceURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("active-error.sigils")
    let runtime = StudioRuntime(
        importRoot: sourceURL.deletingLastPathComponent(),
        sourceURL: sourceURL
    )
    let run = await runtime.run("\"{{missing_value}}\"")
    #expect(run.diagnosticURL == sourceURL)
    #expect(run.displayDiagnostic?.hasPrefix(
        "active-error.sigils:1:4: undefined-variable:"
    ) == true)
}

@Test func studioRuntimePrefersImportedRuneURLToRunFallback() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let sourceURL = directory.appendingPathComponent("invoke.sigils")
    let runeURL = directory.appendingPathComponent("broken.rune")
    try Data("""
    {:run<0
      "{{missing_value}}"
    }>1
    """.utf8).write(to: runeURL)
    let runtime = StudioRuntime(importRoot: directory, sourceURL: sourceURL)

    let run = await runtime.run("&broken\n!broken:run")

    #expect(run.diagnosticURL == runeURL)
    #expect(run.displayDiagnostic?.hasPrefix(
        "broken.rune:2:6: undefined-variable:"
    ) == true)
}

@Test func successfulOperationsDoNotProduceWarnings() {
    let run = ScriptRun.execute(
        "&:numbers\n\"42\" !numbers:parse$0"
    )
    #expect(run.diagnostic == nil)
    #expect(run.stack.map(\.text) == ["42"])
    #expect(run.warnings.isEmpty)
}

@Test func studioRuntimeEnablesANSIConsoleOutput() async {
    let runtime = StudioRuntime(importRoot: FileManager.default.temporaryDirectory)
    let run = await runtime.run("&:console\n#(name: \"Ada\") !console:pp")
    #expect(run.diagnostic == nil)
    #expect(run.output.contains("\u{1B}[2m"))
    #expect(run.output.contains("\u{1B}[96m"))
    #expect(run.output.contains("\u{1B}[0m"))
}
