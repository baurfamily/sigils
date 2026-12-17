import Foundation
import Testing
@testable import Sigils

@Test(arguments: [
    "missing", ":missing", "::missing", ".missing",
])
func unusedDefaultsDoNotResolveNamesOrRunCalls(fallback: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("5")
    let result = interpreter.evaluate("~\(fallback)")
    #expect(result.error == nil)
    #expect(result.output.isEmpty)
    #expect(interpreter.stack == [.number(5)])
}

@Test(arguments: ["!missing", "!:missing", "!::missing", "!{ !missing }"])
func eagerDefaultsResolveAndRunCallsEvenWhenUnused(fallback: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("5")
    let result = interpreter.evaluate("~\(fallback)")
    #expect(result.error != nil)
    #expect(interpreter.stack == [.number(5)])
}

@Test(arguments: [
    ("[missing + 1]", ErrorCode.undefinedVariable),
    ("[1 + \"wrong type\"]", ErrorCode.typeError),
    ("[1 +]", ErrorCode.syntaxError),
])
func bracketedDefaultFailuresPreserveStateAndAllowRecovery(
    fallback: String, expectedError: ErrorCode
) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | .null")
    let before = interpreter.stack
    let result = interpreter.evaluate("~\(fallback)")
    #expect(result.error?.code == expectedError)
    #expect(interpreter.stack == before)
    _ = try interpreter.execute("~[2 + 3] |<")
    #expect(interpreter.stack == [.number(99), .array([.number(5)])])
}

@Test(arguments: ["!missing", "7 8"])
func defaultFailuresPreserveCallerStateAndEarlierEffects(body: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("0 ->changed 99 | .null")
    let before = interpreter.stack
    let inputs = body == "!missing" ? "" : "<0"
    let outputs = body == "!missing" ? "" : ">2"
    let result = interpreter.evaluate("""
    ~{\(inputs)
      1 ->:changed
      "before" !print
      \(body)
    }\(outputs)
    """)
    #expect(result.error?.code == (body == "!missing" ? .unknownFunction : .typeError))
    #expect(result.output == "before\n")
    #expect(interpreter.variables["changed"] == .number(1))
    #expect(interpreter.stack == before)
    _ = try interpreter.execute("~8")
    #expect(interpreter.stack == [.number(99), .boundary, .number(8)])
}

@Test func unannotatedDefaultsDiscardLeftoversWithoutLosingReturnedClosures() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 .null ~{
      10 ->count
      "discarded"
      | 1 2 |<
      {<0 :count 1 + ->:count :count }>1
    } ->counter
    """)
    #expect(interpreter.stack == [.number(99)])
    _ = try interpreter.execute("!counter !counter")
    #expect(interpreter.stack == [.number(99), .number(11), .number(12)])
}

@Test func computedDefaultsPreserveEmptyBoundariesAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 |")
    _ = try interpreter.execute("~{<0 7 }>1")
    #expect(interpreter.stack == [.number(99), .boundary, .number(7)])
    _ = try interpreter.execute("|<")
    #expect(interpreter.stack == [.number(99), .array([.number(7)])])
}

@Test func defaultReturnedClosuresRetainTheirEnvironmentsAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:make<1
      ->count
      {<0
        {<0 :count 1 + ->:count :count }>1
      }>1
    }>1
    10 !make ->fallback
    .null ~fallback ->counter
    """)
    _ = try interpreter.execute("!counter !counter")
    #expect(interpreter.stack == [.number(11), .number(12)])
}

@Test func defaultsDoNotTurnStructuredREPLErrorsIntoMissingValues() {
    var interpreter = Interpreter()
    #expect(interpreter.executeInteractive("missing").error?.code == .undefinedVariable)
    let before = interpreter.stack
    #expect(interpreter.evaluate("~8").error == nil)
    #expect(interpreter.stack == before)
}

@Test func computedDefaultsPreserveConditionalCallableProvenance() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 !(? .true .null ~{<0 { 7 } }>1)")
    #expect(interpreter.stack == [.number(99), .number(7)])
}

@Test func skippedDefaultsDoNotSupplyAnUnrelatedCallableToConditionalInvocation() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{ 123 }")
    let before = interpreter.stack
    #expect(interpreter.evaluate("!(? .true ~missing)").error?.code == .typeError)
    #expect(interpreter.stack == before)
}

@Test func defaultsDoNotWeakenRequiredFunctionInputs() {
    var interpreter = Interpreter()
    #expect(interpreter.evaluate("!{<1 ~0 }>1").error?.code == .stackUnderflow)
    #expect(interpreter.stack.isEmpty)
}

@Test func steppingOverAComputedDefaultEvaluatesItOnce() {
    var session = ExecutionSession(source: """
    99 .null
    ~{<0 "compute" !print 7 }>1
    10 +
    """)
    while session.nextLocation?.line == 1 { _ = session.step() }
    let step = session.step()
    #expect(step.output == "compute\n")
    #expect(session.stack == [.number(99), .number(7)])
    #expect(session.nextLocation?.line == 3)
    while !session.isFinished { _ = session.step() }
    #expect(session.output == "compute\n")
    #expect(session.stack == [.number(99), .number(17)])
}

@Test(arguments: [16, 17, 160])
func computedDefaultNestingIsBoundedAndRecoversAfterFailure(depth: Int) {
    var interpreter = Interpreter()
    let source = String(repeating: "~{ ", count: depth) + "7"
        + String(repeating: " }", count: depth)
    let result = interpreter.evaluate(source)
    if depth == 16 {
        #expect(result.error == nil)
        #expect(interpreter.stack == [.number(7)])
    } else {
        #expect(result.error?.code == .typeError)
        #expect(interpreter.stack.isEmpty)
        #expect(interpreter.evaluate("~!{ 7 }").error == nil)
        #expect(interpreter.stack == [.number(7)])
    }
}

@Test func defaultsSamplePrintsOnlyTheNeededComputedDefault() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/FeaturePlaygrounds/defaults.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute(source) == """
    8
    fallback
    0
    .false
    7
    kept
    computing default
    42
    5
    9
    12
    .true
    8
    99

    """)
    #expect(interpreter.stack.isEmpty)
}
