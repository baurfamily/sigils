# Sigils specifications

`TestCases` is the executable behavior suite. Files retain their numbered names
because examples, links, and command snippets may refer to a feature slice
directly. The numbered groups follow the tutorial chapters so the user-facing
learning order and the spec review order stay aligned.

For a thematic review, read the cases alongside the matching
[tutorial chapter](../Docs/Tutorial/README.md). The numeric prefix identifies
the matching chapter.

1. **The stack and scalar values**
   - Scalars, arithmetic, modulo, and number conversion
2. **Bindings and stack access**
   - Storage, peeking, random access, replacement, and slice selection
3. **Boundaries, arrays, and sequences**
   - Boundaries, arrays, collection calls, and sequence access
4. **Functions and callbacks**
   - Function definition, invocation, options, and callback contracts
5. **Decisions and defaults**
   - Booleans, expressions, existence checks, missing-binding defaults,
     conditionals, unless flow, null/empty defaults, and proposed structured
     error recovery
6. **Loops and transformations**
   - Collection loops, repetition tests, labels, initialization, and batches
7. **Recursion and carried state**
   - Recursive invocation, lexical state, and depth limits
8. **Imports and libraries**
   - Imports, comments, rune metadata, library isolation, inline scripts, and
     root execution context
9. **Files and interactive I/O**
   - File handles, standard streams, process arguments and environment,
     prompting, random integers, and pretty display
10. **Working with strings**
    - String literals, interpolation, multiline strings, fenced literals and
      templates, and string libraries
11. **Composite values and upcoming forms**
    - Tuples, tuple access, records, struct contracts, methods, and conformance
12. **Regular expressions**
    - Regex literals, captures, matching, splitting, and replacement
13. **Tasks and asynchronous execution**
    - Task creation, suspension, completion, cancellation, callbacks, task-local
       execution, delays, recurring timers, and proposed parallel scheduling
14. **Networking**
    - Task-backed HTTP requests, structured responses, cancellation, timeouts,
      and transport failures
   - Request construction, sending, shape conformance, and resource capabilities

Within each group, retain a case file's internal order. Each YAML document is
an independent case with isolated starting state.

Project-level specs can execute a neighboring entrypoint instead of embedding
the full program:

```yaml
name: invokes the project
invoke: true
stdin:
  - "1"
  - "OR"
output_matches:
  - "Matched [0-9]+ order"
stack: []
```

`invoke: true` runs `invoke.sigils`; a relative string such as
`invoke: app/main.sigils` selects another project file. `invoke` implicitly
copies the project fixture, is mutually exclusive with `code`, and must remain
contained within the project. `stdin` accepts either an exact string or an
array of lines. Line arrays are joined with newline and end with a newline.
`output_matches` accepts one regex string or an array; every regex must find a
match in the output. It may be combined with exact `output` matching.

Spec cases default to a five-second execution timeout. Set `timeout:` to a
positive number of seconds for slower cases or a tighter failure bound:

```yaml
timeout: 15
```

Use `confidence: low` only for executable, non-blocking design experiments.
Medium/high or unmarked cases are enforced. Spec changes still require designer
review even when a case is low confidence.

`Brainstorming` contains proposals and historical alternatives. It is not
authoritative behavior.

Builtin rune specs may live beside their `.rune` in
`Sources/Sigils/Resources/Grimoire`. Run the complete language and bundled-rune
suite with:

```sh
swift run sigils spec
```
