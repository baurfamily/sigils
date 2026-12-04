# 4. Functions and callbacks

## Overview

This chapter introduces closures, private inputs and outputs, lexical capture,
export markers, callback attachment, and signature validation.

## Braces capture a callable

`{ ... }` wraps code so it can be invoked later:

```sigils
{<1 2 * }>1 ->double
5 !double
```

The attached `!` invokes that callable.

A bare identifier form binds directly:

```sigils
{square<1
  ->x
  x x *
}>1
```

Use `{:name ...}` to export a function from the root of a rune.

## Private input and output contracts

The `<` and `>` act as doors into and out of a function's private stack:

```sigils
{add<2
  +
}>1
```

- `<2` takes two caller values.
- The body works on a private stack.
- `>1` returns the top one result.

`?<2` copies rather than consumes the caller values:

```sigils
10 20 !{?<2 + }>1
```

leaves `10 20 30`.

`<|` accepts collection input; `>|` packages the remaining private stack.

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

## Go deeper

- [04.00 functions](../../Spec/TestCases/04.00-functions.yml)
- [04.01 callbacks](../../Spec/TestCases/04.01-callbacks.yml)

Next: [decisions and defaults](05-control.md).
