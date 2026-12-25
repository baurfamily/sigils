# Learning Sigils

Sigils is stack-based, postfix, and intentionally symbol-oriented. The
tutorial is organized by topic and draws on the cases in `Spec/TestCases`:

1. [The stack and scalar values](01-stack.md)
2. [Bindings and stack access](02-bindings.md)
3. [Boundaries, arrays, and sequences](03-collections.md)
4. [Functions and callbacks](04-functions.md)
5. [Decisions and defaults](05-control.md)
6. [Loops and transformations](06-loops.md)
7. [Recursion and carried state](07-recursion.md)
8. [Imports and libraries](08-libraries.md)
9. [Files and interactive I/O](09-io.md)
10. [Working with strings](10-strings.md)
11. [Composite values and upcoming forms](11-composite-values.md)
12. [Tasks and timers](12-tasks-and-timers.md)

Each chapter introduces the visual idea behind its sigils. The goal is not
to assign arbitrary mnemonics: the shapes are intended as cues for how data
moves.

Chapters may end with a **Challenge**. These are optional deeper-reading
prompts, not prerequisites. They ask you to predict stack movement, reduce
an example to a smaller equivalent form, or notice where one language rule
implies another. It is fine to skip them and continue through the tutorial.

Run examples with:

```sh
swift run sigils repl
swift run sigils run path/to/example.sigils
```

When behavior must be authoritative, consult `Spec/TestCases` and the
library-local `*.spec.yml` files.

The numeric prefixes in `Spec/TestCases` match these tutorial chapters.
[The specification map](../../Spec/README.md) records the exact file groupings
for review.
