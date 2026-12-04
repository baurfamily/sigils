# 10. Upcoming composite forms

This chapter reserves the next part of the tutorial without implying that any
syntax below is confirmed.

## Overview

This chapter previews the planned design space for tuples, records, structured
arguments, callable dispatch, interpolation, mutable values, and asynchronous
execution.

## Tuples

Tuples should eventually represent a fixed heterogeneous group without using
the runtime stack as temporary storage. Open questions include:

- zero- and one-element syntax;
- element evaluation order;
- indexing and destructuring;
- relationship to `@(start, width)` selector syntax;
- tuple versus array operations.

## Records and structs

Records may provide named secondary fields:

```sigils
source !strings:contains<<needle: "x">>
```

The primary receiver stays on the stack. The inline record supplies named
secondary arguments.

Future work must decide construction, field access, copying, defaults,
privacy, and type behavior before defining this syntax.

## Structured call arguments

The likely long-term call channels are:

1. ordinary stack inputs;
2. attached `%` callbacks;
3. named `<<...>>` secondary arguments.

Keep these visually and semantically distinct.

## Multiple callable clauses

A later binding model may hold more than one clause:

- different arity
- callback presence
- option shape
- value pattern
- runtime type

No dispatch, rebinding, or overload behavior is implemented yet.

## String interpolation

The reserved direction is:

```sigils
$"Hello, {name}."
```

It remains open whether embedded braces allow calls, what each value renders
as, how braces escape, and how failure atomicity works.

## Async and mutable values

Async scheduling, promises, mutable objects, and value/reference-copy rules
also remain outside the current language tutorial.

## Challenge: spot the compatibility seam

Imagine adding this call:

```sigils
source !strings:contains<<needle: "x">>
```

without removing:

```sigils
source "x" !strings:contains
```

What must the parser be able to distinguish?

<details>
<summary>Reveal the proposed channels</summary>

It must distinguish:

- the primary stack input `source`;
- ordinary secondary stack values in the legacy form;
- attached `<<...>>` named arguments;
- attached `%...` callback values.

Keeping those channels distinct is what could let new named-argument syntax
coexist with current receiver-first calls.

</details>

## Go deeper

- [String design notes](../../Spec/strings.md)
- [Implementation plan](../../PLAN.md)

Return to the [tutorial index](README.md) or use the
[quick reference](../Reference/README.md) while the next chapters are being
designed.
