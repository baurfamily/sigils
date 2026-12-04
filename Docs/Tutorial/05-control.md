# 5. Decisions and defaults

## Overview

This chapter covers boolean literals, bracketed expressions, first-match
conditionals, short-circuit logic, and lazy defaults.

## Dot values

`.true`, `.false`, and `.null` are literal values. The dot keeps them visually
separate from ordinary variable names such as `true`.

## `[]` isolates an expression

Brackets isolate one binary infix expression from the postfix stack:

```sigils
[age >= 18]
[[x <> 0] && [y > 10]]
```

A single operand explicitly coerces:

```sigils
[0]       # false
[7]       # true
["text"]  # true
```

Nested brackets replace precedence. They are not general instruction blocks.

## `(? ... )` asks a question

The question opener selects a branch:

```sigils
!(?
  [score < 0] { "invalid" !print }
  [score < 70] { "retry" !print }
  { "pass" !print }
)
```

The first true branch wins. Later conditions and bodies remain unevaluated.
Use braces when the branch is a callable body.

A direct gate can execute in the surrounding scope:

```sigils
(? [.true] 5 ->answer)
```

## `~` fills what is missing

Think of `~` as a soft fallback rather than a replacement for every false value:

```sigils
.null ~7
```

It replaces null or fills an empty current segment. It does **not** replace
zero, `.false`, `""`, or an empty array.

Fallbacks are lazy:

```sigils
.null ~!makeDefault
5 ~!{ "not called" !print 99 }
```

## Try it

```sigils
0 ->count
!(? [count == 0] { "empty" } { "nonempty" }) !print
```

## Go deeper

- [05.00 booleans](../../Spec/TestCases/05.00-booleans.yml)
- [05.01 flow control](../../Spec/TestCases/05.01-flow-control.yml)
- [05.02 defaults](../../Spec/TestCases/05.02-defaults.yml)

Next: [loops and transformations](06-loops.md).
