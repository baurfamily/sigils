# 10. Composite values and upcoming forms

This chapter distinguishes implemented tuple behavior from the composite forms
still under design.

## Overview

This chapter covers current tuples and previews records, structured arguments,
callable dispatch, mutable values, and asynchronous execution.

## Tuples

Tuples are immutable ordered snapshots:

```sigils
()                    # empty tuple
(1)                   # singleton
(1, "two", .true)     # fixed heterogeneous value
1 2 ,                 # constructs (1, 2)
```

Comma splices tuple operands one level. Tuple `^` materializes an array, and
`^@` or `^@(start, width)` selects from it. Recursive equality and vector-style
arithmetic are supported:

```sigils
(1, 2) (3, 4) +  # (4, 6)
(1, 2) 3 *       # (3, 6)
(1, 2) (3, 4) *  # 11, a flat dot product
```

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
