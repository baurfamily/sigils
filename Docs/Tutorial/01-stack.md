# 1. The stack and scalar values

## Go deeper

- [01.00 scalars on the stack](../../Spec/TestCases/01.00-scalars-on-the-stack.yml)
- [01.01 arithmetic](../../Spec/TestCases/01.01-arithmetic.yml)
- [01.02 string basics](../../Spec/TestCases/01.02-strings.yml)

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

Whitespace separates values and instructions. Strings currently use
double quotes and stay on one source line.

## Postfix operations

Operators appear after their operands:

```sigils
2 3 +
8 2 /
"hello" " " + "world" +
```

Read `2 3 +` as “place 2, place 3, then add the two top values.”

The top value is the right operand:

```sigils
10 3 -
```

leaves `7`, not `-7`.

There is no infix precedence in stack expressions. If an expression becomes
hard to read, write one postfix step per line or use bracketed expressions:

```sigils
[[3 * 3] / [1 + 2]]
```

## The invocation mark

`!` means “invoke”:

```sigils
"hello" !print
```

The exclamation mark is the action cue: values accumulate quietly until `!`
does something with one.

`!print` consumes the top scalar and prints a newline. Null prints nothing.

## Try it

```sigils
"bottom" 3 4 * !print
```

The product prints `12`; the string remains below on the stack.

Next: [bindings and stack access](02-bindings.md).
