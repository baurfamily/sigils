import Foundation
import Testing
import Sigils
import SigilsSpecRunner

@Test func independentDocumentsAndEmptyTrailingDocument() throws {
    let report = try SpecRunner.evaluate(yaml: """
    ---
    name: first
    code: 1 4 +
    output:
    stack: [5]
    ---
    name: second
    code: '"hello" !print'
    output: hello
    stack:
    ---
    """)
    #expect(report.passed == 2)
    #expect(report.failed == 0)
    #expect(report.cases.map(\.name) == ["first", "second"])
    #expect(report.cases.map(\.document) == [1, 2])
    #expect(report.cases.allSatisfy { $0.status == .passed })
}

@Test func stackComparisonPreservesTypesAndOrder() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: wrong stack
    code: '1 "2"'
    output:
    stack: ["1", 2]
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("stack expected"))
}

@Test func blockOutputIsExact() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: missing newline
    code: '"hello" !print'
    output: |-
      hello
    stack: []
    """)
    #expect(report.failed == 1)
}

@Test func failedCasesExposeStructuredComparisons() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: visible differences
    code: '"actual" !print 2'
    output: expected
    stack: [1]
    """)
    let result = try #require(report.cases.first)
    #expect(result.status == .failed)
    #expect(result.comparisons.contains {
        $0.title == "Output" && $0.expected == "expected"
            && $0.received == "actual\n"
    })
    #expect(result.comparisons.contains {
        $0.title == "Stack" && $0.expected == "[1]" && $0.received == "[2]"
    })
}

@Test func failedCasesNormalizeFixtureErrorPaths() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: stable error source
    files:
      broken.rune: |
        {:run missing}>0
    code: |
      &broken
      !broken:run
    output:
    stack: []
    """)
    let received = try #require(
        report.cases.first?.comparisons.first(where: { $0.title == "Error" })?.received
    )
    #expect(received.hasPrefix("broken.rune:"))
    #expect(!received.contains("sigils-spec-"))
}

@Test func nullStackEntryIsDistinctFromAnEmptyStack() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: null result
    code: 1 0 /
    output:
    stack: [null]
    ---
    name: consumed null
    code: 1 0 / !print
    output:
    stack:
    """)
    #expect(report.passed == 2)
    #expect(report.failed == 0)
}

@Test(arguments: ["stack: [{invalid: 1}]", "stack: []\nfuture: ignored"])
func invalidSchemaFails(fields: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid schema
    code: ""
    output:
    \(fields)
    """)
    #expect(report.failed == 1)
}

@Test func booleanStackExpectationsAndNameLookupErrorsAreSupported() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: boolean values
    code: .true .false .null "true"
    output:
    stack: [true, false, null, "true"]
    ---
    name: unknown dot name
    code: .missing
    error: name-lookup-error
    stack: []
    ---
    name: boolean is not a string
    code: .true
    output:
    stack: ["true"]
    """)
    #expect(report.passed == 2)
    #expect(report.failed == 1)
    #expect(report.results.last?.contains("stack expected") == true)
}

@Test func nestedArrayExpectationsPreserveShapeAndScalarTypes() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: nested heterogeneous arrays
    code: '| 1 | "two" .null .true |< |<'
    output:
    stack: [[1, ["two", null, true]]]
    ---
    name: array is not a scalar
    code: '| 1 |<'
    output:
    stack: [1]
    """)
    #expect(report.passed == 1)
    #expect(report.failed == 1)
    #expect(report.results.last?.contains("stack expected") == true)
}

@Test func tupleExpectationsPreserveShapeAndTupleIdentity() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: nested tuple
    code: '1'
    output:
    stack: [{tuple: [1, {tuple: ["two", null, true]}]}]
    ---
    name: tuple is not an array
    code: '| 1 |<'
    output:
    stack: [{tuple: [1]}]
    """)
    #expect(report.failed == 2)
    #expect(report.results.allSatisfy { $0.contains("stack expected") })
}

@Test func recordExpectationsMatchNestedValuesAndCompositeKeys() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: nested records and composite keys
    code: |
      #(#(y: 2, x: 1): ((#(name: "Ada")), .true),
        (1, 2): "point", .null: "null key")
    output:
    stack:
      - record:
          ? {record: {x: 1, y: 2}}
          : {tuple: [{tuple: [{record: {name: "Ada"}}]}, true]}
          ? {tuple: [1, 2]}
          : "point"
          null: "null key"
    ---
    name: mismatching record
    code: '#(value: 1)'
    output:
    stack: [{record: {value: 2}}]
    """)
    #expect(report.passed == 1)
    #expect(report.failed == 1)
    #expect(report.results.last?.contains("stack expected") == true)
}

@Test func structExpectationsAreDecodedButDoNotMatchRecords() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: struct is not a record
    confidence: low
    code: '#(sound: "Bark")'
    output:
    stack: [{"struct:Mammal": {sound: "Bark"}}]
    ---
    name: nested struct expectation
    confidence: low
    code: '| 1 |<'
    output:
    stack: [[{"struct:Mammal": {sound: "Bark"}}]]
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 2)
    #expect(report.results.allSatisfy { $0.contains("stack expected") })
}

@Test func fileHandleExpectationsAreDecodedForFutureOpaqueValues() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: file handle expectation
    confidence: low
    code: '1'
    output:
    stack:
      - file-handle:
          location: file://input.txt
          mode: read
          closed: false
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.results[0].contains("stack expected"))
}

@Test func enumExpectationsAreDecodedForFutureLanguageValues() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: enum expectation
    confidence: low
    code: '1'
    output:
    stack:
      - "enum:RequestMethod": get
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.results[0].contains("stack expected [RequestMethod.get]"))
}

@Test func symbolExpectationsAreDecodedForFutureLanguageValues() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: untyped symbol expectation
    confidence: low
    code: '1'
    output:
    stack:
      - symbol: get
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.results[0].contains("stack expected [.get]"))
}

@Test(arguments: [
    "stack: [{\"enum:\": get}]",
    "stack: [{\"enum:RequestMethod\": \"\"}]",
    "stack: [{\"enum:RequestMethod\": 1}]",
])
func invalidEnumExpectationsRemainBlocking(fields: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid enum expectation
    confidence: low
    code: ""
    output:
    \(fields)
    """)
    #expect(report.failed == 1)
    #expect(report.lowFailed == 0)
}

@Test(arguments: [
    "stack: [{symbol: \"\"}]",
    "stack: [{symbol: 1}]",
])
func invalidSymbolExpectationsRemainBlocking(fields: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid symbol expectation
    confidence: low
    code: ""
    output:
    \(fields)
    """)
    #expect(report.failed == 1)
    #expect(report.lowFailed == 0)
}

@Test func requestExpectationsAcceptEnumMethods() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: request enum method
    confidence: low
    code: '1'
    output:
    stack:
      - request:
          url: "https://example.com"
          method: {"enum:RequestMethod": "post"}
          headers: {record: {}}
          body: ""
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.results[0].contains("RequestMethod.post"))
}

@Test func standardStreamSpecFieldsAreDecodedWithoutBlocking() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: future standard stream
    confidence: low
    stdin: input
    stderr: warning
    code: '1'
    output:
    stack:
      - stdio-handle: in
    """)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.results[0].contains("stderr expected"))
}

@Test func structExpectationsMatchNameAndNestedFields() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: typed instance in an array
    code: |
      {#Mammal<#(sound:string); }
      | Mammal#(sound: "Bark") |<
    output:
    stack: [[{"struct:Mammal": {sound: "Bark"}}]]
    ---
    name: wrong type name
    code: |
      {#Mammal<#(sound:string); }
      Mammal#(sound: "Bark")
    output:
    stack: [{"struct:Dog": {sound: "Bark"}}]
    ---
    name: wrong fields
    code: |
      {#Mammal<#(sound:string); }
      Mammal#(sound: "Bark")
    output:
    stack: [{"struct:Mammal": {sound: "Meow"}}]
    """)
    #expect(report.passed == 1)
    #expect(report.failed == 2)
    #expect(report.results.dropFirst().allSatisfy { $0.contains("stack expected") })
}

@Test(arguments: [
    "stack: [{\"struct:\": {}}]",
    "stack: [{\"struct:Mammal\": []}]",
    "stack: [{\"struct:Mammal\": {1: first, 1.0: second}}]",
    """
    stack:
      - record:
          ? {"struct:Point": {x: 1, y: 2}}
          : first
          ? {"struct:Point": {y: 2, x: 1}}
          : second
    """,
])
func invalidStructExpectationsRemainBlocking(fields: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid struct expectation
    confidence: low
    code: ""
    output:
    \(fields)
    """)
    #expect(report.failed == 1)
    #expect(report.lowFailed == 0)
}

@Test(arguments: [
    "stack: [{record: []}]",
    "stack: [{record: {1: first, 1.0: second}}]",
    """
    stack:
      - record:
          ? {record: {x: 1, y: 2}}
          : first
          ? {record: {y: 2, x: 1}}
          : second
    """,
])
func invalidRecordExpectationsRemainBlocking(fields: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid record expectation
    confidence: low
    code: ""
    output:
    \(fields)
    """)
    #expect(report.failed == 1)
    #expect(report.lowFailed == 0)
}

@Test(arguments: [
    "name: duplicate\ncode: \"\"\noutput:\nstack: []\nstack: [1]",
    "name: valid\ncode: \"\"\noutput:\nstack: []\n---\nstack: [",
])
func invalidYAMLCannotSilentlyPass(yaml: String) {
    #expect(throws: (any Error).self) {
        try SpecRunner.evaluate(yaml: yaml)
    }
}

@MainActor @Test func repositorySpecs() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let report = try SpecRunner.run(paths: [
        root.appendingPathComponent("Spec/TestCases").path,
        root.appendingPathComponent("Sources/Sigils/Resources/Grimoire").path,
    ])
    #expect(report.failed == 0, "\(report.results)")
    #expect(report.passed > 0)
}

@Test func specCaseCanUseNeighboringProjectFiles() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("project-spec-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try "{:double<1 2 * }>1".write(
        to: root.appendingPathComponent("mathy.rune"), atomically: true, encoding: .utf8
    )
    let spec = root.appendingPathComponent("project.spec.yml")
    try """
    name: imports the neighboring rune
    project: true
    code: |
      &mathy
      21 !mathy:double
    output:
    stack: [42]
    """.write(to: spec, atomically: true, encoding: .utf8)

    let report = try SpecRunner.run(paths: [spec.path])

    #expect(report.passed == 1, "\(report.results)")
    #expect(report.failed == 0, "\(report.results)")
}

@Test func projectSpecCanInvokeTheDefaultEntryPoint() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("project-invoke-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try """
    &:console
    "" !console:prompt !print
    """.write(
        to: root.appendingPathComponent("invoke.sigils"),
        atomically: true, encoding: .utf8
    )
    let spec = root.appendingPathComponent("main.spec.yml")
    try """
    name: invokes the project entry point
    invoke: true
    stdin:
      - "hello"
    output_matches:
      - "^hello\\n$"
    stack: []
    """.write(to: spec, atomically: true, encoding: .utf8)

    let report = try SpecRunner.run(paths: [spec.path])

    #expect(report.passed == 1, "\(report.results)")
    #expect(report.failed == 0, "\(report.results)")
}

@Test func projectSpecCanInvokeAPathWithRawOrArrayInput() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("project-entrypoint-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("app", isDirectory: true)
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    try """
    &:console
    "" !console:prompt
    "" !console:prompt
    ->second ->first
    first !print
    second !print
    """.write(
        to: app.appendingPathComponent("main.sigils"),
        atomically: true, encoding: .utf8
    )
    let spec = root.appendingPathComponent("main.spec.yml")
    try """
    name: array stdin receives line breaks
    invoke: app/main.sigils
    stdin: ["first", "second"]
    output_matches: "first\\\\nsecond\\\\n"
    stack: []
    ---
    name: raw stdin preserves its exact text
    invoke: app/main.sigils
    stdin: |
      first
      second
    output: "first\\nsecond"
    stack: []
    """.write(to: spec, atomically: true, encoding: .utf8)

    let report = try SpecRunner.run(paths: [spec.path])

    #expect(report.passed == 2, "\(report.results)")
    #expect(report.failed == 0, "\(report.results)")
}

@Test func outputMatchesAndOutputCanBeCombined() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: exact and regex output checks
    code: '"hello" !print 7'
    output: hello
    output_matches:
      - "^hello"
      - "hello$"
    stack: [7]
    """)

    #expect(report.passed == 1, "\(report.results)")
    #expect(report.cases.first?.name == "exact and regex output checks")
}

@Test func projectInvocationRejectsConflictingCodeAndInvalidRegex() throws {
    for yaml in [
        """
        name: invoke and code conflict
        invoke: true
        code: "1"
        output:
        """,
        """
        name: invalid regex
        code: "1"
        output:
        output_matches: ["[", "valid"]
        """,
    ] {
        let report = try SpecRunner.evaluate(yaml: yaml)
        #expect(report.failed == 1)
    }
}

@Test func specExecutionHasAnExplicitTimeout() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("project-timeout-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try """
    (* ?[.true])
    """.write(
        to: root.appendingPathComponent("invoke.sigils"),
        atomically: true, encoding: .utf8
    )
    let spec = root.appendingPathComponent("timeout.spec.yml")
    try """
    name: times out an unbounded project
    invoke: true
    timeout: 0.05
    output:
    stack: []
    """.write(to: spec, atomically: true, encoding: .utf8)

    let started = Date()
    let report = try SpecRunner.run(paths: [spec.path])

    #expect(report.failed == 1, "\(report.results)")
    #expect(report.results.first?.contains("timed out after 0.05 seconds") == true)
    #expect(Date().timeIntervalSince(started) < 2)
}

@Test func specTimeoutCoversPendingAsyncObservers() throws {
    let started = Date()
    let report = try SpecRunner.evaluate(yaml: """
    name: times out pending async observers
    timeout: 0.05
    code: |
      &:http
      !http:server:listen#(host: "127.0.0.1", port: 0)%{<1
        ->request
        #(status: 204)
      }>1
    output:
    stack: []
    """)

    #expect(report.failed == 1, "\(report.results)")
    #expect(report.results.first?.contains("timed out after 0.05 seconds") == true)
    #expect(Date().timeIntervalSince(started) < 2)
}

@Test(arguments: ["low", "medium", "high"])
func confidenceControlsExecution(confidence: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: matching case
    confidence: \(confidence)
    code: 1 2 +
    output:
    stack: [3]
    ---
    name: mismatching case
    confidence: \(confidence)
    code: 1 2 +
    output:
    stack: [4]
    """)
    if confidence == "low" {
        #expect(report.passed == 0)
        #expect(report.failed == 0)
        #expect(report.lowPassed == 1)
        #expect(report.lowFailed == 1)
        #expect(report.results.allSatisfy { $0.contains("[low confidence; non-blocking]") })
    } else {
        #expect(report.passed == 1)
        #expect(report.failed == 1)
        #expect(report.lowPassed == 0)
        #expect(report.lowFailed == 0)
        #expect(report.results[1].contains("stack expected"))
    }
}

@Test(arguments: ["unknown", "High", "null", "1", "[high]"])
func invalidConfidenceMetadataFails(confidence: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid confidence
    confidence: \(confidence)
    code: ""
    output:
    stack: []
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("confidence must be low, medium, or high"))
}

@Test func errorAssertionsCheckCategoryAndOptionalPrefixState() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: expected failure with state
    code: |
      8 ->x
      5 -> x
    error: missing-attached-destination
    output:
    stack: [5]
    ---
    name: expected failure
    code: missing
    error: undefined-variable
    ---
    name: wrong error
    code: missing
    error: stack-underflow
    ---
    name: absent error
    code: 5
    error: stack-underflow
    ---
    name: unexpected error
    code: missing
    output:
    stack: []
    """)
    #expect(report.passed == 2)
    #expect(report.failed == 3)
}

@Test(arguments: ["null", "1", "bad--identity", "[undefined-variable]"])
func invalidErrorCategoriesFail(error: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid error
    code: missing
    error: \(error)
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("error must be an identity string or detailed mapping"))
}

@Test func detailedErrorAssertionsCheckMessageAndContext() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: detailed error
    code: |
      !$argument-error#(message: "invalid count", count: -1)
    error:
      type: argument-error
      message: invalid count
      context:
        count: -1
    ---
    name: wrong detailed error
    code: |
      !$argument-error#(message: "invalid count", count: -1)
    error:
      type: argument-error
      message: wrong
      context:
        count: 0
    """)
    #expect(report.passed == 1)
    #expect(report.failed == 1)
    #expect(report.results[1].contains("error message expected"))
    #expect(report.results[1].contains("error context expected"))
}

@Test func customErrorIdentityIsAccepted() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: custom error
    code: missing
    error: order-lookup-failure
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("error expected order-lookup-failure, got"))
}

@Test func errorAssertionsStillCheckOutputAndStack() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: wrong state
    code: '"before" !print 5 -> x'
    error: missing-attached-destination
    output: wrong
    stack: [9]
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("output expected"))
    #expect(report.results[0].contains("stack expected"))
}

@Test func lowConfidenceFailureIsReportedWithoutFailingTheSuite() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: future syntax
    confidence: low
    code: "not-implemented"
    output: future output
    stack: [99]
    """)
    #expect(report.passed == 0)
    #expect(report.failed == 0)
    #expect(report.lowFailed == 1)
    #expect(report.lowPassed == 0)
    #expect(report.results[0].contains("undefined-variable"))
}

@Test func lowConfidenceStillRequiresValidCaseSchema() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: malformed draft
    confidence: low
    code: ""
    output:
    stack: []
    unexpected: typo
    """)
    #expect(report.failed == 1)
    #expect(report.lowFailed == 0)
}

@Test func lowConfidenceResultsAggregateAcrossFiles() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-confidence-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer {
        do { try FileManager.default.removeItem(at: directory) }
        catch { Issue.record("Failed to remove test directory: \(error)") }
    }
    let yaml = """
    name: deferred case
    confidence: low
    code: unknown
    output:
    stack: []
    ---
    name: successful provisional case
    confidence: low
    code: 1 2 +
    output:
    stack: [3]
    """
    for name in ["first.yml", "second.yaml"] {
        try yaml.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    let report = try SpecRunner.run(paths: [directory.path])
    #expect(report.passed == 0)
    #expect(report.failed == 0)
    #expect(report.lowPassed == 2)
    #expect(report.lowFailed == 2)
}

@Test(arguments: [
    "invalid-stack-index", "stack-index-out-of-bounds", "mixed-stack-operand-styles",
    "argument-error", "initialization-error", "parse-error",
    "immutable-struct-update",
])
func proposedErrorCategoriesAreRecognized(error: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: proposed error
    confidence: medium
    code: missing
    error: \(error)
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("error expected \(error), got"))
}

@Test func fixtureFilesMaterializeAndAreCleanedUp() throws {
    let marker = "sigils-spec-fixture-test-\(UUID().uuidString)"
    let report = try SpecRunner.evaluate(yaml: """
    name: fixtures accompany a case
    code: 1 4 +
    output:
    stack: [5]
    files:
      \(marker).rune: |
        {:double<1 2 * }>1
      lib/inner.rune: |
        {:triple<1 3 * }>1
    """)
    #expect(report.passed == 1)
    #expect(report.failed == 0)
    let temp = FileManager.default.temporaryDirectory
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: temp.path)
        .filter { $0.hasPrefix("sigils-spec-") }
        .filter {
            let contents = try? FileManager.default
                .contentsOfDirectory(atPath: temp.appendingPathComponent($0).path)
            return contents?.contains("\(marker).rune") == true
        }
    #expect(leftovers.isEmpty)
}

@Test(arguments: [
    "/etc/evil.rune: nope",
    "../escape.rune: nope",
    "lib/./inner.rune: nope",
    "lib//inner.rune: nope",
])
func fixturePathsMustBeRelativeAndContained(entry: String) throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: invalid fixture path
    code: "1"
    output:
    stack: [1]
    files:
      \(entry)
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("files paths must be relative"))
}

@Test func fixtureEntriesMustBeSourceText() throws {
    let report = try SpecRunner.evaluate(yaml: """
    name: non string fixture
    code: "1"
    output:
    stack: [1]
    files:
      mathy.rune: [1, 2]
    """)
    #expect(report.failed == 1)
    #expect(report.results[0].contains("files entries must be source text"))
}

@Test func runeMetadataAcceptsStringAndArrayUsage() throws {
    let (single, hasSingle) = try RuneCatalog.metadata(in: """
    ---
    author: Example
    description: A sample rune
    usage: "10 !sample:value"
    ---
    {:value<1 }>1
    """)
    #expect(hasSingle)
    #expect(single == RuneMetadata(
        author: "Example",
        description: "A sample rune",
        usage: ["10 !sample:value"]
    ))

    let (many, hasMany) = try RuneCatalog.metadata(in: """
    \u{FEFF}---
    usage:
      - "1 !sample:value"
      - "2 !sample:value"
    ---
    """)
    #expect(hasMany)
    #expect(many.usage == ["1 !sample:value", "2 !sample:value"])
}

@Test func commentsPreserveSourceLocations() throws {
    var interpreter = Interpreter()
    let first = interpreter.evaluate("""
    1 // one line
    /* another
       line */
    missing
    """)
    #expect(first.error?.code == .undefinedVariable)
    #expect(first.error?.line == 4)
    #expect(first.error?.column == 1)
}

@Test func BOMFrontmatterRunsLikeACommentedRuneHeader() throws {
    var interpreter = Interpreter()
    interpreter.allowsFrontmatter = true
    let execution = interpreter.evaluate("""
    \u{FEFF}---
    description: BOM example
    ---
    3 4 +
    """)
    #expect(execution.error == nil)
    #expect(interpreter.stack == [.number(7)])
}

@Test func runeCatalogDiscoversNestedRunesWithoutExecutingThem() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-catalog-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(
        at: root.appendingPathComponent("nested"), withIntermediateDirectories: true
    )
    try """
    ---
    description: Nested sample
    ---
    "would be output" !print
    """.write(
        to: root.appendingPathComponent("nested/sample.rune"),
        atomically: true, encoding: .utf8
    )
    try "not metadata\n{:value 1 }>1".write(
        to: root.appendingPathComponent("plain.rune"),
        atomically: true, encoding: .utf8
    )

    let discovered = try RuneCatalog.discover(at: [root])
    #expect(Set(discovered.map(\.url.lastPathComponent)) == ["plain.rune", "sample.rune"])
    #expect(discovered.first { $0.url.lastPathComponent == "plain.rune" }?
        .hasFrontmatter == false)
    #expect(discovered.first { $0.url.lastPathComponent == "sample.rune" }?
        .metadata.description == "Nested sample")
}

@Test func specRunnerMapsRunePathsToSiblingSpecsAndDeduplicatesThem() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-rune-spec-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let rune = root.appendingPathComponent("sample.rune")
    let spec = root.appendingPathComponent("sample.spec.yml")
    try "{:value<0 1 }>1".write(to: rune, atomically: true, encoding: .utf8)
    try """
    name: sample
    code: "1"
    output:
    stack: [1]
    """.write(to: spec, atomically: true, encoding: .utf8)

    let report = try SpecRunner.run(paths: [rune.path, spec.path])
    #expect(report.passed == 1)
    #expect(report.failed == 0)
}

@Test func specRunnerDiscoversLibrarySpecFilesRecursively() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-library-specs-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let nested = root.appendingPathComponent("nested", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try """
    name: nested sample
    code: "2"
    output:
    stack: [2]
    """.write(to: nested.appendingPathComponent("nested.spec.yml"),
               atomically: true, encoding: .utf8)

    let report = try SpecRunner.run(paths: [root.path])
    #expect(report.passed == 1)
    #expect(report.failed == 0)
}

@Test func specRunnerNamesMissingSiblingForRunePath() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-missing-spec-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let rune = root.appendingPathComponent("sample.rune")
    try "{:value<0 1 }>1".write(to: rune, atomically: true, encoding: .utf8)

    do {
        _ = try SpecRunner.run(paths: [rune.path])
        Issue.record("Expected a missing sibling spec error")
    } catch let error as SpecError {
        #expect(error.description.contains("sample.spec.yml"))
    }
}
