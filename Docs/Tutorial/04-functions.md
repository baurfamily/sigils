# 4. Functions and callbacks

## Overview

This chapter introduces closures, private inputs and outputs, lexical capture,
export markers, callback attachment, and signature validation.

## Start with a named function

A named definition binds callable code so the program can invoke it later:

```sigils
{square<1
  ->x
  x x *
}>1

5 !square
```

Read the definition one piece at a time:

1. `{square` opens a callable and binds it to `square`.
2. `<1` takes one value from the caller into a private stack.
3. `->x` consumes that private value and stores it as `x`.
4. `x x *` pushes `x` twice, multiplies, and leaves the result on the
   function's private stack.
5. `}>1` closes the definition and says to return the top one private value.

The call follows the same model:

```sigils
5 !square
```

1. `5` is pushed on the caller's stack.
2. `!square` invokes the named callable.
3. `<1` transfers that `5` into the call.
4. The function returns its `25`.

The exclamation mark here means **call this named function**, not “print this.”

## Input and output contracts

The `<` and `>` form doors into and out of a function's private stack:

```sigils
{add<2
  +
}>1
```

- `<2` takes two caller values.
- The body runs on a private stack, without accidental access to unrelated
  caller values.
- `>1` returns the top one result.

For example:

```sigils
99 10 3 !add
```

returns `99 13`. The first caller value remains below because `add` requested
only the top two.

`?<2` copies rather than consumes the caller values:

```sigils
10 20 !{?<2 + }>1
```

leaves `10 20 30`.

## Collection inputs and outputs

`<|` changes the function's input model from an exact count to a collection
model. It receives values into a private stack, but the caller decides which
source supplies them:

```sigils
{sumAll<|
  |< (0; +)>1
}>1
```

This example uses a collection loop for the actual addition. The loop starts
with `0`, visits each private input, and carries the running sum; see
[loops and transformations](06-loops.md) for that mechanism. This section is
about how those values enter and leave the function.

With a plain call, the top caller value is the source:

```sigils
| 1 2 3 |>values
values !sumAll
```

The array is one caller value, but `<|` unpacks its elements into the
function's private stack. A non-array scalar becomes a one-element private
input. The unpacking is one level only, so nested arrays remain ordinary
elements.

The caller can instead select a live stack segment with `|!`:

```sigils
99 | 1 2 3 |!sumAll
```

Here `|!` consumes the values above the nearest boundary and gives those three
values to the private function. The earlier `99` remains protected.

So the same `<|` declaration accepts either:

- an array/scalar selected by ordinary `!`;
- a live stack segment selected by `|!`.

The return side is separate. Fixed `>N` always returns N ordinary values:

```sigils
| 1 2 3 |< !{<| @0 }>1
```

returns the selected private value as a scalar.

`>|` instead packages all remaining private values. The call form controls the
shape of that package:

```sigils
| 1 2 3 |< !{<| }>|
```

uses an ordinary call and returns one array `[1, 2, 3]`.

```sigils
99 | 1 2 3 |!{<| }>|
```

uses a segment call and returns a bounded segment, `99 | 1 2 3`. The packaging
is determined by the call form, not by whether the selected source happened
to arrive from an array.

The collection contracts therefore have two separate choices:

- the declaration chooses exact `<N` inputs or collection `<|` input;
- the call site chooses ordinary value input with `!` or segment input with
  `|!`;
- the declaration's `>N` or `>|` chooses fixed versus packaged output.

An empty array is valid collection input. An absent ordinary top value is not.
Segment calls may explicitly select an empty segment, including an empty
whole stack.

### Segment output checkpoint

When a `>|` function is called with `|!`, its output includes a fresh boundary,
even when empty. That boundary protects an empty result from merging with
earlier caller values:

```sigils
99 | |!{<| }>|
```

leaves `99 |`, and collecting only that result produces `99 []`.

## Anonymous callables

Once the named form is familiar, braces can also create an unnamed function
value:

```sigils
{<1 2 * }>1 ->double
5 !double
```

The callable is constructed and then stored by `->double`. The attached call
contract is the same as for `square`; only naming was moved to the storage
step.

An anonymous callable can also be invoked immediately:

```sigils
5 !{<1 2 * }>1
```

When working with runes (libraries), naming also controls what leaves that
library. See [imports and libraries](08-libraries.md) for the export rules.

## Scope

Bare names use a definition-time snapshot. `:name` reads the immediate
defining parent, and `::name` reads the lexical root. Corresponding writes use
`->:name` and `->::name`.

Functions are values, so a function can return another function. A useful
pattern is a factory: one call creates some private state, then returns a
callable that can update and read that state on later calls. This is why the
`makeCounter` example is worth studying:

```sigils
{:makeCounter<1
  ->count
  {<0 :count 1 + ->:count :count }>1
}>1
```

Calling `10 !makeCounter` returns a zero-input counter function. Store that
returned callable, then invoke it later:

```sigils
10 !makeCounter ->counter
!counter
!counter
```

The two later calls produce `11` and `12`. The returned function retains the
factory call's live `count` binding through the explicit parent writes.

This escaping closure retains live state through its explicit parent accesses.
Read it only after the simpler named/private contracts above; its compact
combination of closure creation and parent writes is intentionally denser.

## `%` attaches a callback

Some functions need another function in addition to ordinary data. A map needs
the operation to apply per item; a filter needs a predicate; a sort may need a
comparison function. This is a callable parameter, not another data value on
the input stack.

The `%` spelling visually reads as “per item” or “with this operation.” It
attaches a callable to a call:

```sigils
items !collections:map%{<1 2 * }>1
```

The function declaration names and checks the callback contract:

```sigils
{:apply<1 %operation<1>1
  !operation
}>1
```

`%operation<1>1` means the attached callback consumes one and returns one.
The call-site `%` stays attached:

```sigils
5 !apply%{<1 3 * }>1
```

Callback attachment follows the language-wide postfix rule. Whitespace may
separate the call from `%`, but `%` must be contiguous with its callable:

```sigils
5 !apply %namedCallback
```

Here `%namedCallback` attaches to the preceding call. `!apply % namedCallback`
does not; the detached `%` is modulo syntax.

Callbacks are not ordinary stack inputs at the call site. The declaration
`%operation<1>1` says `apply` requires a callback named `operation` whose
contract is one input and one output. Missing, extra, non-callable, or
signature-incompatible callbacks fail before ordinary private inputs transfer.

## Try it

```sigils
&:collections
{offset<1 ->x x 10 + }>1
| 1 2 3 |< !collections:map%offset
```

## Challenge: what was hidden in `square`?

The earlier named function used a binding:

```sigils
{square<1
  ->x
  x x *
}>1
```

Can you see why this yields the same result?

```sigils
{square<1 ?@0 * }>1
```

`<1` starts the private stack with one value. `?@0` copies that top value, so
the private stack is `[x, x]` before `*`.

Why must this use `?@0` rather than `@0`? Because `@0` moves the selected
entry to the top; it does not copy it. With only one entry, `@0` still leaves
only one operand for `*`.

A second equivalent form postpones naming until after construction:

```sigils
{<1 ?@0 * }>1 ->square
```

Here the body is an anonymous callable, then `->square` stores that callable in
the binding. The function contract and result are the same as the named
declaration; the difference is syntactic rather than behavioral.

## Go deeper

- [04.00 functions](../../Spec/TestCases/04.00-functions.yml)
- [04.01 callbacks](../../Spec/TestCases/04.01-callbacks.yml)

Next: [decisions and defaults](05-control.md).
