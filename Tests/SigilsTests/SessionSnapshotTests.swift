import Foundation
import Testing
import Sigils

@Test func sessionSnapshotRestoresStackBindingsFunctionsAndBoundaries() throws {
    var interpreter = Interpreter()
    let first = interpreter.evaluate("""
    {double<1 2 * }>1
    40 ->answer
    99 | 1 2
    """)
    #expect(first.error == nil)

    let data = try interpreter.sessionSnapshotData(name: "work")
    var restored = try Interpreter(restoringSession: data)
    let result = restored.evaluate("answer !double")
    #expect(result.error == nil)
    #expect(restored.stack.map(\.description) == ["99", "|", "1", "2", "80"])
}

@Test func sessionSnapshotPreservesStructuredErrors() throws {
    var interpreter = Interpreter()
    _ = interpreter.executeInteractive(
        "!$argument-error#(message: \"invalid\", count: -1)"
    )
    let restored = try Interpreter(
        restoringSession: interpreter.sessionSnapshotData(name: nil)
    )
    #expect(restored.stack.count == 1)
    guard case .error(let error) = restored.stack[0] else {
        Issue.record("Expected restored structured error")
        return
    }

    #expect(error.identifier == "argument-error")
    #expect(error.message == "invalid")
    #expect(error.context.fields[.string("count")] == .number(-1))
}

@Test func sessionSnapshotRestoresSymbolsAndEnums() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {.RequestMethod<(.get: "GET", .post: "POST")}
    .get ->plain
    RequestMethod.get ->method
    """)
    #expect(result.error == nil)

    var restored = try Interpreter(
        restoringSession: interpreter.sessionSnapshotData(name: "enums")
    )
    let checked = restored.evaluate("""
    [plain == .get]
    [method == RequestMethod.get]
    RequestMethod.get !toString
    """)
    #expect(checked.error == nil)
    #expect(restored.stack.map(\.description) == [".true", ".true", "GET"])
}

@Test func sessionSnapshotRejectsAStableButDifferentLanguageVersion() throws {
    let data = try Interpreter().sessionSnapshotData()
    var object = try #require(
        JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    object["languageVersion"] = "999.0.0"
    let incompatible = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: SessionSnapshotError.self) {
        _ = try Interpreter(restoringSession: incompatible)
    }
}

@Test func sessionSnapshotOmitsLiveResources() throws {
    var interpreter = Interpreter()
    _ = interpreter.evaluate("7 stdio://out ->output")
    let data = try interpreter.sessionSnapshotData()
    let restored = try Interpreter(restoringSession: data)
    #expect(restored.variables["output"] == nil)
    #expect(restored.stack == [.number(7)])
}

@Test func sessionSnapshotRestoresFenceTemplates() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {`text
      ->source
      "[" source "]" + +
    }
    ```text#<(name:string)
    hello, {{name}}
    ```
    ->template
    """)
    #expect(result.error == nil)

    var restored = try Interpreter(
        restoringSession: interpreter.sessionSnapshotData(name: "template")
    )
    let rendered = restored.evaluate(#"template#(name: "Ada")"#)
    #expect(rendered.error == nil)
    #expect(restored.stack.last?.description == "[hello, Ada]")
}

@Test func sessionSnapshotRestoresGatedFunctionOverloads() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    {route<1
      #/ ?@0.path:"/known" /
      "known"
    }>1
    {route<1
      "fallback"
    }>1
    """)
    #expect(result.error == nil)

    var restored = try Interpreter(
        restoringSession: interpreter.sessionSnapshotData(name: "gated-functions")
    )
    let dispatched = restored.evaluate(#"""
    #(path: "/known") !route
    #(path: "/other") !route
    """#)
    #expect(dispatched.error == nil)
    #expect(restored.stack == [.string("known"), .string("fallback")])
}

@Test func sessionSnapshotRestoresModulesStructsAndHandlers() throws {
    var interpreter = Interpreter()
    let result = interpreter.evaluate("""
    &:collections
    {#Counter<#(value:integer)
      {:add<1
        ->delta
        .self.value delta +
      }>1
    }
    {$invalid<#(value:integer)}
    {recover<1
      ->error
      error.context.value
    }>1
    $invalid%recover
    Counter#(value: 5) ->counter
    | 1 2 3 |< ->numbers
    """)
    #expect(result.error == nil)
    var restored = try Interpreter(
        restoringSession: interpreter.sessionSnapshotData(name: "types")
    )
    let output = restored.evaluate("""
    1 counter !add
    numbers !collections:sum
    !$invalid#(value: 9)
    """)
    #expect(output.error == nil)
    #expect(restored.stack.map(\.description) == ["6", "6", "9"])
}
