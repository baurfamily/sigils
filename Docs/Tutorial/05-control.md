# 5. Decisions and defaults

## Overview

This chapter covers boolean literals, postfix comparisons, bracketed
expressions, first-match conditionals, short-circuit logic, and lazy defaults.

## Dot values

`.true`, `.false`, and `.null` are canonical builtin enum cases. `Boolean`
contains `.false` and `.true`; `NullValue` contains `.null`.

Other dot names are first-class symbols:

```sigils
.get
."get"
.(input)
```

`.get` and `."get"` construct the same symbol. `.(input)` explicitly converts a
string expression into a symbol. `.get` never indirectly reads a binding named
`get`.

## Comparisons are postfix

Like arithmetic, comparisons act on the two existing top values:

```sigils
3 1 <
```

The stack begins with `3 1`, the `<` consumes both values, and the result is
the boolean `.false`. The available postfix comparisons are:

```sigils
<  <=  >  >=  ==  <>
```

Ordering comparisons require numbers. Equality also supports immutable
composite values, including tuples, records, and same-type structs. `<>` is
inequality:

```sigils
99 10 20 <=
```

leaves `99 .true`.

This form is useful when the operands are already on the stack or when the
comparison result itself should remain there for later use.

## `[]` isolates an expression

Brackets express the same comparison in a self-contained, infix form:

```sigils
[age >= 18]
[[x <> 0] && [y > 10]]
```

The comparison consumes no values from the caller stack: operands are
evaluated inside the brackets, and exactly one result is pushed. This is useful
for conditions and compound expressions because intermediate values do not
leak into surrounding stack data.

The two forms therefore answer different layout needs:

- `3 1 <` operates on values already present on the stack;
- `[3 < 1]` describes an expression whose operands and result remain isolated
  from it.

A single operand explicitly coerces:

```sigils
[0]       // false
[7]       // true
["text"]  // true
[.null]   // false
```

Only boolean, number, string, and null values have specialized scalar truth
rules. Every other existing value—including empty arrays, empty tuples, and
empty records—coerces true. Use emptiness helpers when cardinality matters.

Nested brackets replace precedence. They are not general instruction blocks,
and calls are not yet allowed inside them.

## `(? ... )` selects a branch

The question opener selects one branch. Braced branches are callable values,
not implicit statement blocks:

```sigils
(?
  [score < 0] { "invalid" !print }
  [score < 70] { "retry" !print }
  { "pass" !print }
 )
```

The first true branch produces its closure on the stack. Later conditions and
bodies remain unevaluated. Nothing inside the selected closure has run yet.

The result can be stored and invoked explicitly:

```sigils
(? [score >= 70] { "pass" } { "retry" }) ->message
!message !print
```

Or each branch can invoke its closure as part of that selected branch:

```sigils
(?
  [score < 0] !{ "invalid" !print }
  [score < 70] !{ "retry" !print }
  !{ "pass" !print }
)
```

That leading `!` belongs to each branch call. It is not part of the `(?`
opener.

## `!(? ... )` is an invocation shortcut

If a selected branch produces exactly one callable and the intended next step
is always to invoke it, `!(? ... )` combines selection and invocation:

```sigils
!(?
  [score < 0] { "invalid" !print }
  [score < 70] { "retry" !print }
  { "pass" !print }
)
```

Here the leading `!` is the ordinary invocation sigil applied to the callable
returned by the conditional. It is not a separate conditional token, and the
selected value must be callable.

### Direct gates execute without a closure

A conditional with one unbraced branch executes its remaining instructions
directly in the surrounding scope:

```sigils
0 ->answer
(? [.true]
  5 ->answer
  answer !print
)
```

This is not a statement block disguised as a closure. There is no newly
invoked function and no private scope: the `->answer` write replaces the
surrounding binding, and execution then continues normally. A false
single-branch gate executes none of its body.

Because an unbraced gate runs all remaining instructions through the closing
`)`, it is for this direct one-condition/one-body form. For then/else behavior,
use braced callable branches as shown above.

## Existence checks and `unless`

Prefix a binding, scoped binding, or dot field with `?` to test whether it
exists without reading it as a condition value:

```sigils
?optional
?person.age
?::globalSetting
```

The result is boolean. A present `.null` or `.false` value still exists.
Missing bindings and fields return `.false`. Computed record keys use `^?`:

```sigils
person^?"age"
person^?key
```

`(?! ...)` is the inverse selection form of `(? ...)`. The first branch runs
when the condition is false:

```sigils
!(?! ?age { "some" } { age })
```

It supports the same closure, direct-gate, and conditional-chain forms as
ordinary conditionals.

## `~` fills what is missing

Programs often need a fallback when an operation yields `.null` or the current
stack segment has no value: an optional setting, an absent collection element,
or a failed numeric operation may need a useful default before execution can
continue. `~` places that choice next to the value that may be missing.

Think of `~` as a soft fallback rather than a replacement for every false value:

```sigils
.null ~7
```

It replaces null or fills an empty current segment. It does **not** replace
zero, `.false`, `""`, or an empty array. An undefined left-hand binding is also
defaultable when `~` is attached:

```sigils
missing~"fallback"
```

Without an attached fallback, an ordinary missing reference remains an
`undefined-variable` error.

Fallbacks are lazy:

```sigils
{makeDefault<0 7 }>1
.null ~makeDefault
5 ~missing
```

The right operand is evaluated only when the left side needs a replacement.
If it produces a callable, that callable runs once on an isolated empty stack.
Non-callable values are used directly. A direct anonymous function uses the
same rule:

```sigils
.null ~{ 7 }
```

Attachment follows the same postfix pattern as callbacks and storage:
whitespace may appear before `~`, but not between `~` and its right operand.
Thus `value ~fallback` is valid, while `value ~ fallback` is not. Newlines do
not relax that RHS attachment rule.

To keep a callable as the replacement value, wrap it in a callable whose
result is the desired function. The returned callable is not invoked again:

```sigils
{defaultAction<0 "ready" }>1
.null ~{ defaultAction } ->action
!action !print
```

Prefixing the fallback operand with `!` requests an immediate invocation:

```sigils
5 ~!prepareDefault
```

`prepareDefault` runs when the instruction reaches it, before `~` decides
whether `5` needs replacing. Its result becomes the fallback value. This
eager interpretation is currently experimental.

## `$` recovers from failure

Unlike `~`, `$` handles an operation failure rather than null or an empty
segment. Attach a literal replacement directly to a call:

```sigils
"not a number" !numbers:parse$0
```

The replacement is lazy and is used only if the call fails. A callable
recovery receives the structured error as its one private input:

```sigils
value !lookup${<1
  ->error
  error.context.value
}>1
```

A successful handler satisfies the failed call's output contract. The failed
call does not resume inside its function; execution continues after the call at
which the error was handled.

The same suffix applies directly to named struct construction:

```sigils
Order#match.named$.null
```

If record validation or the struct seed fails, the constructor produces `.null`
instead. A callable constructor recovery works the same way:

```sigils
Order#match.named${<1
  ->error
  error.type
}>1
```

Recovery follows the same attachment pattern. Whitespace may appear before `$`,
but `$` must be contiguous with its recovery operand. For example,
`!lookup $recover` is attached recovery, while `!lookup $ recover` is not.
Keeping the full clause attached is what makes the preceding `$` a recovery
suffix rather than a later registration.

Custom errors declare the shape of their writable context:

```sigils
{$order-lookup-failure<#(order_id:integer)}

!$order-lookup-failure#(order_id: id)
```

The runtime supplies read-only `type`, `message`, `source`, `line`, and `column`
fields. User data belongs in the typed `context` record:

```sigils
error.type
error.message
error.context.order_id
```

Built-in error identifiers can be raised directly without a custom declaration.
`message` is required; every other supplied field becomes writable context:

```sigils
!$argument-error#(
  message: "count must be nonnegative",
  count: count
)
```

The result preserves the standard `argument-error` identifier while exposing
`error.message` and `error.context.count`. Custom identifiers still require a
matching declaration.

A handler can be registered lexically with `%`:

```sigils
$order-lookup-failure%recoverOrder
$stack-underflow%5
```

A registration accepts either a callable or one raw replacement value. Callable
handlers receive the error; literal handlers ignore it. Registration is the
intentional attachment exception: `$type%handler` is a single contiguous chain.
Whitespace may occur before `$type`, but not between `$type`, `%`, and the
handler token.

Use an attached recovery boundary to make registrations temporary:

```sigils
($argument-error%recoverArgument $type-error%7
  "bad" !numbers:parse
  otherWork
)
```

`($` is an attached opener. Registrations are collected for the whole boundary,
including registrations later in the body, then expire at `)`. The boundary
does not create a variable scope or roll back the stack. Recovery replaces only
the failed invocation's result, and execution continues after that invocation.

The compact catch-all form is:

```sigils
($*%recoverAny
  riskyWork
)
```

Stand-alone `$*%recoverAny` is intentionally invalid because it would create an
unbounded generic registration. `$type%handler` at an ordinary lexical scope is
still valid, and imported runes do not register their handlers in the importer
automatically. A recovery directly attached to an invocation is nearer than a
scoped or lexical registration.

As with `~`, a named callable operand is resolved and invoked only after a
failure:

```sigils
value !lookup$recover
```

`$!prepareRecovery` invokes eagerly when read and attaches its result as the
raw recovery value. This differs from `$recover`, which receives the
structured error only if the operation fails. The eager behavior remains
experimental.

For handler types and failure details, see
[05.03 error recovery](../../Spec/TestCases/05.03-error-recovery.yml).

## Try it

```sigils
0 ->count
(? [count == 0] { "empty" } { "nonempty" }) ->label
!label !print
```

## Challenge: fix the result type

This code looks like a reasonable string check, but fails:

```sigils
"hello" ->word
(? word { "found" } { "missing" })
```

Why, and what is the smallest fix?

<details>
<summary>Reveal one answer</summary>

Conditions require booleans. A bare string is not implicitly converted for a
conditional. Use explicit coercion:

```sigils
(? [word] { "found" } { "missing" })
```

Then the empty string is false and a nonempty string is true.

This fixes the condition's type, but the braced branch still produces a
closure. If the apparent intent is to execute that message-producing branch
immediately, invoke the conditional result:

```sigils
!(? [word] { "found" } { "missing" })
```

Without the leading `!`, store the closure with `->result` and invoke it later
with `!result`. Both are valid; syntax does not infer that producing a closure
meant to run it.

</details>

## Go deeper

- [05.00 booleans](../../Spec/TestCases/05.00-booleans.yml)
- [05.01 flow control](../../Spec/TestCases/05.01-flow-control.yml)
- [05.02 defaults](../../Spec/TestCases/05.02-defaults.yml)
- [05.04 existence checks](../../Spec/TestCases/05.04-existence-checks.yml)
- [05.05 unless flow control](../../Spec/TestCases/05.05-unless-flow-control.yml)

Next: [loops and transformations](06-loops.md).
