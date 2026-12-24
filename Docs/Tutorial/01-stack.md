# 1. The stack and scalar values

## Overview

This chapter introduces literal values, left-to-right execution, whitespace,
postfix arithmetic, and a concrete way to visualize the stack after each
instruction.

Imagine a stack drawn vertically, bottom first:

```text
1
2
3  ← top
```

Instructions consume from the top.

## Push values

```sigils
5
12.2
-8
"hello"
.true
.false
.null
```

## Inspect stack depth

Bare `#` counts values in the active stack segment. `##` counts values across
the complete current stack, excluding structural boundaries:

```sigils
99 | 1 2 #   // 2
99 | 1 2 ##  // 3
```

`?|` reports whether the current top position is immediately at a stack
boundary. It is false when a value sits above the boundary:

```sigils
99 |     ?|  // true
99 | 10  ?|  // false
```

These queries push their result without consuming existing stack values.
The counts are also available as operands inside bracketed expressions:

```sigils
[#]          // true when the active segment has values
[##]         // true when the complete stack has values
[# < ##]     // values exist below the active segment
```

Whitespace separates values and instructions. A space, newline, or indentation
does not itself create an operation or scope boundary, but some syntax must
remain attached, such as `->five` and `!print`.

These programs are equivalent:

```sigils
2 3 + ->five
```

```sigils
2
3
+
->five
```

Both push `2`, push `3`, add the two top values, and store the result as
`five`. Formatting is for the reader; execution remains the same left-to-right
stream of instructions.

Ordinary strings use double quotes and stay on one source line. Triple-quoted
multiline strings are introduced in [working with strings](10-strings.md).

## Postfix operations

Operators appear after their operands:

```sigils
2 3 +
8 2 /
17 5 %
"hello" " " + "world" +
```

Read `2 3 +` as “place 2, place 3, then add the two top values.”

The top value is the right operand:

```sigils
10 3 -
```

leaves `7`, not `-7`.

The compact version can be traced one instruction at a time:

```text
instruction       stack bottom → top
2                 2
3                 2  3
+                 5
->five            (empty; five is bound to 5)
```

Newlines make this trace easier to see:

```sigils
2
3
+
->five
```

but the one-line spelling executes identically.

There is no infix precedence in stack expressions. If an expression becomes
hard to read, write one postfix step per line.

Detached `%` is floor modulo. The result follows the sign of the divisor:

```sigils
-17 5 %   // 3
17 -5 %   // -3
```

Modulo by zero produces `.null`, just as division by zero does. When `%` is
attached to a call, it has its separate callback meaning:
`!map%{ ... }`. The whitespace makes the two roles visually distinct.

## Restricted infix expressions

Bracketed expressions provide a limited, isolated infix form:

```sigils
[[3 * 3] / [1 + 2]]
```

Bracket syntax is deliberately narrow. Each bracket pair contains exactly one
binary arithmetic, comparison, or logical operation. Compound expressions use
explicit nesting rather than precedence:

```sigils
[1 + 2 * 3]          // invalid: two operations in one bracket
[[1 + 2] * 3]        // valid: each bracket has one operation
```

Operands may be literals, binding reads, other bracketed expressions, or
non-consuming `?@index` stack peeks. Calls and consuming stack movement such
as `@0` are not allowed inside brackets. This keeps expression evaluation from
changing the stack and leaves a single stable view for every operand.
A single operand has a special meaning: it explicitly coerces that value to a
boolean.

A bracketed numeric expression can also supply an attached selector index:

```sigils
2 ->depth
10 20 30 40 @[depth - 1]
| 10 20 30 |<^@[depth - 1]
```

The expression must produce a finite whole number. A one-operand bracket such
as `[depth]` is boolean coercion, so use `[depth - 0]` when the index itself
should be computed from a binding.

```sigils
10 20 [?@0 + ?@1]  // leaves 10 20, then pushes 30
```

```sigils
[0]       // .false
["text"]  // .true
[.null]   // .false
```

See [decisions and defaults](05-control.md) for comparison, coercion,
short-circuit, and conditional use.

## The invocation mark

`!` means “invoke”:

```sigils
"hello" !print
```

Operators such as `+`, `*`, and `-` also act immediately; they transform the
top stack values into a new stack value. `!` has a different role: it calls a
function or another callable value.

```sigils
3 4 +       // operator: transforms the stack to 7
!print      // invocation: calls print with the top value
```

`!print` is a call whose effect is visible outside the stack: it consumes the
top scalar and writes a line. Other calls may only compute and return values:

```sigils
&:math
5 !math:square
```

The important idea is **invocation**, not output. [Chapter 4](04-functions.md)
explains how callables declare their inputs and outputs, how they may share or
isolate stack state, and how `!name` invokes a function value.

## Try it

```sigils
"bottom" 3 4 * !print
```

The product prints `12`; the string remains below on the stack.

## Challenge: predict the stack

Predict the stack after each instruction:

```sigils
10
2 3 +
4 *
```

<details>
<summary>Reveal the trace</summary>

```text
10          -> [10]
2 3 +       -> [10, 5]
4 *         -> [10, 20]
```

Whitespace changes readability, not when the instructions run.

</details>

## Go deeper

- [01.00 scalars on the stack](../../Spec/TestCases/01.00-scalars-on-the-stack.yml)
- [01.01 arithmetic](../../Spec/TestCases/01.01-arithmetic.yml)
- [01.02 floor modulo](../../Spec/TestCases/01.02-modulo.yml)
- [01.03 number parsing](../../Spec/TestCases/01.03-number-parsing.yml)

Next: [bindings and stack access](02-bindings.md).
