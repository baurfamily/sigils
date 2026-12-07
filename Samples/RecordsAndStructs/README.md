# Records and Structs

- **invoice.sigils** — prepares ordinary records as line items, computes a
  total through a collection callback, uses an explicit optional field with a
  seed default, and shows direct method dispatch plus an explicit cast.
- **service-directory.sigils** — uses records as order-independent route keys,
  builds response records, and defaults a missing lookup.

Run them with:

```sh
bin/sigils Samples/RecordsAndStructs/invoice.sigils
bin/sigils Samples/RecordsAndStructs/service-directory.sigils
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
