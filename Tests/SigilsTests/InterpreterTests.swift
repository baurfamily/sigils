import Foundation
import Testing
@testable import Sigils

@Test func taskAwaitReturnsPrivateResultAndPreservesCallerStack() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    99 5 !task%{<1 2 * }>1 ->work
    work !await
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [.number(99), .number(10)])
}

@Test func detachedInvocationSupportsNamedAndStackCallables() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {:double<1 2 * }>1
    5 !%double ->named
    6 double !% ->stacked
    named ! ->first
    stacked ! ->second
    first second
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [.number(10), .number(12)])
}

@Test func failedImplicitResolutionRestoresTaskOperandsAtomically() throws {
    var interpreter = Interpreter()
    #expect(interpreter.evaluate("""
    2 !%{<1 3 + }>1 ->left
    1 !%{<1 !missingOperation }>1 ->right
    left right
    """).error == nil)
    let left = try #require(interpreter.stack.first)
    let right = try #require(interpreter.stack.last)
    let result = interpreter.evaluate("+")
    #expect(result.error?.identifier == "unknown-function")
    #expect(interpreter.stack == [left, right])
}

@Test func taskAliasesShareIdentityAndSettledFailure() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    !task%{<0 !missingOperation }>1 ->original
    original ->alias
    original !await${<1 ->failure failure.type }>1 ->first
    alias !await${<1 ->failure failure.type }>1 ->second
    first second
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [
        .string("unknown-function"), .string("unknown-function"),
    ])
    let original = try #require(interpreter.variables["original"])
    let alias = try #require(interpreter.variables["alias"])
    guard case .task(let originalTask) = original,
          case .task(let aliasTask) = alias else {
        Issue.record("task aliases must retain task values")
        return
    }
    #expect(originalTask === aliasTask)
}

@Test func taskCancellationIsIdempotentAfterCompletion() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    21 !task%{<1 2 * }>1 ->work
    work !await ->value
    work !cancel
    work !state ->state
    value state
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [.number(42), .string("completed")])
}

@Test func taskCapturesAreFrozenAndCannotBeStoredThrough() {
    var interpreter = Interpreter()
    let captured = interpreter.evaluate("""
    7 ->limit
    !task%{<0 :limit }>1 ->work
    9 ->limit
    work !await
    """)
    #expect(captured.error == nil)
    #expect(interpreter.stack == [.number(7)])

    var writer = Interpreter()
    let rejected = writer.evaluate("""
    0 ->count
    !task%{<0 1 ->:count }>1 ->work
    work !await
    """)
    #expect(rejected.error?.code == .invalidContext)
    #expect(writer.variables["count"] == .number(0))
}

@Test func taskCaptureIsolationAlsoAppliesInsideInterpolation() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    0 ->count
    !task%{<0 "{{1 ->:count :count}}" }>1 ->work
    work !await
    """)
    #expect(result.error?.code == .invalidContext)
    #expect(interpreter.variables["count"] == .number(0))
}

@Test func nativeDelayCompletesAsynchronouslyAndSupportsAttachedCallbacks() {
    var interpreter = Interpreter()
    let started = Date()
    let result = interpreter.evaluate("""
    &:time
    !time:delay#(milliseconds: 20)%{<1
      "elapsed" !print
    }>0 ->later
    later !await
    """)
    #expect(result.error == nil)
    #expect(result.output == "elapsed\n")
    #expect(Date().timeIntervalSince(started) >= 0.015)
    #expect(interpreter.stack == [.null])
}

@Test func intervalNextAndCompletionUseOneShotTasks() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:time
    !time:interval#(milliseconds: 5) ->ticks
    ticks !next ->first
    first !await ->tick
    ticks !completion ->finished
    ticks !stop
    finished !await ->state
    tick state
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [.number(1), .taskState(.stopped)])
}

@Test func completedExternalTaskStillRunsNewlyAttachedCallback() throws {
    var interpreter = Interpreter()
    let created = interpreter.evaluate("""
    &:time
    !time:delay#(milliseconds: 5) ->later
    """)
    #expect(created.error == nil)
    Thread.sleep(forTimeInterval: 0.015)
    let completed = interpreter.evaluate("""
    later !then%{<1 "later" !print }>0
    """)
    #expect(completed.error == nil)
    #expect(completed.output == "later\n")
}

@Test func cancelledIntervalWaiterDoesNotConsumeTheNextTick() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:time
    !time:interval#(milliseconds: 5) ->ticks
    ticks !next ->cancelled
    ticks !next ->live
    cancelled !cancel
    live !await ->tick
    ticks !stop
    tick
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack == [.number(1)])
}

@Test func timerPumpDeliversRecurringCallbacksBetweenEvaluations() throws {
    var interpreter = Interpreter()
    let created = interpreter.evaluate("""
    &:time
    !time:interval#(milliseconds: 5)%{<1
      ->tick
      "tick {{tick}}" !print
    }>0 ->ticks
    """)
    #expect(created.error == nil)
    func pump() -> ExecutionResult {
        let deadline = Date().addingTimeInterval(0.2)
        repeat {
            Thread.sleep(forTimeInterval: 0.01)
            let result = interpreter.pumpTimers()
            if !result.output.isEmpty { return result }
        } while Date() < deadline
        return ExecutionResult(output: "", error: nil)
    }
    let first = pump()
    let second = pump()
    #expect(first.output.contains("tick "))
    #expect(second.output.contains("tick "))
    #expect(first.output != second.output)
    #expect(interpreter.evaluate("ticks !stop").error == nil)
}

@Test func timerPumpDeliversCompletedDelayCallbacksWithoutForcingTask() throws {
    var interpreter = Interpreter()
    #expect(interpreter.evaluate("""
    &:time
    !time:delay#(milliseconds: 5)%{<1 "done" !print }>0 ->later
    """).error == nil)
    let deadline = Date().addingTimeInterval(0.2)
    var output = ""
    while output.isEmpty, Date() < deadline {
        Thread.sleep(forTimeInterval: 0.01)
        output += interpreter.pumpTimers().output
    }
    #expect(output == "done\n")
}

@Test func httpGetIsLazyAndResolvesIntoAResponseRecord() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:http
    "http://127.0.0.1:1/unavailable" !http:get ->response
    response ?! .pending ==
    response $0
    response !
    """)
    #expect(result.error == nil)
    #expect(interpreter.stack.count == 3)
    #expect(interpreter.stack[1] == .boolean(true))
    #expect(interpreter.stack[2] == .number(0))
}

@Test func failedTaskRecoveryCanCaptureTheTaskWithoutCollectorRecursion() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    http://127.0.0.1:1/profile !get ->profileResponse
    profileResponse ${ "recovered" !print }
    """)
    #expect(result.error == nil)
    #expect(interpreter.taskSnapshots().contains { $0.name == "profileResponse" })
}

@Test func requestObjectsRetainConfigurationAcrossSnapshots() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:http
    http://127.0.0.1:8765/orders
      !http:request#(method: "POST", headers: #("X-Test": "yes"), body: "{}")
      ->request
    """)
    #expect(result.error == nil)
    #expect(interpreter.variables["request"] != nil)
    let data = try interpreter.sessionSnapshotData()
    let restored = try Interpreter(restoringSession: data)
    #expect(restored.variables["request"] != nil)
}

@Test func failedEvaluationStopsIntervalsCreatedByThatEvaluation() {
    var interpreter = Interpreter()
    let started = interpreter.evaluate("""
    &:time
    !time:interval#(milliseconds: 5) ->ticks
    !missing
    """)
    #expect(started.error?.code == .unknownFunction)
    guard let timer = interpreter.variables["ticks"], case .timer(let value) = timer else {
        Issue.record("Expected ticks binding to retain its timer")
        return
    }
    #expect(value.status == "stopped")
}

@Test func runtimeTaskSnapshotsExposeBindingsAndCancellation() {
    var interpreter = Interpreter()
    let started = interpreter.evaluate("""
    &:time
    !time:delay#(milliseconds: 1000) ->later
    """)
    #expect(started.error == nil)
    let task = interpreter.taskSnapshots().first
    #expect(task?.name == "later")
    #expect(task?.kind == "task")
    #expect(task?.state == "pending")
    if let id = task?.id {
        #expect(interpreter.cancelTask(id: id))
    }
    #expect(interpreter.taskSnapshots().first?.state == "cancelled")
}

@Test(arguments: [
    ("deferred-file-report", """
    numeric lines=5
    total=160
    longest entry=3 graphemes

    """),
    ("callbacks-and-cancellation", """
    first observer: 10
    observed 10
    state before await=.pending
    result=10
    state after cleanup=.completed
    cancelled before use

    """),
    ("isolated-failures", """
    first lookup failed: order-not-found
    second lookup failed: order-not-found
    .failed
    captured answer=30

    """),
])
func taskSamplesProduceDocumentedOutput(name: String, expected: String) throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let directory = root.appendingPathComponent("Samples/Tasks")
    let source = try String(
        contentsOf: directory.appendingPathComponent("\(name).sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    interpreter.importRoot = directory
    #expect(try interpreter.execute(source) == expected)
    #expect(interpreter.stack.isEmpty)
}

@Test func timedTaskSampleRunsAHeartbeatAndStopsCleanly() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/Tasks/timed-heartbeat.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    let output = try interpreter.execute(source)
    #expect(output.contains("heartbeat 1\n"))
    #expect(output.contains("delay completed\n"))
    #expect(output.hasSuffix("heartbeat state=.stopped\n"))
    #expect(interpreter.stack.isEmpty)
}

@Test func bundledGrimoireResourceIsAvailable() throws {
    let root = try #require(StandardLibrary.grimoireURL)
    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory))
    #expect(isDirectory.boolValue)
}

@Test func bundledHTTPServerExportsRequestShape() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("&:http")

    let server = try #require(interpreter.moduleInfo(named: "http:server"))
    let request = try #require(server.exports.first { $0.name == "RequestShape" })
    #expect(request.kind == "shape")
    #expect(request.summary.contains("method"))
    #expect(request.summary.contains("text"))
    #expect(request.summary.contains("remote"))
    #expect(
        interpreter.sourceDescription(named: "http:server:RequestShape")?
            .hasPrefix("#<(") == true
    )
}

@Test func consolePrettyPrintUsesSelfHostedANSIWhenEnabled() throws {
    var interpreter = Interpreter()
    interpreter.stdoutSupportsANSI = true
    let output = try interpreter.execute("""
    &:console
    #(name: "Ada", active: .true, count: 3, state: .null) !console:pp
    """)

    #expect(output.contains("\u{1B}[2m#(\u{1B}[0m"))
    #expect(output.contains("\u{1B}[96mname\u{1B}[0m"))
    #expect(output.contains("\u{1B}[92mAda\u{1B}[0m"))
    #expect(output.contains("\u{1B}[93m.true\u{1B}[0m"))
    #expect(output.contains("\u{1B}[93m3\u{1B}[0m"))
    #expect(output.contains("\u{1B}[95mnull\u{1B}[0m"))

    _ = try interpreter.execute("""
    "warning" !console:paint#(code: 31)
    """)
    #expect(interpreter.stack.last == .string("\u{1B}[31mwarning\u{1B}[0m"))
}

@Test func scalarsAndPrint() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("5\n12.2 -8 0.1 \"hello\" !print")
    #expect(output == "hello\n")
    #expect(interpreter.stack == [.number(5), .number(12.2), .number(-8), .number(0.1)])
}

@Test func standaloneExecutionRequiresAnExplicitConsoleImport() {
    var interpreter = Interpreter()
    interpreter.interactivePrelude = false
    let result = interpreter.evaluate(#""hello" !print"#)
    #expect(result.error?.code == .unknownFunction)
}

@Test func replSourceIntrospectionCoversFunctionsStructsAndShapes() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:console
    {#:Named<#(text:string)
      {:show .self.text !print}
    }
    #<(name:string) ->Person
    """)
    #expect(result.error == nil)
    #expect(interpreter.sourceDescription(named: "console:print")?.contains("{:print<1") == true)
    #expect(interpreter.sourceDescription(named: "Named")?.contains("{:show") == true)
    #expect(interpreter.sourceDescription(named: "Named:show")?.contains(".self.text") == true)
    #expect(interpreter.sourceDescription(named: "Person") == "#<(name: string)")
}

@Test func replSourceIntrospectionIncludesGatedOverloads() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {route<1
      #/ ?@0:"known" /
      "known"
    }>1
    {route<1
      "fallback"
    }>1
    """)
    #expect(result.error == nil)
    let source = interpreter.sourceDescription(named: "route")
    #expect(source?.contains("#/ ?@0:\"known\" /") == true)
    #expect(source?.contains("fallback") == true)
}

@Test func additionConsumesOnlyTopTwoValues() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("9 1 4+ -2.5+")
    #expect(interpreter.stack == [.number(9), .number(2.5)])
}

@Test func interactiveExecutionsRetainStack() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("1")
    _ = try interpreter.execute("4")
    _ = try interpreter.execute("+")
    #expect(try interpreter.execute("!print") == "5\n")
    #expect(interpreter.stack.isEmpty)
}

@Test(arguments: ["+ 4", "!print", "\"unfinished", "\"two\nlines\"", "1.", "-", "!unknown"])
func invalidProgramsFailWithoutChangingStack(source: String) throws {
    var interpreter = Interpreter()
    #expect(throws: LanguageError.self) { try interpreter.execute(source) }
    #expect(interpreter.stack.isEmpty)
}

@Test func failureRetainsSuccessfulInstructionsAndOperands() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("7")
    #expect(throws: LanguageError.self) {
        try interpreter.execute("!print 1 \"not a number\" +")
    }
    #expect(interpreter.stack == [.number(1), .string("not a number")])
}

@Test(arguments: [
    ("9 4 1 -", 3.0),
    ("9 2 3 *", 6.0),
    ("9 8 2 /", 4.0),
    ("9 5 2 /", 2.5),
    ("9 1 3 /", 1.0 / 3.0),
    ("9 -8 2 /", -4.0),
    ("9 4 -1 -", 5.0),
])
func arithmeticPreservesDeeperStack(source: String, result: Double) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute(source)
    #expect(interpreter.stack == [.number(9), .number(result)])
}

@Test func concatenationProducesAStackValueWithoutOutput() throws {
    var interpreter = Interpreter()
    #expect(try interpreter.execute("\"hello\" \" \" + \"world\" +") == "")
    #expect(interpreter.stack == [.string("hello world")])
}

@Test(arguments: ["1 0 /", "0 0 /", "1 -0 /", "1 0 / 2 +", "1 0 / 2 -",
                  "1 0 / 2 *", "1 0 / 2 /",
                  "2 1 0 / +", "2 1 0 / -", "2 1 0 / *", "2 1 0 / /",
                  "1 0 / 2 0 / +"])
func zeroDivisionAndNumericNullPropagation(source: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute(source)
    #expect(interpreter.stack == [.null])
}

@Test func nullPrintingConsumesWithoutOutput() throws {
    var interpreter = Interpreter()
    #expect(try interpreter.execute("7 1 0 / !print") == "")
    #expect(interpreter.stack == [.number(7)])
}

@Test(arguments: ["1 0 / \"hello\" + \" world\" +",
                  "\"hello\" 1 0 / + \" world\" +"])
func nullConcatenationCoercesToEmptyText(source: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute(source)
    #expect(interpreter.stack == [.string("hello world")])
}

@Test(arguments: ["\"text\" 1 -", "\"text\" 2 *", "\"text\" 2 /", "1 0 / \"text\" *",
                  "* 2", "/ 2", "4 -", "4 *", "4 /", "1 + 2", "1 * 2", "1 / 2", "1 - 2"])
func invalidArithmeticStopsExecution(source: String) throws {
    var interpreter = Interpreter()
    #expect(throws: LanguageError.self) { try interpreter.execute(source) }
}

@Test func operatorsNeverConsumeFollowingValues() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("1 2 + 4")
    #expect(interpreter.stack == [.number(3), .number(4)])
}

@Test func signedLiteralsDoNotBecomeSubtraction() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("4 -1")
    #expect(interpreter.stack == [.number(4), .number(-1)])
}

@Test func underflowPreservesExistingStackAcrossExecutions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("7")
    #expect(throws: LanguageError.self) { try interpreter.execute("+ 4") }
    #expect(interpreter.stack == [.number(7)])
}

@Test func sequentialStorageAndValueReads() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("10 3 ->right ->left left right -")
    #expect(interpreter.stack == [.number(7)])
    #expect(interpreter.variables == ["left": .number(10), "right": .number(3)])
}

@Test func bindingsPersistAndReadsAreSnapshots() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("5 ->x")
    _ = try interpreter.execute("x 8 ->x x")
    #expect(interpreter.stack == [.number(5), .number(8)])
    #expect(interpreter.variables["x"] == .number(8))
}

@Test func nullBindingIsNotUndefined() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("1 0 / ->x x")
    #expect(interpreter.variables["x"] == .null)
    #expect(interpreter.stack == [.null])
}

@Test func attachedStorageAndIdentifierRules() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("1->_value2 2->Value _value2 Value")
    #expect(interpreter.stack == [.number(1), .number(2)])
    #expect(interpreter.evaluate("value").error?.code == .undefinedVariable)
    #expect(interpreter.evaluate("3 ->2x").error?.code == .invalidDestination)
    #expect(interpreter.variables["Value"] == .number(2))
}

@Test func detachedStoragePreservesPrefixAndStopsBeforeReadingName() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("8 ->x\n5 -> x\nx")
    #expect(result.error?.code == .missingAttachedDestination)
    #expect(result.error?.line == 2)
    #expect(result.error?.column == 3)
    #expect(interpreter.variables["x"] == .number(8))
    #expect(interpreter.stack == [.number(5)])
}

@Test func storageUnderflowDoesNotReplaceABinding() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("7 ->x")
    #expect(interpreter.evaluate("->x").error?.code == .stackUnderflow)
    #expect(interpreter.variables["x"] == .number(7))
}

@Test func failurePreservesOutputAndDoesNotRunFollowingInstructions() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("\"before\" !print 5 ->x missing 99 ->x")
    #expect(result.output == "before\n")
    #expect(result.error?.code == .undefinedVariable)
    #expect(interpreter.variables["x"] == .number(5))
    #expect(interpreter.stack.isEmpty)
}

@Test func interactiveErrorsAreStructuredStackValues() throws {
    var interpreter = Interpreter()
    let result = interpreter.executeInteractive("5 -> x")
    let error = try #require(result.error)
    #expect(interpreter.stack == [.number(5), .error(error)])
    #expect(interpreter.stack.last?.description == "err:<missing-attached-destination, 1>")
    _ = try interpreter.execute("8 ->x x")
    #expect(interpreter.stack == [.number(5), .error(error), .number(8)])
}

@Test func failedArithmeticKeepsBothOperands() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("99 \"hello\" 4 + 8")
    #expect(result.error?.code == .typeError)
    #expect(interpreter.stack == [.number(99), .string("hello"), .number(4)])
}

@Test func peekStoresOnlyTopWithoutChangingStack() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 5 ?->x")
    #expect(interpreter.stack == [.number(99), .number(5)])
    #expect(interpreter.variables["x"] == .number(5))
    _ = try interpreter.execute("->y x y +")
    #expect(interpreter.stack == [.number(99), .number(10)])
}

@Test func peekPersistsAcrossInteractiveSubmissions() throws {
    var interpreter = Interpreter()
    _ = interpreter.executeInteractive("5")
    _ = interpreter.executeInteractive("?->x")
    #expect(try interpreter.execute("!print x !print") == "5\n5\n")
}

@Test(arguments: ["?", "? ->x", "?+", "?!print", "??->x"])
func unsupportedPeekModifiersPreserveState(source: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("5")
    let result = interpreter.evaluate(source)
    #expect(result.error?.code == .syntaxError)
    #expect(interpreter.stack == [.number(5)])
    #expect(interpreter.variables.isEmpty)
}

@Test func malformedPeekDoesNotRebindOrReadDetachedName() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("8 ->x")
    let result = interpreter.evaluate("5\n?-> x")
    #expect(result.error?.code == .missingAttachedDestination)
    #expect(result.error?.line == 2)
    #expect(result.error?.column == 1)
    #expect(interpreter.stack == [.number(5)])
    #expect(interpreter.variables["x"] == .number(8))
}

@Test func emptyPeekDoesNotRebind() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("8 ->x")
    #expect(interpreter.evaluate("?->x").error?.code == .stackUnderflow)
    #expect(interpreter.variables["x"] == .number(8))
    #expect(interpreter.stack.isEmpty)
}

@Test func peekCanInspectStructuredErrorWithoutConsumingIt() throws {
    var interpreter = Interpreter()
    let failure = try #require(interpreter.executeInteractive("missing").error)
    _ = try interpreter.execute("?->failure")
    #expect(interpreter.stack == [.error(failure)])
    #expect(interpreter.variables["failure"] == .error(failure))
}

@Test func underscoreRemainsAnOrdinaryDestination() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("5 ?->_")
    #expect(interpreter.stack == [.number(5)])
    #expect(interpreter.variables["_"] == .number(5))
}
