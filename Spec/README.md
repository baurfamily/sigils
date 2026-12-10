# Sigils specifications

`TestCases` is the executable behavior suite. Files retain their numbered names
because examples, links, and command snippets may refer to a feature slice
directly. The numbered groups follow the tutorial chapters so the user-facing
learning order and the spec review order stay aligned.

For a thematic review, read the cases alongside the matching
[tutorial chapter](../Docs/Tutorial/README.md). The numeric prefix identifies
that chapter: group `09` covers chapter 9, group `10` covers chapter 10, and
so on.

1. **The stack and scalar values**
   - `01.00` through `01.03`: scalars, arithmetic, modulo, and number conversion
2. **Bindings and stack access**
   - `02.00` through `02.05`
3. **Boundaries, arrays, and sequences**
   - `03.00` through `03.03`: boundaries, arrays, collection calls, and
     sequence access
4. **Functions and callbacks**
   - `04.00` through `04.02`
5. **Decisions and defaults**
   - `05.00` through `05.02`
6. **Loops and transformations**
   - `06.00` through `06.05`
7. **Recursion and carried state**
   - `07.00`
8. **Imports and libraries**
   - `08.00` through `08.02`
9. **Files and interactive I/O**
   - `09.00` through `09.02`: file handles, standard streams, prompting, and
     random integers
10. **Working with strings**
    - `10.00` through `10.02`: string literals, interpolation, and multiline
      strings
    - library-local `Resources/Grimoire/strings.spec.yml`
11. **Composite values and upcoming forms**
    - `11.00` through `11.07`: tuples, tuple access, records, struct contracts,
      and methods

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
