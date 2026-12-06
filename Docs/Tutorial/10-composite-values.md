# 10. Composite values and upcoming forms

This chapter covers implemented tuples, records, and structs alongside
composite forms still under design.

## Overview

This chapter covers tuples, records, and structs and previews structured arguments,
callable dispatch, mutable values, and asynchronous execution.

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

## Structs

A struct names a field contract and can prepare omitted inputs in a seed:

```sigils
{#Mammal<#(sound:string, legs:integer~4, paws:integer~)
  paws~legs ->paws
;
  {:report sound !print paws !print}
}

"Bark" ->sound
Mammal#(sound) ->dog
dog !report
```

The seed runs between the contract and `;`. A postfix `~` permits an omitted
input, and `~4` supplies a default; any omitted typed field must be initialized
before the seed finishes. `string`, `integer`, and `boolean` are supported field
types. A supplied `.null` is not a valid value for these types.

`Mammal#(sound)` is shorthand for `#(sound) !Mammal`. If `attributes` is a
bound record, `Mammal#attributes` is shorthand for `attributes !Mammal`.
Explicit casting constructs a new typed value and drops keys outside the
contract; it does not change the original record.

Direct method dispatch can prepare a matching record without discarding its
extra keys. Methods see declared fields as bindings and the prepared receiver
as `self`; structs with methods cannot declare a field named `self`. A seed
runs whenever a conversion is needed, including repeated
calls on the original record. Calls on an already matching struct do not
re-run its seed. A supplied value of the wrong type raises `argument-error`;
an uninitialized field after the seed raises `initialization-error`.

Same-type structs compare by completed fields. Factory overloads, static
methods, and method collision rules remain under design.

## Structured call arguments

The possible long-term call channels are:

1. ordinary stack inputs;
2. attached `%` callbacks;
3. named `<<...>>` secondary arguments.

Keep these visually and semantically distinct.
The attached named-argument syntax is not implemented.

## Multiple callable clauses

A later binding model may hold more than one clause:

- different arity
- callback presence
- option shape
- value pattern
- runtime type

General callable overload and rebinding behavior is not implemented yet.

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
- [Anonymous record specs](../../Spec/TestCases/09.00-anonymous-records.yml)
- [Struct contract specs](../../Spec/TestCases/09.01-struct-contracts.yml)
- [Implementation plan](../../PLAN.md)

Return to the [tutorial index](README.md) or use the
[quick reference](../Reference/README.md) while the next chapters are being
designed.
