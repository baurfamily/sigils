import Foundation
import Testing
@testable import Sigils

@Test(arguments: ["->original.value", "?->original.value"])
func fieldDestinationsPreserveBindingsAndStack(destination: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Thing<#(value:integer);}
    Thing#(value: 1) ->original
    9
    """)
    let original = try #require(interpreter.variables["original"])
    let result = interpreter.evaluate(destination)
    #expect(result.error?.code == .invalidDestination)
    #expect(interpreter.variables["original"] == original)
    #expect(interpreter.stack == [.number(9)])
}

@Test func collectionStorageCannotRebindStructFields() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Thing<#(value:integer);
      {:change | 1 |>value}
    }
    99 Thing#(value: 3)
    """)
    let result = interpreter.evaluate("!change")
    #expect(result.error?.code == .immutableStructUpdate)
    #expect(interpreter.stack == [.number(99), .boundary, .number(1)])
}

@Test func escapedClosureCannotRebindAMethodField() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Thing<#(value:integer);
      {:writer<0 {<0 9 ->:value }>0 }>1
    }
    Thing#(value: 3) !writer ->writer
    """)
    let result = interpreter.evaluate("!writer")
    #expect(result.error?.code == .immutableStructUpdate)
}

@Test func siblingMethodOptionDefaultsUseTheCurrentReceiver() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Thing<#(value:integer);
      {:inner#(bonus:integer~[.self.value + 1])<0 bonus }>1
      {:outer<0 !!inner }>1
    }
    Thing#(value: 4) !outer
    """)
    #expect(interpreter.stack == [.number(5)])
}

@Test(arguments: ["!!", "!!count"])
func recursiveMethodsRespectDepthLimits(call: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Thing<#(value:integer);
      {:count<1
        ->n
        n
        (? [n > 0] | n 1 - |< (\(call))>1 +)
      }>1
    }

    Thing#(value: 1) ->receiver
    """)
    _ = try interpreter.execute("13 receiver !count")
    #expect(interpreter.stack == [.number(91)])
    let result = interpreter.evaluate("14 receiver !count")
    #expect(result.error?.code == .typeError)
}

@Test func collatzTrailSampleUsesFloorModuloForParity() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/Math/collatz-trail.sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    let output = try interpreter.execute(source)
    #expect(output.split(separator: "\n").first == "27")
    #expect(output.split(separator: "\n").last == "1")
    #expect(output.split(separator: "\n").count == 112)
}

@Test(arguments: [
    ("invoice", """
    Invoice
    Pens x3: 375 cents (office)
    Notebook x1: 525 cents (general)
    Folders x2: 400 cents (office)
    Total: 1300 cents
    Source category: office
    Cast category lookup: office

    """),
    ("service-directory", """
    200 ok
    202 queued
    404 not found
    Equivalent route keys: .true

    """),
    ("route-manifest", """
    Depot / south / 20m
    Library / north / 15m
    Park / west / 8m
    Market / east / 12m
    Visited 4 stops

    """),
])
func recordsAndStructsSamplesProduceDocumentedOutput(name: String, expected: String) throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let source = try String(
        contentsOf: root.appendingPathComponent("Samples/RecordsAndStructs/\(name).sigils"),
        encoding: .utf8
    )
    var interpreter = Interpreter()
    #expect(try interpreter.execute(source) == expected)
    #expect(interpreter.stack.isEmpty)
}

@Test func orderingSystemSampleSupportsEachMenuPath() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let directory = root.appendingPathComponent("Samples/OrderingSystem")
    let source = try String(
        contentsOf: directory.appendingPathComponent("order-system.sigils"),
        encoding: .utf8
    )
    let cases = [
        ("1\nOR\n", """
        Order lookup
        1 - by state
        2 - by destination
        3 - order stats
        enter menu choice: state (for example OR): Matched 2 order(s):
        #1019 | Alan Turing | $8.75 | Portland, OR 97205
        #1031 | Annie Easley | $15.75 | Portland, OR 97214

        """),
        ("2\nSeattle\n", """
        Order lookup
        1 - by state
        2 - by destination
        3 - order stats
        enter menu choice: destination city: Matched 2 order(s):
        #1023 | Hedy Lamarr | $13.25 | Seattle, WA 98109
        #1042 | Ada Lovelace | $18.47 | Seattle, WA 98101

        """),
        ("3\n", """
        Order lookup
        1 - by state
        2 - by destination
        3 - order stats
        enter menu choice: Orders: 8
        Total: $180.86
        Average: $22.6075

        """),
    ]
    for (input, expected) in cases {
        var interpreter = Interpreter()
        interpreter.importRoot = directory
        interpreter.standardInput = input
        #expect(try interpreter.execute(source) == expected)
        #expect(interpreter.stack.isEmpty)
    }
}

@Test func openBoundariesPersistAcrossSubmissionsWithoutBecomingNullData() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 |")
    #expect(interpreter.stack == [.number(99), .boundary])
    #expect(try interpreter.execute("?->peeked ->consumed !print") == "")
    #expect(interpreter.variables["peeked"] == .null)
    #expect(interpreter.variables["consumed"] == .null)
    #expect(interpreter.stack == [.number(99), .boundary])
    _ = try interpreter.execute("peeked 1 |<")
    #expect(interpreter.stack == [.number(99), .array([.null, .number(1)])])
}

@Test func arrayExpansionAtBoundaryPreservesTheMarkerAndPrefix() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 |")
    let result = interpreter.evaluate("<|")
    #expect(result.error?.code == .stackUnderflow)
    #expect(interpreter.stack == [.number(99), .boundary])
}

@Test func copiedBoundedFailurePreservesInputsMarkerOutputAndOuterWrites() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    0 ->changed
    {:fail?<|
      1 ->:changed
      "before" !print
      ->last
      +
    }>1
    99 | 10 20
    """)
    let result = interpreter.evaluate("|!fail")
    #expect(result.error?.code == .stackUnderflow)
    #expect(result.output == "before\n")
    #expect(interpreter.variables["changed"] == .number(1))
    #expect(interpreter.stack == [.number(99), .boundary, .number(10), .number(20)])
    _ = try interpreter.execute("|<")
    #expect(interpreter.stack == [.number(99), .array([.number(10), .number(20)])])
}

@Test func collectionDestinationsUseExistingLexicalStorageRules() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:collect<0
      | 1 2 |>:parentItems
      | 3 4 |>::rootItems
    }>0
    !collect parentItems rootItems
    """)
    #expect(interpreter.stack == [
        .array([.number(1), .number(2)]), .array([.number(3), .number(4)])
    ])
}

@Test(arguments: ["|>", "|> items", "|>1"])
func invalidCollectionDestinationsPreserveTheEntireSegment(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 2")
    let before = interpreter.stack
    #expect(interpreter.evaluate(code).error != nil)
    #expect(interpreter.stack == before)
}

@Test(arguments: ["@1", "?@1", "->@1", "->?@2", "@-1"])
func indexedMarkerManipulationIsExplicitlyUnsupported(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1")
    let before = interpreter.stack
    #expect(interpreter.evaluate(code).error?.code == .typeError)
    #expect(interpreter.stack == before)
}

@Test func indexedOperationsWithinASegmentKeepExistingStackIndices() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 2 @1 |<")
    #expect(interpreter.stack == [.number(99), .array([.number(2), .number(1)])])
}

@Test(arguments: ["{:take<2 }>2 !take", "{:take?<2 }>2 !take"])
func fixedInputCountsCannotTransferMarkers(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1")
    let before = interpreter.stack
    #expect(interpreter.evaluate(code).error?.code == .stackUnderflow)
    #expect(interpreter.stack == before)
}

@Test func privateReturnCountsCannotReturnStructuralMarkers() {
    var interpreter = Interpreter()
    #expect(interpreter.evaluate("!{<0 | }>1").error?.code == .stackUnderflow)
    #expect(interpreter.stack.isEmpty)
}

@Test(arguments: ["!print", "items ==", "items <>", "[items]", "1 +"])
func unsupportedArrayOperationsDoNotConsumeValues(code: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("| 1 |>items items")
    let result = interpreter.evaluate(code)
    #expect(result.error?.code == .typeError)
    let expected: [Value] = code == "items ==" || code == "items <>"
        ? [.array([.number(1)]), .array([.number(1)])]
        : code == "1 +" ? [.array([.number(1)]), .number(1)] : [.array([.number(1)])]
    #expect(interpreter.stack == expected)
}

@Test func boundedFactoriesPreserveConditionalCallableProvenance() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 | 10
    !(? .true |!{<|
      ->captured
      { captured }
    }>1)
    """)
    #expect(interpreter.stack == [.number(99), .number(10)])
}

@Test(arguments: [false, true])
func nestedArraysRetainClosureEnvironments(inRootBinding: Bool) {
    var context = FunctionContext()
    let parent = context.makeScope(bindings: ["x": .number(10)], parent: 0)
    let unused = context.makeScope(bindings: [:], parent: 0)
    let function = FunctionValue(
        identity: UUID(), name: nil, isFenceConstructor: false, exported: false,
        inputs: .fixed(0), copiesInputs: false,
        outputs: .fixed(1), options: nil, optionsPrepared: false, callback: nil,
        body: FunctionBody(characters: [], locations: []),
        captured: [:], parentScope: parent
    )
    let nested: Value = .array([.array([.function(function)])])
    if inRootBinding { context.scopes[0]?.bindings["items"] = nested }
    context.collect(stack: inRootBinding ? [] : [nested])
    #expect(context.scopes[parent]?.bindings["x"] == .number(10))
    #expect(context.scopes[unused] == nil)
    context.scopes[0]?.bindings.removeValue(forKey: "items")
    context.collect(stack: [])
    #expect(context.scopes[parent] == nil)
}

@Test(arguments: [false, true])
func recordKeysAndValuesRetainClosureEnvironments(inKey: Bool) {
    var context = FunctionContext()
    let parent = context.makeScope(bindings: ["x": .number(10)], parent: 0)
    let unused = context.makeScope(bindings: [:], parent: 0)
    let function = FunctionValue(
        identity: UUID(), name: nil, isFenceConstructor: false, exported: false,
        inputs: .fixed(0), copiesInputs: false,
        outputs: .fixed(1), options: nil, optionsPrepared: false, callback: nil,
        body: FunctionBody(characters: [], locations: []),
        captured: [:], parentScope: parent
    )
    let callable = Value.function(function)
    let record = inKey
        ? RecordValue([.tuple([callable]): .null])
        : RecordValue([.string("callback"): .array([callable])])
    context.collect(stack: [.record(record)])
    #expect(context.scopes[parent]?.bindings["x"] == .number(10))
    #expect(context.scopes[unused] == nil)
    context.collect(stack: [])
    #expect(context.scopes[parent] == nil)
}

@Test func recordSelectorsSupportChainedFieldAccessAndNonIntegerKeys() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    #("child": #(value: 7), 1.5: "fraction", .true: "boolean", .null: "null") ->record
    "child" ->key
    record^@key.value
    record^@1.5
    record^@.true
    record^@.null
    """)
    #expect(interpreter.stack == [.number(7), .string("fraction"), .string("boolean"), .string("null")])
}

@Test func recordConstructionAndAccessPreserveStateOnFailure() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 #(name: \"Ada\")")
    let before = interpreter.stack
    #expect(interpreter.evaluate("^@missing").error?.code == .undefinedVariable)
    #expect(interpreter.stack == before)
    #expect(interpreter.evaluate("#(one: 1, \"one\": 2)").error?.code == .syntaxError)
    #expect(interpreter.stack == before)

    var dot = Interpreter()
    #expect(dot.evaluate("99 #(name: \"Ada\").missing").error?.code == .undefinedField)
    #expect(dot.stack == before)
}

@Test func recordsInExpressionsHonorShortCircuitAndNestedFieldAccess() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    #(nested: #(value: 7)) ->record
    [record.nested.value == 7]
    [.false && #(value: missing).value]
    """)
    #expect(interpreter.stack == [.boolean(true), .boolean(false)])
}

@Test func recordValuesHashIndependentlyOfFieldOrder() {
    let left = Value.record(RecordValue([
        .string("x"): .array([.number(1), .number(2)]),
        .string("y"): .number(3),
    ]))
    let right = Value.record(RecordValue([
        .string("y"): .number(3),
        .string("x"): .array([.number(1), .number(2)]),
    ]))
    #expect(left == right)
    #expect(Set([left, right]).count == 1)
}

@Test func structInstancesKeepTheirMethodEnvironmentAcrossSubmissions() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:make<0
      "captured" ->message
      {#Thing<#(name:string);
        {:show message !print name !print}
      }
      Thing#(name: "value")
    }>1
    !make ->item
    """)
    #expect(try interpreter.execute("item !show") == "captured\nvalue\n")
}

@Test func structMethodsRetainExtraFieldsWithoutShadowingCapturedBindings() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    "outer" ->color
    {#Animal<#(sound:string);
      {:show color !print .self^@"color" !print}
    }
    #(sound: "Bark", color: "brown") !show
    """)
    #expect(output == "outer\nbrown\n")
}

@Test func existingStructMethodCallsDoNotRepeatTheSeed() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    {#Animal<#(sound:string)
      "seed" !print
    ;
      {:speak sound !print}
    }
    Animal#(sound: "Bark") ->animal
    animal !speak animal !speak
    """)
    #expect(output == "seed\nBark\nBark\n")
}

@Test func methodFieldWritesFailWithoutChangingStructBindings() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Animal<#(value:integer);
      {:change 42 ->value}
    }
    Animal#(value: 1) ->original
    original ->alias
    """)
    let original = try #require(interpreter.variables["original"])
    let result = interpreter.evaluate("original !change")
    #expect(result.error?.code == .immutableStructUpdate)
    #expect(interpreter.variables["original"] == original)
    #expect(interpreter.variables["alias"] == original)
}

@Test func methodContextSurvivesLoopsInterpolationAndFallbacks() throws {
    var interpreter = Interpreter()
    let output = try interpreter.execute("""
    {#Thing<#(value:integer);
      {:get<0 value }>1
      {:show
        | 1 |< (.self.value !print)
        "{{.self.value}}" !print
        .null ~!!get !print
      }
    }
    Thing#(value: 7) !show
    """)
    #expect(output == "7\n7\n7\n")
}

@Test func structValuesHashByTypeAndFields() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Animal<#(sound:string); }
    Animal#(sound: "Bark")
    #(sound: "Bark") !Animal
    """)
    #expect(interpreter.stack.count == 2)
    #expect(interpreter.stack[0] == interpreter.stack[1])
    #expect(Set(interpreter.stack).count == 1)
}

@Test func structDefaultsAreEvaluatedOnlyWhenNeeded() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Animal<#(sound:string~"{{missing}}"); }
    Animal#(sound: "Bark")
    """)
    #expect(interpreter.stack.count == 1)
    #expect(interpreter.evaluate("Animal#()").error?.code == .undefinedVariable)
}

@Test func structOptionalKeysUsePrefixTilde() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Animal<#(name:string, ~legs:integer)
      legs~4 ->legs
    ;}
    Animal#(name: "Milo").legs
    """)
    #expect(interpreter.stack == [.number(4)])
}

@Test func cardinalitySupportsSegmentsBindingsTypesAndGraphemes() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 | 10 20 30 #
    | 5 6 |>items
    #items
    #"Aé👋"
    {#Pet<#(name:string, ~age:integer)
      age~0 ->age
    ;}
    Pet#(name: "Milo") ->pet
    #pet #Pet
    """)
    #expect(interpreter.stack == [
        .number(99), .boundary, .number(10), .number(20), .number(30),
        .number(3), .number(2), .number(3), .number(2), .number(2),
    ])
}

@Test func invalidStructOptionalSyntaxIsRejected() {
    var interpreter = Interpreter()
    let invalidContracts = [
        "{#Animal<#(legs:integer~)}",
        "{#Article<#(category:~string~\"general\")}",
        "{#Article<#(~category:~string~\"general\")}",
    ]
    for source in invalidContracts {
        #expect(interpreter.evaluate(source).error?.code == .syntaxError)
    }
}

@Test func optionalMethodOptionsWithoutDefaultsRequireInitialization() {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {#Stats<#(score:integer);
      {:passes#(~threshold:integer)<0 [score >= threshold] }>1
    }
    Stats#(score: 80) !passes
    """)
    #expect(result.error?.code == .initializationError)
}

@Test func structConstructionWorksInRecordExpressionsAndShortCircuits() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {#Animal<#(sound:string); }
    #(pet: Animal#(sound: "Bark")).pet.sound
    [.false && Animal#(sound: missing).sound]
    """)
    #expect(interpreter.stack == [.string("Bark"), .boolean(false)])
}

@Test func recordLiteralsRemainSeparateAfterNonStructBindings() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("\"value\" ->name name#(key: 1)")
    #expect(interpreter.stack == [
        .string("value"), .record(RecordValue([.string("key"): .number(1)])),
    ])
}

@Test func collectionAndBoundedCallSteppingMatchesOrdinaryExecution() throws {
    let source = """
    {:sum?<| + }>1
    99 | 10 20 |!sum |< ->items
    items
    """
    var interpreter = Interpreter()
    let output = try interpreter.execute(source)
    var session = ExecutionSession(source: source)
    while !session.isFinished { _ = session.step() }
    #expect(session.error == nil)
    #expect(session.stack == interpreter.stack)
    #expect(session.variables["items"] == interpreter.variables["items"])
    #expect(session.output == output)
}

@Test(arguments: ["<3", "?<3", "<\(Int.max)"])
func multiSegmentInputShortfallPreservesEverySourceBeforeEnteringTheBody(inputs: String) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 2")
    let before = interpreter.stack
    let result = interpreter.evaluate("|!{\(inputs) \"entered\" !print }>0")
    #expect(result.error?.code == .stackUnderflow)
    #expect(result.output.isEmpty)
    #expect(interpreter.stack == before)
}

@Test(arguments: [false, true])
func multiSegmentBodyFailureRespectsInputOwnership(copied: Bool) throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("777 | 99 | 1 2")
    let before = interpreter.stack
    let inputs = copied ? "?<2" : "<2"
    let result = interpreter.evaluate("|!{\(inputs) \"before\" !print ->last ->first !missing }>2")
    #expect(result.error?.code == .unknownFunction)
    #expect(result.output == "before\n")
    #expect(interpreter.stack == (copied ? before : [.number(777)]))
}

@Test func copiedMultiSegmentCollectionReturnsSeparateTheirResultBoundary() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 2 |!{?<2 }>|")
    #expect(interpreter.stack == [
        .number(99), .boundary, .number(1), .number(2), .boundary,
        .array([.number(99)]), .array([.number(1), .number(2)])
    ])
}

@Test func zeroCountMarkedCallsDoNotConsumeOrPackageASegment() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("99 | 1 |!{<0 7 }>1")
    #expect(interpreter.stack == [.number(99), .boundary, .number(1), .number(7)])
}

@Test func multiSegmentFactoriesPreserveConditionalInvocationProvenance() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    99 | 1 2
    !(? .true |!{<2
      ->top ->bottom
      { bottom top }
    }>1)
    """)
    #expect(interpreter.stack == [.array([.number(99)]), .array([.number(1), .number(2)])])
}

@Test func unpackedNestedArrayClosuresRetainStateAcrossSubmissionsAndInterpreterCopies() throws {
    var original = Interpreter()
    _ = try original.execute("""
    {:factory<0
      10 ->count
      | {<0 :count 1 + ->:count :count }>1 |<
    }>|
    !factory ->stored
    """)
    let tick = "stored !{<| ->inner inner !{<| ->next !next }>1 }>1"
    var copy = original
    _ = try original.execute(tick + " " + tick)
    _ = try copy.execute(tick)
    #expect(original.stack == [.number(11), .number(12)])
    #expect(copy.stack == [.number(11)])
}

@Test func markedScopedCallsUseTheSameCollectionInputAndReturnRules() throws {
    var interpreter = Interpreter()
    _ = try interpreter.execute("""
    {:identity<| }>|
    {:driver<0
      99 | 1 2 |!:identity |<
    }>2
    !driver
    """)
    #expect(interpreter.stack == [.number(99), .array([.number(1), .number(2)])])
}
