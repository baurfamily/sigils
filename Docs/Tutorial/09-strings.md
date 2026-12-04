# 9. Working with strings

## Overview

This chapter shows grapheme-aware sequence access and the current `strings`
library: length, emptiness, reversal, joining, and exact matching operations.

Strings remain ordinary values. Grapheme decomposition is provided by the
sequence family:

```sigils
"hello"^
"hello"^@1
```

The first produces grapheme strings; the second selects one directly.

## Inspect and transform

```sigils
&:strings

"hello" !strings:length
"hello" !strings:reverse
"hello" "he" !strings:startsWith
"hello" "lo" !strings:endsWith
"hello" "ell" !strings:contains
```

The receiver is first on the stack. Additional positional inputs follow it.

## Join a collection

```sigils
| "one" "two" "three" |>parts
parts "-" !strings:join
```

`join` requires an array whose elements are strings. A type mismatch is an
error rather than an ignored value.

## Unicode boundaries

All string indexing and matching is grapheme-based:

```sigils
"é" !strings:length
```

returns `1`. The base and combining mark remain together in matching and
reversal.

```sigils
"👨‍👩‍👧‍👦" !strings:length
```

also returns `1`.

## Compose with collections

```sigils
| "level" "Sigils" "élan" |>words

words !collections:filter%{<1
  ->word
  word "S" !strings:startsWith
}>1
```

## Not yet confirmed

The next string chapter will cover the design of:

- `repeat`
- `split`
- `slice`
- regular expressions
- interpolation
- escaping and raw strings

## Challenge: preserve the grapheme

Predict the results:

```sigils
"é"^
"é" !strings:length
"éx" "́" !strings:startsWith
```

<details>
<summary>Reveal the Unicode boundary behavior</summary>

```text
["é"]
1
.false
```

The combining mark belongs to its base character as one extended grapheme.
Matching cannot begin in the middle of that grapheme, even though the mark is
a separate Unicode scalar.

</details>

## Go deeper

- [03.03 sequence access](../../Spec/TestCases/03.03-sequence-access.yml)
- [strings library specs](../../Sources/Sigils/Resources/Grimoire/strings.spec.yml)
- [string design notes](../../Spec/strings.md)

Next: [upcoming composite forms](10-composite-values.md).
