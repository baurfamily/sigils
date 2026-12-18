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
   - Booleans, expressions, conditionals, null/empty defaults, and proposed
     structured error recovery
6. **Loops and transformations**
   - Collection loops, repetition tests, labels, initialization, and batches
7. **Recursion and carried state**
   - Recursive invocation, lexical state, and depth limits
8. **Imports and libraries**
   - Imports, comments, rune metadata, and library isolation
9. **Files and interactive I/O**
   - File handles, standard streams, prompting, and random integers
10. **Working with strings**
    - String literals, interpolation, multiline strings, and string libraries
11. **Composite values and upcoming forms**
    - Tuples, tuple access, records, struct contracts, and methods
12. **Regular expressions**
    - Regex literals, captures, matching, splitting, and replacement

Within each group, retain a case file's internal order. Each YAML document is
an independent case with isolated starting state.

Use `confidence: low` only for executable, non-blocking design experiments.
Medium/high or unmarked cases are enforced. Spec changes still require designer
review even when a case is low confidence.

`Brainstorming` contains proposals and historical alternatives. It is not
authoritative behavior.

Run the complete suite with:

```sh
swift run sigils spec
```
