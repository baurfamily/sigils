import Testing
import Foundation
@testable import StudioCore

@Test func lineSteppingUsesInstructionBoundariesAndSkipsBlankLines() {
    var run = DebugRun(source: "1 2 +\n\n3 *\n!print")
    #expect(run.result.stack.isEmpty)
    run.stepLine()
    #expect(run.result.stack.map(\.text) == ["3"])
    #expect(run.nextLocation?.line == 3)
    run.stepInstruction()
    #expect(run.result.stack.map(\.text) == ["3", "3"])
    run.stepLine()
    #expect(run.result.stack.map(\.text) == ["9"])
    run.stepLine()
    #expect(run.result.output == "9\n")
    #expect(run.isFinished)
}

@Test func runToCursorStopsBeforeTheTargetLineWithoutReplayingOutput() {
    var run = DebugRun(source: "7 !print\n\n1 2 +\n4 *")
    run.runToLine(3)
    #expect(run.result.output == "7\n")
    #expect(run.result.stack.isEmpty)
    #expect(run.nextLocation?.line == 3)
    run.runToLine(3)
    #expect(run.result.output == "7\n")
    run.stepLine()
    run.runToLine(10)
    #expect(run.result.stack.map(\.text) == ["12"])
    #expect(run.result.output == "7\n")
    #expect(run.isFinished)
}

@Test func lineSteppingStopsAtAnErrorWithoutExecutingLaterInstructions() {
    var run = DebugRun(source: "7 !print\n1 + 99\n100")
    run.runToLine(4)
    #expect(run.result.stack.map(\.text) == ["1"])
    #expect(run.result.output == "7\n")
    #expect(run.result.diagnostic?.hasPrefix("2:3: stack-underflow:") == true)
    run.stepLine()
    #expect(run.result.stack.map(\.text) == ["1"])
}

@Test func debuggingStepsOverCallsAndReportsBodyFailures() {
    var run = DebugRun(source: "{:f<0\n  1 +\n}>0\n99 !f\n100")
    run.stepInstruction()
    #expect(run.nextLocation?.line == 4)
    run.stepInstruction()
    #expect(run.result.stack.map(\.text) == ["99"])
    run.stepInstruction()
    #expect(run.isFinished)
    #expect(run.failureLocation?.line == 2)
    #expect(run.failureLocation?.column == 5)
    #expect(run.result.stack.map(\.text) == ["99"])
}

@Test func debuggingStepsOverRecursiveCallsWithoutReplayingTheirEffects() {
    var run = DebugRun(source: """
    {:sum<1
      ->n
      n !print
      n
      (? [n > 0] n 1 - !! +)
    }>1
    99 3 !sum
    !print
    """)
    run.runToLine(7)
    run.stepLine()
    #expect(run.nextLocation?.line == 8)
    #expect(run.result.output == "3\n2\n1\n0\n")
    #expect(run.result.stack.map(\.text) == ["6", "99"])
    run.stepInstruction()
    #expect(run.result.output == "3\n2\n1\n0\n6\n")
    #expect(run.result.stack.map(\.text) == ["99"])
    #expect(run.isFinished)
}

@Test func debuggingStepsOverAConditionalAndHighlightsItsSelectedBodyFailure() {
    var run = DebugRun(source: "99\n!(? .true {\n  1 + \"bad\" +\n})\n100")
    run.stepInstruction()
    run.stepInstruction()
    #expect(run.isFinished)
    #expect(run.failureLocation?.line == 3)
    #expect(run.failureLocation?.column == 13)
    #expect(run.result.stack.map(\.text) == ["\"bad\"", "100"])
}

@Test func debuggingStepsOverLoopsAndHighlightsBodyFailures() {
    var run = DebugRun(source: "| 1 2 |<\n(->element\n  element !print\n  !missing\n)\n100")
    run.runToLine(2)
    run.stepInstruction()
    #expect(run.isFinished)
    #expect(run.result.output == "1\n")
    #expect(run.result.stack.isEmpty)
    #expect(run.failureLocation?.line == 4)
    #expect(run.failureLocation?.column == 3)
}

@Test func debuggingDefaultsPreservesCallerValuesAndHighlightsTheFallbackFailure() {
    var run = DebugRun(source: "99 .null\n~!{<0\n  7 !print\n  !missing\n}>1\n100")
    run.runToLine(2)
    run.stepInstruction()
    #expect(run.isFinished)
    #expect(run.result.output == "7\n")
    #expect(run.result.stack.map(\.text) == ["null", "99"])
    #expect(run.failureLocation?.line == 4)
    #expect(run.failureLocation?.column == 3)
}

@Test func debuggingImportsResolveAgainstTheOpenedFileDirectory() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("sigils-studio-debug-import-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try "{:double<1 2 * }>1".write(
        to: directory.appendingPathComponent("mathy.rune"),
        atomically: true, encoding: .utf8
    )

    var run = DebugRun(source: "&mathy\n5 !mathy:double", importRoot: directory)
    run.stepInstruction()
    run.stepInstruction()
    run.stepInstruction()
    #expect(run.result.diagnostic == nil)
    #expect(run.result.stack.map(\.text) == ["10"])
}

@Test func studioDebugConsolePreloadsStackHelpers() async {
    let session = StudioDebugSession(
        source: "1 2",
        importRoot: nil
    )
    _ = await session.continueExecution()
    let result = await session.evaluate("!stack:duplicate")
    #expect(result.diagnostic == nil)
    #expect(result.stack.map(\.text) == ["2", "2", "1"])
}

@Test func studioDebugSessionStepsContinuesAndRunsToCursor() async {
    let session = StudioDebugSession(source: "1 2 +\n3 *\n!print", importRoot: nil)
    var snapshot = await session.snapshot()
    #expect(snapshot.nextLine == 1)
    snapshot = await session.step()
    snapshot = await session.step()
    snapshot = await session.step()
    #expect(snapshot.nextLine == 2)
    #expect(snapshot.result.stack.map(\.text) == ["3"])
    snapshot = await session.runToLine(3)
    #expect(snapshot.nextLine == 3)
    #expect(snapshot.result.stack.map(\.text) == ["9"])
    snapshot = await session.continueExecution()
    #expect(snapshot.isFinished)
    #expect(snapshot.result.output == "9\n")
}

@Test func studioDebugSessionRetainsFailureSnapshot() async {
    let sourceURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("debug-error.sigils")
    let session = StudioDebugSession(
        source: "1 + 2\n3", importRoot: sourceURL.deletingLastPathComponent(),
        sourceURL: sourceURL
    )
    let snapshot = await session.continueExecution()
    #expect(snapshot.isFinished)
    #expect(snapshot.failureLine == 1)
    #expect(snapshot.result.diagnostic?.contains("stack-underflow") == true)
    #expect(snapshot.result.diagnosticURL == sourceURL)
    #expect(snapshot.result.diagnosticLine == 1)
    #expect(snapshot.result.diagnosticColumn == 3)
    #expect(snapshot.result.stack.map(\.text) == ["1"])
}

@Test func studioDebugSessionAcceptsRuneFrontmatter() async {
    let session = StudioDebugSession(
        source: "---\nauthor: Ada\n---\n42",
        importRoot: nil,
        allowsFrontmatter: true
    )
    let snapshot = await session.continueExecution()
    #expect(snapshot.result.diagnostic == nil)
    #expect(snapshot.result.stack.map(\.text) == ["42"])
}

@Test func studioDebugSessionStepsIntoAndOutOfCalls() async {
    let session = StudioDebugSession(
        source: "{:double<1 2 * }>1\n4 !double\n1 +",
        importRoot: nil
    )
    var snapshot = await session.step()
    snapshot = await session.step()
    snapshot = await session.stepInto()
    #expect(snapshot.callStack == ["double"])
    #expect(snapshot.nextLine == 1)
    #expect(snapshot.result.stack.map(\.text) == ["4"])
    snapshot = await session.stepOut()
    #expect(snapshot.callStack.isEmpty)
    #expect(snapshot.nextLine == 3)
    #expect(snapshot.result.stack.map(\.text) == ["8"])
}
