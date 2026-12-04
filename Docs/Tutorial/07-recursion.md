# 7. Recursion and carried state

## Overview

This chapter covers self invocation by callable identity, fresh recursive
locals, failure ownership, recursion limits, and choosing between loops and
recursion.

## `!!` means “this function again”

`!!` invokes the currently active callable by identity:

```sigils
{:factorial<1
  ->n
  (? [n <= 1] 1)
  (? [n > 1] n n 1 - !! *)
}>1
```

Double invocation marks the call as self-directed. It also works with stored
anonymous functions and aliases because it uses callable identity rather than
rebinding a name.

## State ownership

Each invocation gets fresh locals. Caller data arrives as stack inputs and is
governed by the normal private-function transfer rules.

Outside an active function, `!!` is `invalid-context`.

## Limits

General calls stop at 128 active frames. Recursive re-entry has an additional
16-frame guard. These are runtime safety limits, not algorithmic guarantees.
Tail-call optimization and explicit heap-backed frames are deferred.

## Choose loops or recursion deliberately

- use loops for practical linear iteration and carried state;
- use recursion for naturally recursive definitions and teaching examples;
- preserve tail versus non-tail behavior explicitly.

```sigils
| 1 2 3 4 5 |< (1; *)>1
```

is the loop-oriented factorial/reduction pattern, while `!!` expresses the
recursive definition.

## Challenge: find the missing base case

What happens with this function?

```sigils
{:countdown<1
  ->n
  n !print
  n 1 - !!
}>0
```

<details>
<summary>Reveal the problem</summary>

There is no branch that stops recursive re-entry. A positive input keeps
producing another call until the recursion guard reports a `type-error`.

One corrected form is:

```sigils
{:countdown<1
  ->n
  (? [n > 0]
    n !print
    n 1 - !!
  )
}>0
```

The direct gate supplies the base case by doing nothing at zero.

</details>

## Go deeper

- [07.00 recursion](../../Spec/TestCases/07.00-recursion.yml)

Next: [imports and libraries](08-libraries.md).
