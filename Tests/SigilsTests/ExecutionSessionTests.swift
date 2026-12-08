import Testing
import Foundation
@testable import Sigils

@Test func steppingPausesAtRealInstructionsAndReportsSpans() {
    var session = ExecutionSession(source: "  1 2+\n\n  ->x x !print")
    #expect(session.nextLocation == SourceLocation(line: 1, column: 3))
    session.step()
    #expect(session.stack == [.number(1)])
    #expect(session.lastInstruction == SourceSpan(
        start: SourceLocation(line: 1, column: 3), end: SourceLocation(line: 1, column: 4)))
    session.step()
    session.step()
    #expect(session.stack == [.number(3)])
    #expect(session.nextLocation == SourceLocation(line: 3, column: 3))
    session.step()
    #expect(session.variables == ["x": .number(3)])
    session.step()
    #expect(session.step().output == "3\n")
    #expect(session.output == "3\n")
    #expect(session.isFinished)
    #expect(session.step().output == "")
}

@Test(arguments: [
    "10 20 30 ?@0 @2 ->@1 ->?@-1",
    "9 ->x x 1 + !print x",
    "1 0 / \"null\" + !print",
    "7 !print 1 + \"unreachable\"",
    "5 ?-> x",
    "1 2 + \"unfinished",
    "\"é中\" !print\n4 2 /",
    "#(nested: #(value: 7)) ->record record.nested.value",
])
func steppedExecutionMatchesOrdinaryExecution(source: String) {
    var interpreter = Interpreter()
    let ordinary = interpreter.evaluate(source)
    var session = ExecutionSession(source: source)
    var emitted = ""
    while !session.isFinished { emitted += session.step().output }
    #expect(session.stack == interpreter.stack)
    #expect(session.variables == interpreter.variables)
    #expect(session.error == ordinary.error)
    #expect(session.output == ordinary.output)
    #expect(emitted == ordinary.output)
}

@Test func steppingDoesNotPreparseOrRepeatFailedInstructions() {
    var session = ExecutionSession(source: "7 !print\n1\n+\n9")
    #expect(session.error == nil)
    session.step()
    #expect(session.step().output == "7\n")
    session.step()
    #expect(session.error == nil)
    session.step()
    #expect(session.error?.code == .stackUnderflow)
    #expect(session.error?.line == 3)
    #expect(session.stack == [.number(1)])
    #expect(session.isFinished)
    session.step()
    #expect(session.stack == [.number(1)])
    #expect(session.output == "7\n")
}

@Test func emptyAndWhitespaceOnlySessionsAreFinished() {
    for source in ["", " \n\t\r\n"] {
        var session = ExecutionSession(source: source)
        #expect(session.isFinished)
        #expect(session.step().error == nil)
        #expect(session.lastInstruction == nil)
    }
}

@Test func resumableSessionStepsIntoAndOutOfFunctionFrames() {
        var session = ExecutionSession.ResumableExecutionSession(source: """
        {:double<1 2 * }>1
        4 !double
        1 +
        """)
        #expect(session.snapshot.location?.line == 1)
        session.stepOver()
        #expect(session.snapshot.location?.line == 2)
        #expect(session.snapshot.depth == 0)
        session.stepOver()
        session.stepInto()
        #expect(session.snapshot.location?.line == 1)
        #expect(session.snapshot.depth == 1)
        #expect(session.snapshot.callStack == ["double"])
        #expect(session.snapshot.stack == [.number(4)])
        session.stepOut()
        #expect(session.snapshot.location?.line == 3)
        #expect(session.snapshot.depth == 0)
        #expect(session.snapshot.stack == [.number(8)])
}

@Test func resumableSessionPreservesOutputAndErrorsAcrossReplays() {
        var session = ExecutionSession.ResumableExecutionSession(
            source: "7 !print\n{:bad<0 1 + }>0\n!bad\n99"
        )
        session.runToLine(3)
        session.stepInto()
        #expect(session.snapshot.callStack == ["bad"])
        session.stepOut()
        #expect(session.snapshot.error?.code == .stackUnderflow)
        #expect(session.snapshot.location?.line == 2)
        #expect(session.snapshot.output == "7\n")
        #expect(session.snapshot.isFinished)
}

@Test func resumableSessionTracksTheDefiningSourceFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sigils-resumable-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("mathy.rune")
        try "{:double<1 2 * }>1".write(to: library, atomically: true, encoding: .utf8)
        let main = directory.appendingPathComponent("main.sigils")
        var session = ExecutionSession.ResumableExecutionSession(
            source: "&mathy\n5 !mathy:double",
            importRoot: directory,
            sourceURL: main
        )
        #expect(session.snapshot.sourceURL == main)
        session.stepOver()
        session.stepOver()
        session.stepInto()
        #expect(session.snapshot.sourceURL == library)
        #expect(session.snapshot.callStack == ["double"])
}

@Test func resumableSessionTreatsLoopBodiesAsFrames() {
        var session = ExecutionSession.ResumableExecutionSession(source: """
        | 1 2 |<
        (->element
          element
        )>1
        9
        """)
        session.runToLine(2)
        session.stepInto()
        #expect(session.snapshot.depth == 1)
        #expect(session.snapshot.callStack == ["block"])
        #expect(session.snapshot.location?.line == 2)
        session.stepOut()
        #expect(session.snapshot.depth == 0)
        #expect(session.snapshot.location?.line == 5)
}
