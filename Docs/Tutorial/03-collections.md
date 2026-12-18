# 3. Boundaries, arrays, and sequences

## Overview

This chapter explains stack boundaries, array construction, sequence
decomposition, left-to-right sequence indexing, nesting, and Unicode grapheme
preservation.

## `|` is a wall

A pipe marks a temporary wall on the stack:

```sigils
99 | 1 2 3
```

Picture:

```text
99 | 1 2 3
   ↑ wall
```

## `|<` compresses toward the wall

`|<` gathers the values above the nearest wall into one array:

```sigils
99 | 1 2 3 |<
```

Result: `99 [1, 2, 3]`.

The arrow-like `<` presses the segment against its wall and packages it.

`|>name` performs the same collection and stores it immediately:

```sigils
| 1 2 3 |>items
```

Arrays are values. Nesting is explicit:

```sigils
| 1 | 2 3 |< |<
```

## `^` exposes a sequence

`^` means “look at the components of this value” or “raise the value into a
sequence view”:

```sigils
"hello"^
```

produces:

```text
["h", "e", "l", "l", "o"]
```

It works for arrays too:

```sigils
| 10 20 30 |<^
```

Whole nonnegative counts materialize a zero-based sequence:

```sigils
5^
```

produces `[0, 1, 2, 3, 4]`. This makes `^` a compact bridge to count-driven
loops:

```sigils
5^ (<1 1 +)>|
```

Records materialize as an array of key/value tuples in source entry order:

```sigils
#(foo: 1, bar: 2)^
```

produces `[("foo", 1), ("bar", 2)]`. Keyed record selection continues to use
the existing `^@key` form.

## `^@` selects within that view

Sequence indexing is left-to-right:

```sigils
"hello"^@0
"hello"^@1
```

produce `"h"` and `"e"`.

This differs intentionally from live-stack `@0`, which selects the stack top.
The `^` first changes the context from stack indexing to sequence indexing.
As with stack access, an attached bracketed expression may compute the numeric
sequence index:

```sigils
2 ->index
| 10 20 30 |<^@[index - 1]
```

## Unicode is grapheme-aware

A grapheme is a user-perceived character. Combining marks and multi-scalar
emoji remain together:

```sigils
"é"^
"👨‍👩‍👧‍👦"^
```

Each produces a one-element array. There is no separate character value type;
the element is an ordinary string.

## Try it

```sigils
&:collections
| 1 2 3 |>numbers
numbers !collections:reverse
numbers^@1
```

## Challenge: which zero?

Predict the result of each expression:

```sigils
10 20 30 @0
| 10 20 30 |<^@0
"abc"^@0
```

<details>
<summary>Reveal the coordinate systems</summary>

- `@0` addresses the live stack top, so it selects `30`.
- `^@0` after collection addresses sequence index zero, so it selects `10`.
- `"abc"^@0` selects the first grapheme, `"a"`.

The `^` is the context switch from stack coordinates to sequence coordinates.

</details>

## Go deeper

- [03.00 boundaries and arrays](../../Spec/TestCases/03.00-boundaries-and-arrays.yml)
- [03.01 bounded function inputs](../../Spec/TestCases/03.01-bounded-function-inputs.yml)
- [03.02 collection function calls](../../Spec/TestCases/03.02-collection-function-calls.yml)
- [03.03 sequence access](../../Spec/TestCases/03.03-sequence-access.yml)

Next: [functions and callbacks](04-functions.md).
