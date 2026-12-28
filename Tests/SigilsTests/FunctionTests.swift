import Testing
@testable import Sigils

@Test func escapedCapturesSurviveSubmissionsAndInterpreterCopiesStayIndependent() throws {
    var original = Interpreter()
    _ = try original.execute("""
    {<0
      10 ->x
      {<0 :x 1 + ->:x :x }>1
    }>1 ->factory
    !factory ->counter
    """)
    var copy = original
    _ = try original.execute("!counter !counter")
    _ = try copy.execute("!counter")
    #expect(original.stack == [.number(11), .number(12)])
    #expect(copy.stack == [.number(11)])
    _ = try original.execute("!counter")
    #expect(original.stack.last == .number(13))
}

@Test func explicitOuterWritesSurvivePrivateFailureAndREPLRemainsUsable() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("10 ->x {:fail<1 20 ->:x !print + }>0")
    let result = interpreter.executeInteractive("99 8 !fail")
    #expect(result.error?.code == .stackUnderflow)
    #expect(result.output == "8\n")
    #expect(interpreter.variables["x"] == .number(20))
    #expect(interpreter.stack.count == 2)
    #expect(interpreter.stack.first == .number(99))
    guard case .error = interpreter.stack.last else {
        Issue.record("Interactive failure must append its structured error")
        return
    }
    _ = try interpreter.execute("x !print")
    #expect(interpreter.variables["x"] == .number(20))
}

@Test func functionFailureReportsTheOriginalBodyLocationAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:fail<0

      1 +
    }>0
    """)
    let result = interpreter.evaluate("99 !fail")
    #expect(result.error?.line == 3)
    #expect(result.error?.column == 5)
    #expect(interpreter.stack == [.number(99)])
}

@Test func returnedNamedFunctionValuesKeepTheirLexicalEnvironment() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:factory<0
      4 ->x
      {:read<0 :x }>1
      read
    }>1
    !factory ->reader
    """)
    _ = try interpreter.execute("!reader")
    #expect(interpreter.stack == [.number(4)])
    #expect(interpreter.variables["read"] == nil)
}

@Test func functionDescriptionsIncludeTheirInputAndOutputShape() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:shared
      1
    }
    {:private<1
      2
    }>1
    {:many<2
      3 4
    }>| 
    """)
    #expect(interpreter.variables["shared"]?.description == "{… …}")
    #expect(interpreter.variables["private"]?.description == "{<1 >1}")
    #expect(interpreter.variables["many"]?.description == "{<2 >|}")
}

@Test func callableAliasesShareIdentityButDifferentFactoriesDoNot() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("{<0 {<0 1 }>1 }>1 ->factory !factory ->first first ->alias !factory ->second")
    #expect(interpreter.variables["first"] == interpreter.variables["alias"])
    #expect(interpreter.variables["first"] != interpreter.variables["second"])
}

@Test(arguments: [
    "{:bad<0 1 }",
    "{:bad 1 }>1",
    "{:bad<-1 1 }>1",
    "{:bad?<1.5 1 }>1",
    "{:bad<999999999999999999999999 1 }>1",
    "{:bad?0 1 }>1",
    "{:bad<0 {<0 1 }>1",
])
func invalidDefinitionsDoNotInstallBindingsOrChangeTheStack(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99")
    let result = interpreter.evaluate(code)
    #expect(result.error?.code == .syntaxError)
    #expect(interpreter.variables["bad"] == nil)
    #expect(interpreter.stack == [.number(99)])
}

@Test func bracesInStringsDoNotEndFunctionBodies() throws {
    var interpreter = Interpreter()
    #expect(try interpreter.execute("{:braces<0 \"{hello}\" !print }>0 !braces") == "{hello}\n")
    #expect(interpreter.stack.isEmpty)
}

@Test func noncallableInvocationFailsBeforeConsumingInputs() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("1 ->notCallable 99")
    let result = interpreter.evaluate("!notCallable")
    #expect(result.error?.code == .typeError)
    #expect(interpreter.stack == [.number(99)])
}

@Test func explicitRecursiveCallIsBoundedWithoutNativeStackExhaustion() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("{:recursive<0 !:recursive }>0 !recursive")
    #expect(result.error?.code == .typeError)
    #expect(result.error?.message.contains("14 or more active function frames") == true)
}

@MainActor @Test(.serialized, arguments: ["!!", "!:descend", "!:other", "loop", "segment"])
func recursiveDepthLimitsIncludeNamedAndMutualCallsAndRecover(call: String) throws {
    for depth in [14, 15, 160] {
        var interpreter = Interpreter()
        let inputs = call == "segment" ? "|" : "1"
        let recursiveStep: String
        switch call {
        case "loop": recursiveStep = "| n 1 - |< (!!)>1 +"
        case "segment": recursiveStep = "| n 1 - |!! +"
        default: recursiveStep = "n 1 - \(call) +"
        }
        _ = try interpreter.execute("""
        {:descend<\(inputs)
          ->n
          n
          (? [n > 0] \(recursiveStep))
        }>1
        {:other<1
          ->n
          n
          (? [n > 0] n 1 - !:descend +)
        }>1
        """)
        let result = interpreter.evaluate("99 \(depth - 1) !descend")
        if depth == 14 {
            #expect(result.error == nil)
            #expect(interpreter.stack == [.number(99), .number(91)])
        } else {
            #expect(result.error?.code == .typeError)
            #expect(result.error?.message.contains("14 or more active function frames") == true)
            #expect(interpreter.stack == [.number(99)])
        }
        let before = interpreter.stack
        #expect(interpreter.evaluate("!!").error?.code == .invalidContext)
        #expect(interpreter.stack == before)
        _ = try interpreter.execute("3 !descend")
        #expect(interpreter.stack == before + [.number(6)])
    }
}

@Test func escapedAnonymousRecursiveFunctionsRetainTheirEnvironmentAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {<0
      10 ->base
      {<1
        ->n
        base
        (? [n > 0] n 1 - !! +)
      }>1
    }>1 ->factory
    !factory ->sum
    """)
    _ = try interpreter.execute("3 !sum")
    _ = try interpreter.execute("2 !sum")
    #expect(interpreter.stack == [.number(40), .number(30)])
}

@Test func recursiveFailuresPreserveEffectsAndOriginalBodyLocations() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    0 ->calls
    {:fail<1
      ->n
      :calls 1 + ->:calls
      n !print
      (? [n > 0] n 1 - !!)
      (? [n == 0]
        !missing
      )
    }>0
    """)
    let result = interpreter.evaluate("99 2 !fail")
    #expect(result.error?.code == .unknownFunction)
    #expect(result.error?.line == 8)
    #expect(result.error?.column == 5)
    #expect(result.output == "2\n1\n0\n")
    #expect(interpreter.variables["calls"] == .number(3))
    #expect(interpreter.stack == [.number(99)])
    #expect(interpreter.evaluate("!!").error?.code == .invalidContext)
    _ = try interpreter.execute("1 !{<1 7 }>1")
    #expect(interpreter.stack == [.number(99), .number(7)])
}

@Test func immediateAnonymousCallsUseTheSameInputAndReturnRules() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 10 20 !{<2 + }>1")
    #expect(interpreter.stack == [.number(99), .number(30)])
}

@Test func callbackClausesBindAnonymousAndNamedFunctionsLocally() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:apply<1 %operation<1>1 !operation }>1
    {:double<1 2 * }>1
    3 !apply%double
    4 !apply%{<1 3 * }>1
    """)
    #expect(interpreter.stack == [.number(6), .number(12)])
}

@Test func callbacksRetainTheirDefiningLexicalEnvironment() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:apply<1 %operation<1>1 !operation }>1
    10 ->amount
    {<1 amount + }>1 ->addCaptured
    20 ->amount
    5 !apply%addCaptured
    """)
    #expect(interpreter.stack == [.number(15)])
}

@Test(arguments: [
    "99 5 !apply",
    "99 5 !plain%transform",
    "99 5 !apply%notCallable",
])
func invalidCallbackClausesFailBeforeInputTransfer(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:apply<1 %operation<1>1 !operation }>1
    {plain<1 }>1
    {transform<1 1 + }>1
    1 ->notCallable
    """)
    let result = interpreter.evaluate(code)
    #expect(result.error != nil)
    #expect(interpreter.stack == [.number(99), .number(5)])
}

@Test func callbackFailuresDiscardPrivateValuesButPreserveOuterEffects() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    0 ->calls
    {:apply<1 %operation<1>1 !operation }>1
    """)
    let result = interpreter.evaluate("""
    99 5 !apply%{<1
      :calls 1 + ->:calls
      !missing
    }>1
    """)
    #expect(result.error?.code == .unknownFunction)
    #expect(interpreter.variables["calls"] == .number(1))
    #expect(interpreter.stack == [.number(99)])
}

@Test func steppedCallsMatchOrdinaryRunsWithoutRepeatingOutput() throws {
    let source = """
    1 ->x
    {:increment<0 :x 1 + ->:x :x !print }>0
    !increment !increment x
    """
    var session = ExecutionSession(source: source)
    var interpreter = Interpreter()
    let expectedOutput = try interpreter.execute(source)
    var output = ""
    while !session.isFinished { output += session.step().output }
    #expect(session.stack == interpreter.stack)
    #expect(session.variables["x"] == .number(3))
    #expect(output == expectedOutput)
    #expect(output == "2\n3\n")
}
