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

## Boundaries protect stack access

`@` cannot cross a structural boundary. This prevents a helper from reaching
silently into caller data that it was not given.

## Failure rule

Invalid or out-of-range access preserves the existing stack. A failed
instruction should not consume its source merely while reporting the mistake.

## Go deeper

- [02.00 variable storage](../../Spec/TestCases/02.00-variable-storage.yml)
- [02.01 peeking](../../Spec/TestCases/02.01-peeking.yml)
- [02.02 stack reading](../../Spec/TestCases/02.02-stack-reading.yml)
- [02.03 stack replacement](../../Spec/TestCases/02.03-stack-replacement.yml)
- [02.04 stack insertion](../../Spec/TestCases/02.04-stack-insertion.yml)

Next: [boundaries, arrays, and sequences](03-collections.md).
