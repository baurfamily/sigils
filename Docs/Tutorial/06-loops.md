# 6. Loops and transformations

## Overview

This chapter explains collection and segment loops, carried working state,
initializers, batches, loop tests, labels, reversal, and reusable library
transformations.

## Parentheses repeat through values

An ordinary collection loop selects the top array or scalar:

```sigils
| 1 2 3 |< (->x x x *)>|
```

This produces `[1, 4, 9]`.

A `|(` form consumes the nearest stack segment instead:

```sigils
99 | 1 2 3 |(->x x x *)>| |<
```

The prefix 99 stays outside the selected segment.

## Carry annotations

The closing annotation tells the loop what to keep:

- no annotation / `>0` — discard
- `>1` — carry and return one ordinary value
- `>N` — carry the top N values
- `>|` — retain all working values as a collection result

Each iteration pushes its new source element above retained working state.

The earlier mapping loop creates its own two operands by reading the current
element twice with `x x *`. That is not a reduction: it does not need a value
from a previous iteration.

## Initialization and seeded reduction

Reduction is different. Consider trying to sum an array:

```sigils
| 1 2 3 4 |< (+)>1
```

Each iteration supplies one new source element. On the first iteration, the
working stack contains only `1`, so `+` has no second operand and reports a
stack underflow. The operator needs an accumulated value as well as the new
element.

The text before a top-level semicolon is a once-only initializer. It creates
initial carried state before the first source element is supplied:

```sigils
| 1 2 3 4 |< (0; +)>1
```

Read `0;` as: “seed the loop's private working stack with zero once, then
begin repeating everything after the semicolon.”

The iterations then proceed as:

```text
initial state   new element   operation
0               1             0 1 + -> 1
1               2             1 2 + -> 3
3               3             3 3 + -> 6
6               4             6 4 + -> 10
```

The closing `>1` carries the top value into the next iteration and returns it
at completion. The result is `10`.

Initialization runs even when the selected source is empty. Thus:

```sigils
| |< (0; +)>1
```

returns the seed `0`. Without `0;`, an empty source cannot satisfy the final
`>1` output contract.

Multiple seeds are allowed when an algorithm needs more than one carried
value. The loop treats the complete initializer stack as its starting working
state.

## Batches

`<N` supplies up to N source values per iteration:

```sigils
| 1 2 3 4 5 |< (<2 ... )>|
```

Negative widths reverse traversal. Named widths resolve once when the loop
begins.

## Repetition

`(* body)` repeats without selecting a collection. `?[test]` continues or
stops:

```sigils
0 ->count
(*
  count 1 + ->count
  ?[count < 5]
)
count
```

Read `*` as “repeat this body,” not collection multiplication.

## Library transformations

Most everyday transformations should use the library wrappers:

```sigils
items !collections:map%transform
items !collections:filter%predicate
items !collections:all%predicate
```

The wrappers give repeated operations a stable name while remaining
implemented as Sigils loops.

## Go deeper

- [06.00 collection loops](../../Spec/TestCases/06.00-collection-loops.yml)
- [06.01 loop tests](../../Spec/TestCases/06.01-loop-tests.yml)
- [06.02 loop labels](../../Spec/TestCases/06.02-loop-labels.yml)
- [06.03 loop initial state](../../Spec/TestCases/06.03-loop-initial-state.yml)
- [06.04 loop batches](../../Spec/TestCases/06.04-loop-batches.yml)
- [06.05 loop named widths](../../Spec/TestCases/06.05-loop-named-widths.yml)

Next: [recursion and carried state](07-recursion.md).
