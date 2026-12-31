# 11. Composite values

This chapter covers tuples, records, shapes, structs, and structured calls.

## Overview

Tuples and records are immutable values, shapes describe reusable field
contracts, and structs add named contracts and methods.

## Tuples

Tuples are immutable ordered snapshots:

```sigils
()                    // empty tuple
(1)                   // singleton
(1, "two", .true)     // fixed heterogeneous value
1 2 ,                 // constructs (1, 2)
```

Comma splices tuple operands one level. Tuple `^` materializes an array, and
`^@` or `^@(start, width)` selects from it. Recursive equality and vector-style
arithmetic are supported:

```sigils
(1, 2) (3, 4) +  // (4, 6)
(1, 2) 3 *       // (3, 6)
(1, 2) (3, 4) *  // 11, a flat dot product
```

## Anonymous records

Records are immutable values with keys and values:

```sigils
"Ada" ->name
#(name, age: 36) ->person
person.name              // "Ada"
person^@"age"            // 36
```

`name` is shorthand for `name: name`: the key is the string `"name"` and the
value is read from the binding. Fields are separated by commas; duplicate keys
are errors. Values can include other records, tuples, and bound arrays. Numeric,
boolean, null, tuple, and record literals can also be keys.

```sigils
| 10 20 30 |<^@1           // sequence position 1: 20
#(1: "one", 0: "zero")^@1  // numeric key 1: "one", not the second field

| 10 20 30 40 |<^@(1, 2)   // sequence slice: [20, 30]
#((1, 2): "point")^@(1, 2) // tuple key: "point"
```

For records, dot access is strict: a missing field raises `undefined-field`.
Computed `^@` lookup instead returns `.null` for a missing key, so
`person^@"age" ~18` can supply a default. The same default also replaces an
explicitly stored `.null`. In contrast, `person.age ~18` still fails if `age`
is absent, before `~` runs.

Record equality and hashing ignore field order, and records can themselves be
keys. Implementations may respect construction order, but it is not guaranteed;
a numeric selector does not access a field by position. Bare `^` on records
is not supported.

## Record shapes

A `#<(...)` literal constructs a reusable shape. A shape resolves its type
values when it is created, and can be attached to either a struct contract or a
function's option contract:

```sigils
#<(city:string, region:string) ->AddressFields

{#Address<AddressFields~#(region: "WA")}

#<(billing:Address, express:boolean) ->InvoiceOptions

{ship#InvoiceOptions~#(express: .false)<1
  ->orderNumber
  #(order: orderNumber, city: billing.city, express: express)
}>1

42 !ship#(billing: #(city: "Seattle"))
```

The result is the ordinary record
`#(order: 42, city: "Seattle", express: .false)`.

`AddressFields` describes completed `Address` values. The declaration's
`~#(region: "WA")` overlay allows a construction record to omit `region`; the
default is added before validation completes. Similarly, `InvoiceOptions`
requires `billing` and `express` in the prepared option record, while the
`ship` declaration supplies a default for `express`.

The source record `#(city: "Seattle")` does not itself conform to
`AddressFields`, but the constructor completes it with the declaration
default. The resulting `Address` value does conform. Passing an ordinary
matching record where an `Address` is required prepares a typed value of that
struct without changing the source record.

To publish a shape from a rune library, store it with the root export marker:

```sigils
#<(
  method:string,
  target:string,
  path:string,
  query:string,
  version:string,
  headers:,
  body:,
  text:,
  remote:
) ->:RequestShape
```

`->RequestShape` would create a private local binding. `->:RequestShape` at a
rune's root additionally adds the shape to the module's export table. After
the module is imported, callers can read the shape, use it for hydration, or
test a record without knowing its implementation:

```sigils
&:http

http:server:RequestShape
candidate ?#http:server:RequestShape
candidate !http:server:RequestShape
```

The first expression reads the contract as a value. `?#Shape` returns a
boolean reporting whether the receiver conforms. `!Shape` hydrates an ordinary
record: required fields are checked, defaults and converters run, undeclared
fields are dropped, and an ordinary record is returned.

Shape fields use `field:type` for required fields and `~field:type` for
optional fields. A trailing colon, as in `metadata:`, accepts any present value;
defaults belong to declarations in a separate `~#(...)` overlay rather than to
the reusable shape itself.

Records and shapes can be composed with spread entries:

```sigils
#(method: "GET", path: "/orders") ->baseRequest
#(...baseRequest, path: "/archive")

#<(method:string, path:string) ->RouteFields
#<(...RouteFields, authenticated:boolean) ->AuthenticatedRouteFields
```

Spread entries are comma-separated and compose from left to right. A later
spread or explicit entry replaces an earlier field with the same name. The
source remains unchanged. Record spread accepts ordinary records and struct
values; spreading a struct copies its stored fields into an ordinary record and
does not retain its type identity or methods. Shape spread accepts shape values,
including qualified module exports.

Explicit duplicate keys written twice in one record literal remain errors.
An override introduced by spread is allowed:

```sigils
#(...baseRequest, path: "/archive")
```

Shape field types use the same primitive type and named-struct references as
other contracts. A shape itself is not a field type, so a nested record is
declared `remote:` (for any value) unless it has a named struct contract.
Resolve imported types before declaring a shape that references them; shape
literals capture their type values when they are evaluated.

**Optional does not mean defaulted.** `~prefix:string` permits the input key to
be omitted and does not choose a value for the missing key. Omitted optional
shape fields, struct fields, and function or method options remain absent.
Inside a function or method, `?prefix` distinguishes absence from a supplied
value; reading `prefix` directly raises `undefined-variable`.

Give the option an explicit default when omission should succeed:

```sigils
{:report#(prefix:string~"")<0
  (? [prefix] prefix !print)
}>0
```

`!report` now binds the empty string. With `~prefix:string` alone, no implicit
default—including `.null`—is supplied.

An individual shape field can compose an input fallback, converter, converter
result fallback, and policy-wide error recovery:

```sigils
#<(
  number:integer
    ~0
    %numbers:parse
    ~-1
    $-2
)
```

The first `~0` supplies a missing or null input before conversion. `%`
converts a present wrong-type value. The second `~-1` replaces a `.null`
converter result. The terminal `$-2` recovers any thrown failure from the
complete hydration policy, including an input fallback thunk or converter
failure. The recovered value still has to satisfy `integer`.

## Structs

A struct names a field contract and can prepare omitted inputs in a seed:

```sigils
{#Mammal<#(sound:string, legs:integer~4, ~paws:integer)
  paws~legs ->paws
;
  {:report sound !print paws !print}
}

"Bark" ->sound
Mammal#(sound) ->dog
dog !report
```

The seed runs between the contract and `;`. Without a seed, the separator can
be omitted and the remaining body contains only method definitions. A prefix
`~` on a field name permits that key to be omitted, while a postfix `~4`
permits omission and supplies a default. Thus `~paws:integer` may remain
absent after the seed, while `legs:integer~4` supplies `4` before the seed runs.
Any omitted required typed field must be initialized before the seed finishes.
Omitted optional fields may remain absent in the completed struct. A bare
trailing `~` is invalid. `string`, `integer`, and `boolean` are supported field
types. A supplied `.null` is not a valid value for these types.

On a successful construction, `Mammal#(sound)` produces the same result as
`#(sound) !Mammal`. Likewise, if `attributes` is a bound record,
`Mammal#attributes` and `attributes !Mammal` produce the same typed value.
Both routes run the seed, construct a fresh value, and drop keys outside the
contract without changing the original record.

The forms are not identical failure-state shorthand. Attached construction
evaluates the record and cast as one atomic instruction, so validation failure
does not append the temporary record. Explicit `#(...) !Mammal` first pushes the
record, then casts it; if the cast fails, that record remains on a REPL stack.

Direct method dispatch can prepare a matching record without discarding its
extra keys. Methods see declared fields as read-only bindings and the prepared
receiver as `.self`. Assigning a field binding in a method raises
`immutable-struct-update`; seed assignments are allowed. A seed
runs whenever a conversion is needed, including repeated
calls on the original record. Calls on an already matching struct do not
re-run its seed. A supplied value of the wrong type raises `argument-error`;
a required uninitialized field after the seed raises `initialization-error`.

In a seed, `.self` reflects the current fields; omitted optional fields are
absent, and saved values remain snapshots. Optional absence does not prevent
calling a method. In seeds and methods, `.type` is the declaring type, and
`.type#(...)` constructs a new value of it. Both `.self` and `.type` raise
`invalid-context` elsewhere and are not implicitly captured by nested functions.

Same-type structs compare by completed fields.

### Methods and immutable updates

Methods that produce an updated struct can return it for the next operation
instead of changing the original. A method takes its receiver from the top of
the stack; its ordinary input contract applies to the remaining values. For
example, a collection method can update a running total and explicitly rebind it:

```sigils
{#TestStats<#(base:integer)
  {:collectScores<|
    |< (0; +)>1 ->total
    .type#(base: [base + total])
  }>1
}
TestStats#(base: 10) ->stats
```

```sigils
| 1 2 3 stats |!collectScores ->stats
| 4 5 stats |!collectScores ->stats
```

Each call consumes its marked score segment and returns a new value; any other
binding to an earlier value remains unchanged.

Methods can declare named options in an attached record contract:

```sigils
{#Result<#(score:integer)
  {:passes#(threshold:integer~75)<0 [score >= threshold] }>1
}
Result#(score: 80) !passes#(threshold: 90)
```

Options can use the primitive types or a named struct type. Unknown options
and option names that collide with fields are rejected. `!!method` calls a
sibling method on the current receiver; bare `!!` still calls the current
function recursively.

Methods may share a name when their option contracts differ:

```sigils
{#Orders<#(values:)
  {:find#(state:string)<0 "state match" }>1
  {:find#(customer:string)<0 "customer match" }>1
}

Orders#(values: items) !find#(state: "OR")
Orders#(values: items) !find#(customer: "Ada")
```

Dispatch uses the supplied record's field names and runtime value types.
Exact type matches are preferred when multiple contracts otherwise match. A
single matching contract can use its normal option converters. Local function
bindings keep lexical precedence; if no method contract matches, resolution
can also continue to an imported function. Multiple equally applicable methods
raise `ambiguous-call`; unmatched options raise `argument-error`.

Named functions and struct methods can add dispatch gates after their complete
signature:

```sigils
{route<1
  #/ ?@0.method:"GET", ?@0.path:"/profile" /
  "profile"
}>1

{route<1
  #/ ?@0.method:"GET", ?@0.path:/^\/users\/(?<name>\w+)$/ /
  name
}>1

{route<1
  "not found"
}>1
```

`?@` peeks the immutable private-input frame, so gate evaluation never consumes
the call's inputs. Equality criteria compare values or record fields. A regex
criterion requires a string and exposes named captures as body bindings.
Bracketed criteria are boolean predicates and may include conformance:

```sigils
{respond<2
  #/ [?@1 ?#Employee], [?@0 >= 200], [?@0 < 300] /
  "employee"
}>1
```

The gate is ANDed left to right. A false criterion skips the candidate and
short-circuits later criteria; an evaluation error propagates. This permits an
explicit shape guard before strict field access. Gate expressions cannot
invoke callables or consume stack values.

Bare gate criteria inspect prepared attached option values. A method gate can
also inspect its receiver through `.self`:

```sigils
{:handle#(mode:string)<1
  #/ mode:"GET", [.self.enabled] /
  ...
}>1
```

Contract matching happens before gates. The matching gate with the most
criteria wins; equal specificity raises `ambiguous-call`. Ungated declarations
have zero specificity and serve as fallbacks. If every gate fails and no
ungated or lexical/imported fallback resolves, dispatch raises
`dispatch-match-error`.

## Structured call arguments

Call channels are:

1. ordinary stack inputs;
2. options attached as `#(...)` records or `#binding`;
3. attached `%` callbacks.

Ordinary functions use the same option contract as methods:

```sigils
{report#(prefix:string~"info")<1
  ->message
  prefix ": " + message +
}>1

"ready" !report
"blocked" !report#(prefix: "warn")
```

The declaration order is `name`, attached `#(...)` options, then `<...>`
ordinary inputs. At a call site, ordinary inputs remain on the stack while
the attached record configures the callable.

Inside a function, `!!` retains its current prepared options. A recursive
call can attach another record to override only selected values:

```sigils
{count#(limit:integer, step:integer)<1
  ->n
  (? [n >= limit] n)
  (? [n < limit] n step + !!#(step: 1))
}>1
```

Here later recursive calls inherit `limit` and retain the overridden `step`.
An ordinary call still prepares a complete option record independently.

## Enums

A closed enum declares payload-free cases:

```sigils
{.RequestMethod<(.get, .post, .delete, .options, .head)}
```

Cases may declare all-or-none string raw values:

```sigils
{.RequestMethod<(
  .get: "GET",
  .post: "POST",
  .head: "HEAD",
  .options: "OPTIONS"
)}
```

Cases can be constructed explicitly with `RequestMethod.get`. An untyped
`.get` remains a symbol until an expected enum type coerces it:

```sigils
#<(method:RequestMethod, path:string) ->RequestShape
#(method: .get, path: "/orders") !RequestShape
```

The result contains `RequestMethod.get`; before hydration the record contains
the symbol `.get`. Symbols can also come from explicit string conversion:

```sigils
"get" ->input
#(method: .(input)) !RequestShape
```

For this raw-valued enum, `"GET" !RequestMethod` converts directly to
`RequestMethod.get`. `"get" !RequestMethod` does not: case-name lookup remains
explicit through `.( "get" )`. If the enum declares no raw values, its case
names are its implicit raw values, so `"get" !RequestMethod` is valid.

Symbols stringify as case names without the decorative dot. Typed enum values
stringify as their raw value, or as their case name when no raw mapping exists:

```sigils
.get !toString            // "get"
RequestMethod.get !toString // "GET"
```

The same-name rule for comparison is contextual. An untyped symbol can match a
case from either enum type, while two typed cases from different enum types are
unequal:

```sigils
{.TriBoolean<(.maybe)}
{.Decision<(.maybe)}

[.maybe == Decision.maybe]            // .true
[.maybe == TriBoolean.maybe]          // .true
[Decision.maybe == TriBoolean.maybe]  // .false
```

Direct enum invocation performs the same strict conversion explicitly:

```sigils
.maybe !TriBoolean
```

`Boolean.true`, `Boolean.false`, and `NullValue.null` are the typed builtin
representations of `.true`, `.false`, and `.null`. A symbol named `true` or
`false` is canonicalized to the corresponding Boolean case when explicitly
constructed from text.

## Distinguishing call channels

Sigils keeps structured and ordinary inputs distinct. Compare:

```sigils
source !strings:contains#(needle: "x")
```

without removing:

```sigils
source "x" !strings:contains
```

What must the parser be able to distinguish?

<details>
<summary>Reveal the channels</summary>

It must distinguish:

- the primary stack input `source`;
- ordinary secondary stack values in the legacy form;
- the attached `#(...)` option record;
- attached `%...` callback values.

Keeping those channels distinct lets option records coexist with current
receiver-first calls.

</details>

## Go deeper

- [String design notes](../../Spec/Brainstorming/strings.md)
- [11.00 tuples](../../Spec/TestCases/11.00-tuples.yml)
- [11.01 tuple vectors](../../Spec/TestCases/11.01-tuple-vectors.yml)
- [11.02 tuple construction](../../Spec/TestCases/11.02-tuple-construction.yml)
- [11.03 tuple sequences](../../Spec/TestCases/11.03-tuple-sequences.yml)
- [11.04 sequence slices](../../Spec/TestCases/11.04-sequence-slice-access.yml)
- [11.05 anonymous records](../../Spec/TestCases/11.05-anonymous-records.yml)
- [11.06 struct contracts](../../Spec/TestCases/11.06-struct-contracts.yml)
- [11.07 struct methods](../../Spec/TestCases/11.07-struct-method-calls.yml)
- [11.08 record shapes](../../Spec/TestCases/11.08-record-shapes.yml)
- [Implementation plan](../../PLAN.md)

Return to the [tutorial index](README.md) or use the
[quick reference](../Reference/README.md) for compact lookup.
