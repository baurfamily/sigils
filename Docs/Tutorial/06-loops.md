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

Read the pieces in order:

1. `| 1 2 3 |<` creates one array value, `[1, 2, 3]`, and leaves it on
   top of the caller stack.
2. `(` starts an ordinary collection loop and selects that top value as its
   source.
3. The loop consumes the source array before iteration begins. Arrays visit
   their elements from left to right.
4. For each element, the loop pushes that element onto a private working
   stack. The first private stack therefore contains `1`.
5. `->x` consumes that element into the loop's ordinary surrounding binding
   `x`, leaving the private working stack empty.
6. `x x *` computes a square and leaves it on the private working stack.
7. `>|` carries all remaining working values from iteration to iteration.
   Earlier squares remain below the next element supplied by the source.
8. At completion, `>|` packages the carried values as one array.

The iteration trace is:

```text
source element    body result    retained working state
1                 1              [1]
2                 4              [1, 4]
3                 9              [1, 4, 9]
```

The final result is one array value:

```text
[1, 4, 9]
```

The loop's body uses the surrounding lexical scope for `x`; the loop provides
stack isolation for its unread source and retained working values, not a new
variable scope.

A `|(` form consumes the nearest stack segment instead:

```sigils
99 | 1 2 3 |(->x x x *)>| |<
```

The prefix 99 stays outside the selected segment.

## Carry annotations

The closing annotation tells the loop what to keep:

- no annotation — carry everything and publish values directly on the caller stack
- `>0` — discard
- `>1` — carry and return one ordinary value
- `>N` — carry the top N values
- `>|` — retain all working values as a collection result

Each iteration pushes its new source element above retained working state.

The earlier mapping loop creates its own two operands by reading the current
element twice with `x x *`. That is not a reduction: it does not need a value
from a previous iteration.

## Initialization and seeded reduction

Reduction is different. This attempted sum is intentionally broken:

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

The default loop width is one source value per iteration. `<N` changes that:
each body invocation receives up to N raw values instead.

```sigils
| 1 2 3 4 5 |< (<2
  |<                // collect this iteration's raw batch
)>|
```

Trace the iterations:

```text
iteration  private input       |< result
1          1 2                [1, 2]
2          3 4                [3, 4]
3          5                  [5]
```

The final batch is shorter than two; it is not padded. With `>|`, those three
iteration results become:

```text
[[1, 2], [3, 4], [5]]
```

### Width versus carry

`<N` belongs to the **source side**: it controls how many values enter one
iteration. `>N` belongs to the **result/carry side**: it controls what remains
for the next iteration and what is finally returned.

```sigils
(<5 body)>2
```

means “receive as many as five source values, then carry two working values.”
They are independent counts.

### Reverse traversal

A negative width reverses the whole source's normal traversal before batching:

```sigils
| 1 2 3 4 5 |< (<-2 |<)>|
```

Array input normally visits `1, 2, 3, 4, 5`; width `-2` produces:

```text
[5, 4], [3, 2], [1]
```

The sign changes source traversal before grouping: each batch therefore
contains the resulting traversal order. It does not perform an additional
per-batch reversal or change carried state.

### Named widths

The opening width may be an attached binding:

```sigils
2 ->batchSize
items (<batchSize body)>|
```

The width is resolved and validated once per loop entry, before source transfer
and initialization. Changing `batchSize` during one run of the loop does not
resize that run; a later loop entry observes the new binding.

Zero, fractional, undefined, and non-integer widths are errors. This keeps
batch boundaries predictable and avoids partial execution with an invalid
shape.

## Repetition

`(* body)` repeats without selecting a collection source. Read `*` as
“repeat this body,” not collection multiplication.

The test form is attached:

```sigils
?[boolean expression]
```

For an unlabeled repetition loop, true continues with the next instruction or
the next iteration as appropriate; false exits the current loop. The position
of the test determines the familiar control-flow shape.

### Pre-test repetition

Place the test first to get `while`-style behavior:

```sigils
0 ->x
(*?[x < 3]
  x !print
  x 1 + ->x
)
x
```

If the test is false on entry, the remaining body never runs. The example
prints `0`, `1`, and `2`, then leaves `x` bound to `3`.

### Shared-stack repetition

`(*| body)` repeats on the caller's live stack. Unlike `(* body)`, it has no
private loop stack, seed, carry, or return-count contract. Body operations
persist immediately, including stack consumption and structural boundary
movement:

```sigils
{:clearAll
  (*|
    |< <-
    ## ->remaining
    ?| ->hasBoundary
    ?[[remaining > 0] || hasBoundary]
  )
}
```

The loop still uses the normal repetition tests and labels. A false test or
body failure does not roll back effects already performed.

There is no cursor within a shared-stack loop. Every iteration sees the
current top, and every value the body pushes becomes part of the next
iteration's live stack. Accumulate output elsewhere when the transformed
values should not immediately become new input.

For example, double every value in one active segment:

```sigils
&:collections

| 1 2 3
| |< ->results
(*|
  # ->remaining
  ?[remaining > 0]
  ->value
  results value 2 * !collections:prepend ->results
)
|< <-
results <|
```

This leaves `2 4 6` on the stack. Each iteration removes one original value,
computes its replacement, and prepends that replacement to the bound results
array. The replacement never enters the live input segment.

The same pattern can zip adjacent stack values into tuples:

```sigils
&:collections

| 1 "a" 2 "b" 3 "c"
| |< ->pairs
(*|
  # ->remaining
  ?[remaining > 0]
  ->right ->left
  pairs left right , !collections:prepend ->pairs
)
|< <-
pairs
```

Because the top two values are `3` and `"c"` on the first iteration, the first
storage names them in reverse stack order: `->right` then `->left`. Prepending
the new pair restores bottom-to-top source order, producing:

```sigils
[(1, "a"), (2, "b"), (3, "c")]
```

This explicit accumulator pattern avoids a live loop accidentally processing
its own output. Runnable versions are available in
[Samples/SharedStack](../../Samples/SharedStack).

### Post-test repetition

Place the test last to get `do ... while`-style behavior:

```sigils
0 ->x
(*
  x !print
  x 1 + ->x
  ?[x < 3]
)
x
```

The body runs once before its first test. Even if the test is initially false,
that first body iteration has already executed.

### Mid-body checks

A test can appear anywhere:

```sigils
0 ->x
(*
  x 1 + ->x
  "before" !print
  ?[x < 3]
  "after" !print
)
x
```

When a test is false, work already performed remains, and the suffix of that
body is skipped. Tests are control-flow points, not transactions: there is no
rollback of output or binding writes.

The test must produce a boolean, and the boolean itself is not pushed into the
loop's carried working values.

## Labels provide targeted `continue`/`next`

An attached label names a repetition loop:

```sigils
0 ->n
(*:again
  n 1 + ->n
  ?[n < 3]:again
  n !print
  ?[.false]
)
```

While `n` is below three, the labeled test begins the next iteration and
skips the two later instructions. On the third iteration it falls through,
prints `3`, and the final unlabeled false test exits the loop.

`:name` after a loop test is the restart target. This is the equivalent of a
`continue` or `next` statement aimed at a particular enclosing loop. When the
test is true, execution skips the remainder of the current body and begins the
next iteration of that target loop.

A false labeled test simply falls through and executes the following
instruction; it does **not** exit or continue anything. This separation lets
the true path continue while the false path follows ordinary body flow.

For comparison:

```sigils
?[condition]
```

with no label continues when true and exits the current loop when false.

That unlabeled form is useful as the loop's stopping test. A labeled form is
useful for a positive continue condition, especially with nested loops.

Repetition loops can also initialize their private working stack once:

```sigils
(* 0;
  ?->current
  ?[current < 10]
  ?@0 1 +
)>1
```

The seed runs before the first test. Labeled and ordinary restarts execute the
body again without rerunning the seed.

Labels matter most when loops are nested:

```sigils
0 ->outer
(*:horizontal
  outer 1 + ->outer
  0 ->inner
  (*:vertical
    inner 1 + ->inner
    ?[outer < 3]:horizontal
    "inner done" !print
    ?[.false]
  )
  "outer done" !print
  ?[.false]
)
```

While `outer` is below three, the labeled test abandons the inner body and
restarts `horizontal` directly. It does not rewind increments or other
completed effects.

Labels identify loops, not lexical scopes. A labeled restart must target an
enclosing repetition loop in the same function.

## Library transformations

Most everyday transformations should use the library wrappers:

```sigils
items !collections:map%transform
items !collections:filter%predicate
items !collections:all%predicate
```

The wrappers give repeated operations a stable name while remaining
implemented as Sigils loops. They are conveniences, not special interpreter
magic. Their `%` callables are the same callback parameters introduced in
[functions and callbacks](04-functions.md): data enters the loop normally,
while the operation or predicate is attached separately.

For example, a basic map transformation is essentially:

```sigils
items (
  ->item
  item !transform
)>|
```

The library supplies the named contract and callback validation, but the
underlying mechanism is the same loop, carry, and function machinery covered
in this tutorial. Project-specific transformations are reasonable to write
directly when a named standard operation would hide important logic.

## Challenge: predict fixed carry

Predict the two values returned here:

```sigils
| 1 2 3 |< (
  ->x
  x
  x 10 *
)>2
```

<details>
<summary>Reveal the result and trace</summary>

The result is `3 30`.

Each iteration appends two values. `>2` discards older carry and retains only
the top pair for the next step:

```text
iteration 1: [1, 10]
iteration 2: [2, 20]     # the previous pair was pruned
iteration 3: [3, 30]
```

At completion, `>2` returns both retained values directly, so they are not
packaged into an array.

</details>

## Challenge: repair a reduction

Why does this fail, and what is the smallest change that makes it sum the
array?

```sigils
| 1 2 3 |< (+)>1
```

<details>
<summary>Reveal one answer</summary>

The first iteration contains only `1`, so `+` cannot find two operands. Add
an initializer that seeds the accumulator:

```sigils
| 1 2 3 |< (0; +)>1
```

The `0` exists before the first element arrives and is carried forward by
`>1`. The completed result is `6`.

</details>

## Challenge: reverse before batching

Predict the nested result:

```sigils
| 1 2 3 4 5 |< (<-2
  |<
)>|
```

<details>
<summary>Reveal the traversal</summary>

The result is:

```text
[[5, 4], [3, 2], [1]]
```

`-2` reverses the source traversal before grouping. It does not reverse each
batch after the batch has formed, which is why the first batch remains
`[5, 4]`, not `[4, 5]`.

</details>

## Go deeper

- [06.00 collection loops](../../Spec/TestCases/06.00-collection-loops.yml)
- [06.01 loop tests](../../Spec/TestCases/06.01-loop-tests.yml)
- [06.02 loop labels](../../Spec/TestCases/06.02-loop-labels.yml)
- [06.03 loop initial state](../../Spec/TestCases/06.03-loop-initial-state.yml)
- [06.04 loop batches](../../Spec/TestCases/06.04-loop-batches.yml)
- [06.05 loop named widths](../../Spec/TestCases/06.05-loop-named-widths.yml)

Next: [recursion and carried state](07-recursion.md).
