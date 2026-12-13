# Records and Structs

- **invoice.sigils** — prepares ordinary records as line items, computes a
  total through a collection callback, uses an explicit optional field with a
  seed default, and shows direct method dispatch plus an explicit cast.
- **service-directory.sigils** — uses records as order-independent route keys,
  builds response records, and defaults a missing lookup.
- **route-manifest.sigils** — combines optional struct fields, cardinality,
  repetition-loop initialization, bracketed stack peeks, and computed sequence
  indexes to visit records according to a stored route order.
- **shapes.sigils** — reuses record shapes for a struct contract and function
  options, combines those shapes with declaration defaults, and prepares
  matching records as named struct values.

Run them with:

```sh
bin/sigils Samples/RecordsAndStructs/invoice.sigils
bin/sigils Samples/RecordsAndStructs/service-directory.sigils
bin/sigils Samples/RecordsAndStructs/route-manifest.sigils
bin/sigils Samples/RecordsAndStructs/shapes.sigils
```

The invoice prints:

```text
Invoice
Pens x3: 375 cents (office)
Notebook x1: 525 cents (general)
Folders x2: 400 cents (office)
Total: 1300 cents
Source category: office
Cast category lookup: office
```

The service directory prints:

```text
200 ok
202 queued
404 not found
Equivalent route keys: .true
```

The route manifest prints:

```text
Depot / south / 20m
Library / north / 15m
Park / west / 8m
Market / east / 12m
Visited 4 stops
```

The shapes sample prints:

```text
Order 42: Seattle, WA 98101
Standard expedited: .false
Order 7: Portland, OR 97205
Express expedited: .true
```

`route-manifest.sigils` also calls out two easy-to-miss rules inline:

- `#order` reads the stored array's cardinality; it does not put `order` on the
  stack.
- Inside the selector expression, `?@1` reads the iterator below the temporary
  array copy pushed by `order`. The `- 0` keeps the brackets as a numeric
  expression instead of single-operand boolean coercion.
