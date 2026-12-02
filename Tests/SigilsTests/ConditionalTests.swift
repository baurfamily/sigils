import Testing
@testable import Sigils

@Test func conditionalInvocationNeverUsesAnUnrelatedCallable() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{ \"unrelated\" !print } ->saved saved")
    let before = interpreter.stack
    let result = interpreter.evaluate("!(? .true !{ })")
    #expect(result.error?.code == .typeError)
    #expect(result.output.isEmpty)
    #expect(interpreter.stack == before)
}

@Test func conditionalNoMatchIsDifferentFromASelectedEmptyFactory() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{ 7 } ->saved saved")
    let before = interpreter.stack
    #expect(interpreter.evaluate("!(? .false { !missing })").error == nil)
    #expect(interpreter.stack == before)
    #expect(interpreter.evaluate("!(? .true !{ })").error?.code == .typeError)
    #expect(interpreter.stack == before)
}

@Test(arguments: ["!(? .true 1)", "!(? .true .null)", "!(? .true !{ { 1 } { 2 } })"])
func conditionalInvocationRequiresOneCallable(code: String) {
    var interpreter = Interpreter()
    #expect(interpreter.evaluate(code).error?.code == .typeError)
}

@Test func selectedFactoryCanConsumeCallerInputsBeforeReturningACallable() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 10
    !(? .true !{<1
      ->captured
      { captured }
    }>1)
    """)
    #expect(interpreter.stack == [.number(99), .number(10)])
}

@Test func conditionalInvocationCanExplicitlySelectAnExistingCallable() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{ 7 } ->saved 99 !(? .true saved)")
    #expect(interpreter.stack == [.number(99), .number(7)])
}

@Test func replacingAnExistingSlotDoesNotProduceAnInvocationResult() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{ \"unrelated\" !print }")
    let before = interpreter.stack
    let result = interpreter.evaluate("!(? .true ?->@0)")
    #expect(result.error?.code == .typeError)
    #expect(result.output.isEmpty)
    #expect(interpreter.stack == before)
}

@Test func explicitBooleanCoercionRejectsStoredREPLErrors() {
    var interpreter = Interpreter()
    #expect(interpreter.executeInteractive("missing").error?.code == .undefinedVariable)
    #expect(interpreter.evaluate("->savedError [savedError]").error?.code == .typeError)
    #expect(interpreter.stack.isEmpty)
}

@Test func branchOuterWritesAndOutputSurviveFailure() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("10 ->x 99")
    let result = interpreter.evaluate("(? .true !{ 20 ->:x \"before\" !print + }) 100")
    #expect(result.error?.code == .stackUnderflow)
    #expect(result.output == "before\n")
    #expect(interpreter.variables["x"] == .number(20))
    #expect(interpreter.stack == [.number(99)])
}

@Test func conditionalClosuresKeepTheirScopeAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:factory<1
      ->x
      (? .true { :x 1 + ->:x :x }) ->counter
      counter
    }>1
    10 !factory ->counter
    """)
    _ = try interpreter.execute("!counter !counter")
    #expect(interpreter.stack == [.number(11), .number(12)])
}

@Test func branchAndExpressionFailuresKeepOriginalLocations() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    99
    !(? .true {
      [1 + "wrong"]
    })
    """)
    #expect(result.error?.code == .typeError)
    #expect(result.error?.line == 3)
    #expect(result.error?.column == 6)
    #expect(interpreter.stack == [.number(99)])
}

@Test func conditionalSteppingMatchesOrdinaryExecutionWithoutRepeatedOutput() throws {
    let source = """
    0 ->x
    (? .true 1 ->x)
    !(?
      [x == 1] { "selected" !print 7 }
      missing { !missing }
      { 0 }
    )
    x
    """
    var interpreter = Interpreter()
    let output = try interpreter.execute(source)
    var session = ExecutionSession(source: source)
    var steppedOutput = ""
    while !session.isFinished { steppedOutput += session.step().output }
    #expect(session.stack == interpreter.stack)
    #expect(session.variables["x"] == .number(1))
    #expect(steppedOutput == output)
    #expect(steppedOutput == "selected\n")
}

@Test func quotedDelimitersDoNotTerminateBranches() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    !(? .true { "(? [ ] { })" !print } { !missing })
    """)
    #expect(output == "(? [ ] { })\n")
}

@Test func definingAFunctionStillDefersItsBodyInstructionSyntax() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{:later [}")
    #expect(interpreter.variables["later"] != nil)
    #expect(interpreter.evaluate("!later").error?.code == .syntaxError)
}

@Test func booleanValuesRemainDistinctFromStringsAndNull() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute(".true ?->truth !print .false !print .null !print")
    #expect(output == ".true\n.false\n")
    #expect(interpreter.variables["truth"] == .boolean(true))
    _ = try interpreter.execute("truth \"true\" .null")
    #expect(interpreter.stack == [.boolean(true), .string("true"), .null])
}

@Test func excessiveExpressionNestingReportsAnErrorRatherThanOverflowingTheNativeStack() {
    var interpreter = Interpreter()
    let source = String(repeating: "[", count: 200) + "1" + String(repeating: "]", count: 200)
    #expect(interpreter.evaluate(source).error?.code == .syntaxError)
    #expect(interpreter.stack.isEmpty)
}
