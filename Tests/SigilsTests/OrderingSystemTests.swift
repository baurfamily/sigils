import Foundation
import Testing
import Sigils

@Test func orderingSystemRunsStateQueryAgainstTheRealSample() throws {
    let result = try runOrderingSystem(with: "1\nOR\n4\n")

    #expect(result.error == nil)
    #expect(result.output.contains("Matched 2 order(s):"))
    #expect(result.output.contains("#1019 | Alan Turing"))
    #expect(result.output.contains("#1031 | Annie Easley"))
    let first = try #require(result.output.range(of: "#1019")?.lowerBound)
    let second = try #require(result.output.range(of: "#1031")?.lowerBound)
    #expect(first < second)
}

@Test func orderingSystemRunsCityQueryAgainstTheRealSample() throws {
    let result = try runOrderingSystem(with: "2\nSeattle\n4\n")

    #expect(result.error == nil)
    #expect(result.output.contains("#1023 | Hedy Lamarr"))
    #expect(result.output.contains("#1042 | Ada Lovelace"))
    #expect(!result.output.contains("Alan Turing"))
}

@Test func orderingSystemReportsAggregateStatisticsFromTheRealSample() throws {
    let result = try runOrderingSystem(with: "3\n4\n")

    #expect(result.error == nil)
    #expect(result.output.contains("Orders: 8"))
    #expect(result.output.contains("Total: $180.86"))
    #expect(result.output.contains("Average: $22.6075"))
}

@Test func orderingSystemRetriesAnInvalidMenuChoice() throws {
    let result = try runOrderingSystem(with: "99\n4\n")

    #expect(result.error == nil)
    #expect(result.output.contains("Unknown menu choice."))
    #expect(result.output.components(separatedBy: "Order lookup:").count - 1 == 2)
    #expect(result.output.hasSuffix("enter menu choice: "))
}

private func runOrderingSystem(with standardInput: String) throws -> ExecutionResult {
    let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let sample = repository.appendingPathComponent("Samples/OrderingSystem")
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ordering-system-spec-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.copyItem(at: sample, to: root)

    let entry = root.appendingPathComponent("invoke.sigils")
    var interpreter = Interpreter()
    interpreter.importRoot = root
    interpreter.sourceURL = entry
    interpreter.standardInput = standardInput
    return interpreter.evaluate(try String(contentsOf: entry, encoding: .utf8))
}
