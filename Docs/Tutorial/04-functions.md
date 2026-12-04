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

`<|` accepts collection input; `>|` packages the remaining private stack.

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

Use `{:name ...}` rather than `{name ...}` to export a root function from a
rune.

## Scope

Bare names use a definition-time snapshot. `:name` reads the immediate
defining parent, and `::name` reads the lexical root. Corresponding writes use
`->:name` and `->::name`.

```sigils
{:makeCounter<1
  ->count
  {<0 :count 1 + ->:count :count }>1
}>1
```

This escaping closure retains live state through its explicit parent accesses.
Read it only after the simpler named/private contracts above; its compact
combination of closure creation and parent writes is intentionally denser.

## `%` attaches a callback

The percent sign reads visually as “per item” or “with this operation”:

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

Callbacks are not stack values at the call site. Missing, extra, non-callable,
or signature-incompatible callbacks fail before ordinary private inputs
transfer.

## Try it

```sigils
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
{square<1 @0 * }>1
```

It does **not** yield the same result. `<1` starts the private stack with one
value, and `@0` only moves that existing entry to the top. `*` still has one
operand. A correct compact version uses copied access:

```sigils
{square<1 ?@0 * }>1
```

Now the private stack is `[x, x]` before `*`.

A second equivalent form postpones naming until after construction:

```sigils
{<1 ?@0 * }>1 ->square
```

Here the body is an anonymous callable, then `->square` stores that callable in
the binding. The function contract and result are the same; the difference is
when and how the name becomes attached to the callable. Consider which form
lets the program construct a callable before deciding where to store it.

## Go deeper

- [04.00 functions](../../Spec/TestCases/04.00-functions.yml)
- [04.01 callbacks](../../Spec/TestCases/04.01-callbacks.yml)

Next: [decisions and defaults](05-control.md).
