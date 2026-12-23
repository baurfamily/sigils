# 2. Bindings and stack access

## Overview

This chapter covers named bindings, consuming versus copied storage, indexed
stack access, value snapshots, and the boundary rules that protect caller data.

## `->` pushes into a name

`->x` visually points the current top value into the binding:

```sigils
42 ->answer
answer
```

The stored value is consumed from the stack. The destination must be attached:
`-> answer` is an error.

Attachment is one-sided: whitespace may precede the postfix operator, but not
separate it from the destination token. Newlines follow the same rule:

```sigils
5
->x   // valid

5 ->
x     // error: the destination is detached
```

Reading `answer` pushes a value snapshot:

```sigils
5 ->x
x 8 ->x
x
```

This leaves `5 8`; reads do not create references.

## `?->` asks for a copy

The question mark means “inspect rather than take”:

```sigils
99 5 ?->x
```

The stack remains `99 5`, and `x` receives `5`.

## `<-` discards or supplies one value

Use the self-contained `<-` operator when a value should be consumed without
creating a binding:

```sigils
1 2 3 <-
```

This leaves `1 2`. `<-` is not a storage destination and its two characters
must be contiguous. At a loop opener, `<-N` retains its existing negative batch
width meaning; elsewhere it is the ordinary discard instruction.

Inside a value expression, `<-` instead supplies the consumed value to that
expression:

```sigils
1 2 #(two: <-, one: <-)
```

Fields are evaluated from left to right, so this produces
`#(two: 2, one: 1)` and leaves no source values.

## `@` means “at”

`@index` moves an existing stack entry to the top:

```sigils
10 20 30 @2
```

`0` is the top, `1` is the next value down, and negative indexes address
entries upward from the bottom. After `@2`, the stack is `20 30 10`.

`?@index` is the non-consuming counterpart:

```sigils
10 20 30 ?@2
```

leaves `10 20 30 10`.

The `@` mnemonic is direct: select the value **at** a position.
An index may also be computed with an attached bracketed expression:

```sigils
2 ->depth
10 20 30 @[depth - 1]
```

## Supplying values from the stack

Records, tuples, bracketed expressions, struct inputs, shape hydration, and
attached option records accept stack values as ordinary operands. `@index`
reads from one snapshot of the stack at the start of the value expression:

```sigils
1 2 #(two: @0, one: @1)
```

This leaves one record with `two` set to `2` and `one` set to `1`. Repeated
selectors are allowed, and every source position named by a consuming `@`
disappears once after the complete expression succeeds:

```sigils
1 #(left: @0, right: @0)
```

`?@index` reads from the same snapshot without consuming that position:

```sigils
1 2 [?@0 + ?@1]
```

This leaves `1 2 3`.

`<-` is the sequential alternative. Each operand consumes the current top from
the expression snapshot in source order:

```sigils
1 2 [<- + <-]
```

The result is `3`. A single value expression cannot mix `<-` with `@` or `?@`;
the parser reports `mixed-stack-operand-styles` instead of choosing an
order-dependent interpretation. Construction is atomic: failed evaluation,
hydration, bounds checking, or type checking leaves all source stack values in
place.

## Boundaries protect stack access

`@` cannot cross a structural boundary. This prevents a helper from reaching
silently into caller data that it was not given.

## Failure rule

Invalid or out-of-range access preserves the existing stack. A failed
instruction should not consume its source merely while reporting the mistake.

## Challenge: move versus copy

What remains on the stack here?

```sigils
10 20 30
?@1
@1
```

<details>
<summary>Reveal the two steps</summary>

After `?@1`, the stack is:

```text
[10, 20, 30, 20]
```

After `@1`, index 1 now selects the `30` immediately below the top `20`, and
moves it:

```text
[10, 20, 20, 30]
```

The copy from the first operation becomes part of the stack and changes the
coordinates observed by the second.

</details>

## Go deeper

- [02.00 variable storage](../../Spec/TestCases/02.00-variable-storage.yml)
- [02.01 peeking](../../Spec/TestCases/02.01-peeking.yml)
- [02.02 stack reading](../../Spec/TestCases/02.02-stack-reading.yml)
- [02.03 stack replacement](../../Spec/TestCases/02.03-stack-replacement.yml)
- [02.04 stack insertion](../../Spec/TestCases/02.04-stack-insertion.yml)
- [02.06 stack value input](../../Spec/TestCases/02.06-stack-value-input.yml)

Next: [boundaries, arrays, and sequences](03-collections.md).
