import Foundation
import Testing
@testable import Sigils

@Test func loopsWithoutOutputAnnotationsPublishAllWorkingValues() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 | 1 2 3 |< (->element element element *)
    """)
    #expect(interpreter.stack == [
        .number(99), .number(1), .number(4), .number(9),
    ])
}

@Test func repetitionSeedsRunOnceAndParticipateInCarry() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    0 ->visits
    (*:again
      "seed" !print
      0;
      visits 1 + ->visits
      ?->current
      ?[current < 2]
      ?@0 1 +
      ?[visits < 2]:again
      ?[.false]
    )>1
    visits
    """)
    #expect(output == "seed\n")
    #expect(interpreter.stack == [.number(2), .number(2)])
}

@Test func repetitionTestsCanInspectTheirPrivateStack() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    (*
      0;
      ?@0 1 +
      ?[?@0 < 10]
    )>1
    """)
    #expect(interpreter.stack == [.number(10)])
}

@Test func loopFailuresPreserveBindingsAndConsumeTheWholeSelectedSource() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 2")
    let result = interpreter.evaluate("|(->element element !print !missing)>|")
    #expect(result.error?.code == .unknownFunction)
    #expect(result.output == "2\n")
    #expect(interpreter.variables["element"] == .number(2))
    #expect(interpreter.stack == [.number(99)])
    _ = try interpreter.execute("element 1 +")
    #expect(interpreter.stack == [.number(99), .number(3)])
}

@Test func initializationEffectsSurviveFailureButPrivateWorkingValuesDoNot() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    99 | |< (
      7 ->initialized
      "before" !print
      123
      !missing;
      !missingBody
    )>1
    """)
    #expect(result.error?.code == .unknownFunction)
    #expect(result.output == "before\n")
    #expect(interpreter.variables["initialized"] == .number(7))
    #expect(interpreter.stack == [.number(99)])
}

@Test func nestedLoopsHaveIndependentWorkingStacksAndInitializerSeparators() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    | | 1 2 |< | 3 4 |< |< (
      ->row
      row (0; +)>1
    )>|
    """)
    #expect(interpreter.stack == [.array([.number(3), .number(7)])])
}

@Test func delimitersInStringsAndClosuresDoNotSplitLoopInitialization() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    | |< (
      { "; () []" !print } ->emit
      !emit
      7;
      !missing
    )>1
    """)
    #expect(output == "; () []\n")
    #expect(interpreter.stack == [.number(7)])
}

@Test func loopClosuresRetainSharedLexicalParentsAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:makeCounters<1
      0 ->count
      (->element {<0 :count 1 + ->:count :count }>1)>|
    }>1
    | 1 2 |< !makeCounters ->counters
    """)
    _ = try interpreter.execute("""
    counters !{<| ->second ->first !first !second }>2
    """)
    #expect(interpreter.stack == [.number(1), .number(2)])
}

@Test func loopInterpreterCopiesKeepCapturedStateIndependent() throws {
    var original = Interpreter()
    _ = try original.execute("""
    {:make<0
      0 ->count
      | 1 |< (->element {<0 :count 1 + ->:count :count }>1)>|
    }>1
    !make ->counters
    """)
    var copy = original
    let call = "counters !{<| ->counter !counter }>1"
    _ = try original.execute(call + " " + call)
    _ = try copy.execute(call)
    #expect(original.stack == [.number(1), .number(2)])
    #expect(copy.stack == [.number(1)])
}

@Test func loopFactoriesPreserveConditionalCallableProvenance() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99
    !(? .true !{<0
      | 7 |< (->element { element })>1
    }>1)
    """)
    #expect(interpreter.stack == [.number(99), .number(7)])
}

@Test func labeledRestartThroughAConditionalSkipsTheRestOfBothBodies() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    0 ->n
    (*:again
      n 1 + ->n
      (? [n < 3] ?[.true]:again !missing)
      ?[.false]
    )
    n
    """)
    #expect(interpreter.stack == [.number(3)])
}

@Test func outerRestartDiscardsInnerWorkingValuesButRetainsOuterCarry() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    0 ->n
    (*:outer
      n 1 + ->n
      n
      (*:inner
        999
        ?[n < 3]:outer
        ?[.false]
      )>0
      ?[.false]
    )>1
    """)
    #expect(interpreter.stack == [.number(3)])
}

@Test(arguments: [
    "?[.false]",
    "(* ?[.true]:missing)",
    "(*:same (*:same ?[.false]))",
    "(*:outer !{ ?[.true]:outer })",
    "| |< (0; 1; 2)>1",
])
func unsupportedLoopControlReportsExplicitSyntaxErrors(source: String) {
    var interpreter = Interpreter()
    let result = interpreter.evaluate(source)
    #expect(result.error?.code == .syntaxError)
}

@Test func loopFailuresKeepOriginalSourceLocationsAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:fail<1
      (->element
        element !print
        !missing
      )
    }>0
    """)
    let result = interpreter.evaluate("99 | 1 2 |< !fail")
    #expect(result.error?.line == 4)
    #expect(result.error?.column == 5)
    #expect(result.output == "1\n")
    #expect(interpreter.stack == [.number(99)])
}

@Test func loopSteppingRunsTheWholeLoopOnceAndPreservesTheFollowingLocation() throws {
    let source = """
    | 1 2 3 |<
    (0;
      ?->element
      element !print
      +
    )>1
    10 +
    """
    var interpreter = Interpreter()
    let output = try interpreter.execute(source)
    var session = ExecutionSession(source: source)
    while session.nextLocation?.line == 1 { _ = session.step() }
    let step = session.step()
    #expect(step.output == "1\n2\n3\n")
    #expect(session.stack == [.number(6)])
    #expect(session.nextLocation?.line == 7)
    while !session.isFinished { _ = session.step() }
    #expect(session.output == output)
    #expect(session.stack == interpreter.stack)
}

@Test(arguments: [32, 140], [0, 5, -5])
func loopNestingLimitIsEnforcedWithoutNativeStackOverflow(depth: Int, batchSize: Int) {
    var interpreter = Interpreter()
    let source = batchSize != 0
        ? String(repeating: "1 (<\(batchSize) ", count: depth) + String(repeating: ")", count: depth)
        : String(repeating: "(*", count: depth)
            + "?[.false]" + String(repeating: "?[.false])", count: depth)
    let result = interpreter.evaluate(source)
    if depth == 32 { #expect(result.error == nil) }
    else { #expect(result.error?.code == .syntaxError) }
}

@Test func splitOnFiveSampleProducesTheDocumentedGroups() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/Batching/split-on-five.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute(source).isEmpty)
    #expect(interpreter.stack == [
        .array([.array([.number(1), .number(2)]), .array([.number(3), .number(4)]), .array([.number(6)])]),
        .array([.array([]), .array([.number(1)]), .array([]), .array([.number(2)]), .array([])]),
        .array([.array([])]),
    ])
}

@Test func sharedStackSamplesTransformAndZipWithoutRecyclingOutput() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let folder = root.appendingPathComponent("Samples/SharedStack")
    let doubled = try String(
        contentsOf: folder.appendingPathComponent("double-stack.sigils"), encoding: .utf8
    )
    let zipped = try String(
        contentsOf: folder.appendingPathComponent("zip-stack.sigils"), encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute(doubled) == "2\n4\n6\n")
    #expect(interpreter.stack.isEmpty)
    #expect(try interpreter.execute(zipped) == "(1, \"a\")\n(2, \"b\")\n(3, \"c\")\n")
    #expect(interpreter.stack.isEmpty)
}

@Test(arguments: ["fibonacci", "factorial"], ["loop", "recursive"])
func numericStatelessSamplesPrintSequencesAndSupportIndependentCalls(
    name: String, style: String
) throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let folder = name.prefix(1).uppercased() + name.dropFirst()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/\(folder)/\(name)-\(style).sigils"),
        encoding: .utf8
    )
    let sequence = name == "fibonacci"
        ? [0, 1, 1, 2, 3, 5, 8, 13, 21, 34]
        : [1, 1, 2, 6, 24, 120, 720]
    var interpreter = Interpreter()
    #expect(try interpreter.execute("99\n" + source) == sequence.map { "\($0)\n" }.joined())
    #expect(interpreter.stack == [.number(99)])
    _ = try interpreter.execute("0 !\(name) 10 !\(name) 1 !\(name)")
    #expect(interpreter.stack == [
        .number(99), .number(name == "fibonacci" ? 0 : 1),
        .number(name == "fibonacci" ? 55 : 3_628_800), .number(1),
    ])
}

@Test func batchFiveSampleCollectsShortBatchesAndKeepsCallerValues() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/Batching/batch-five.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute("99\n" + source).isEmpty)
    let forward: Value = .array([
        .array([1, 2, 3, 4, 5].map { Value.number(Double($0)) }),
        .array([.number(6), .number(7)]),
    ])
    let reverse: Value = .array([
        .array([7, 6, 5, 4, 3].map { Value.number(Double($0)) }),
        .array([.number(2), .number(1)]),
    ])
    let expected: [Value] = [.number(99), forward, reverse, reverse, forward, .array([])]
    #expect(interpreter.stack == expected)
}

@Test(arguments: [Int.max, Int.min])
func batchSizesLargerThanTheSourceDoNotOverflowOrPad(width: Int) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("| 1 2 3 |< (<\(width) |<)>1")
    let expected: [Value] = width > 0
        ? [.number(1), .number(2), .number(3)]
        : [.number(3), .number(2), .number(1)]
    #expect(interpreter.stack == [.array(expected)])
}

@Test(arguments: [5, -5])
func batchFailuresPreserveWritesAndOutputWithoutReturningWorkingValues(width: Int) {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    99 | 1 2 3 4 5 6 7 |(<\(width)
      ?->last
      "batch" !print
      !{<5 }>0
    )
    """)
    #expect(result.error?.code == .stackUnderflow)
    #expect(result.output == "batch\nbatch\n")
    #expect(interpreter.variables["last"] == .number(width > 0 ? 1 : 7))
    #expect(interpreter.stack == [.number(99)])
}

@Test(arguments: [5, -5])
func steppingOverBatchLoopsExecutesAllBatchesOnlyOnce(width: Int) {
    var session = ExecutionSession(source: """
    | 1 2 3 4 5 6 7 |<
    (<\(width) "batch" !print |< ->last)
    last
    """)
    while session.nextLocation?.line == 1 { _ = session.step() }
    let step = session.step()
    #expect(step.output == "batch\nbatch\n")
    #expect(session.stack.isEmpty)
    #expect(session.nextLocation?.line == 3)
    _ = session.step()
    #expect(session.output == "batch\nbatch\n")
    let last: [Value] = width > 0 ? [.number(6), .number(7)] : [.number(2), .number(1)]
    #expect(session.stack == [.array(last)])
}

@Test func batcherFactoriesRetainIndependentWidthsAcrossSubmissions() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/Batching/batcher-factory.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute("99\n" + source).isEmpty)
    let byTwo: Value = .array([
        .array([.number(1), .number(2)]), .array([.number(3), .number(4)]),
        .array([.number(5), .number(6)]), .array([.number(7)]),
    ])
    let byFive: Value = .array([
        .array([1, 2, 3, 4, 5].map { Value.number(Double($0)) }),
        .array([.number(6), .number(7)]),
    ])
    #expect(interpreter.stack == [.number(99), byTwo, byFive])
    _ = try interpreter.execute("source_array !batch2")
    #expect(interpreter.stack == [.number(99), byTwo, byFive, byTwo])
    let originalSource = Value.array((1...7).map { .number(Double($0)) })
    #expect(interpreter.variables["source_array"] == originalSource)
}

@Test(arguments: [
    "0", "-0", "1.5", "\"2\"", ".null", ".true", "| |<", "100000000000000000000",
])
func invalidNamedWidthsPreserveSourceAndPreventInitialization(value: String) {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    \(value) ->width
    99 | 1 2 3 |< (<width
      1 ->initialized
      "must not print" !print;
      !missing
    )
    """)
    #expect(result.error?.code == .typeError)
    #expect(result.output.isEmpty)
    #expect(interpreter.variables["initialized"] == nil)
    #expect(interpreter.stack == [
        .number(99), .array([.number(1), .number(2), .number(3)]),
    ])
}

@Test func minimumIntegerNamedWidthReversesWithoutOverflow() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("\(Int.min) ->width | 1 2 3 |< (<width |<)>1")
    #expect(interpreter.stack == [.array([.number(3), .number(2), .number(1)])])
}

@Test(arguments: [32, 140])
func namedBatchWidthsPreserveTheLoopNestingLimit(depth: Int) {
    var interpreter = Interpreter()
    let source = "2 ->width\n" + String(repeating: "1 (<width ", count: depth)
        + String(repeating: ")", count: depth)
    let result = interpreter.evaluate(source)
    if depth == 32 { #expect(result.error == nil) }
    else { #expect(result.error?.code == .syntaxError) }
}
