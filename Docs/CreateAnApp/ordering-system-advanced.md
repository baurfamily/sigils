# Extend the Ordering System

This walkthrough continues
[Build an Ordering System](ordering-system.md). It assumes the first
tutorial's application is working:

- orders are parsed into `Order` values;
- `Orders` filters by state or destination;
- matches are sorted before display;
- statistics are calculated from the aggregate;
- the menu uses numbered tuple choices.

The goal now is to evolve the preserved
[`OrderingSystemTutorial1`](../../Samples/OrderingSystemTutorial1) endpoint into the current
[`Samples/OrderingSystem`](../../Samples/OrderingSystem): a more tolerant
parser, a self-maintaining aggregate, overloaded lookup methods, partial
customer matching, order creation, and a record-based menu.

Before reading the implementation, use the project brief below as a design
exercise. Sketch how the existing application could satisfy it, including the
types, state boundaries, parser behavior, and failure cases you would introduce.
There is more than one valid design. The walkthrough that follows is one way
to implement the brief.

## Project brief: make the ordering tool useful in daily operation

### Business context

The first version proves that an order file can be parsed, searched, and
summarized. The next version is intended for a person repeatedly using the
tool during an operating day. They should be able to find orders in the same
ways they describe them, add a new order without editing the source file, and
continue after a harmlessly malformed input line.

### User outcomes

The evolved application should let an operator:

- **O1:** choose actions with memorable letters rather than menu numbers;
- **O2:** find all orders from a state;
- **O3:** find orders whose customer name contains an entered fragment;
- **O4:** find one order by its order number;
- **O5:** view aggregate order statistics;
- **O6:** add a new order from a comma-separated prompt;
- **O7:** return to the menu after a completed action or invalid menu choice;
- **O8:** quit cleanly.

### Behavior requirements

- **R1:** Existing order lines continue to parse in their current pipe-delimited
  format.
- **R2:** The hand-entered format intentionally omits the order number.
- **R3:** Newly created orders receive a number that does not collide with an existing
  order.
- **R4:** A malformed line in an input file should be skipped without preventing valid
  later lines from loading.
- **R5:** Customer search should be case-insensitive and accept a partial name.
- **R6:** State, customer, and ID lookup should feel like variants of one lookup
  operation without forcing callers to know unrelated implementation details.
- **R7:** Filtered collections should remain ordered by order number.
- **R8:** The application should preserve its updated in-memory collection when the
  operator returns from the add-order action to another menu action.
- **R9:** Empty lookup results should be understandable to the user.
- **R10:** Printed `Orders` values should have useful application-specific formatting,
  while ordinary values retain normal display behavior.

### Requirement guide

| Topic | Outcomes / requirements | Tutorial steps |
| --- | --- | --- |
| Letter-keyed menu and retry behavior | O1, O7, O8 | Step 1, Step 12 |
| Application state across callbacks | O6, R8 | Step 2, Step 11 |
| Tolerant parsing of malformed lines | R1, R4 | Step 3 |
| Swappable input formats | R1, R2 | Step 4, Step 11 |
| Collection sorting invariant | R7 | Step 5 |
| New order number policy | R2, R3 | Step 6, Step 11 |
| Shared lookup API with different input shapes | O2, O3, O4, R6 | Step 7, Step 9 |
| Partial case-insensitive customer matching | O3, R5 | Step 8 |
| ID option conversion | O4, R6 | Step 9 |
| Empty and aggregate-specific display | R9, R10 | Step 10 |
| Hand-entered order creation | O6, R2, R3, R8 | Step 11 |
| Statistics | O5 | Step 12 |

### Design questions

Before continuing, consider:

- Which responsibilities belong to one `Order`, and which belong to the
  `Orders` collection?
- Where should sorting live so every constructed collection preserves it?
- Where should the next-order-number policy live?
- How can one line's parsing failure be recovered without hiding failures in
  the converter or constructor?
- Should menu entries be searched or addressed directly?
- How should lookup methods express the difference between state, customer,
  and ID input?
- When user input becomes a regex pattern, should metacharacters be treated as
  syntax or literal text?
- How should the parser support both the file format and the hand-entry format
  without copying the whole parser?
- What state must be visible to menu callbacks, and what state should remain
  private to a rune or method?

### Acceptance scenarios

A completed design should support at least these flows:

```text
s, OR, q                         -> the two Oregon orders
u, lov, q                        -> Ada Lovelace's order
i, 1042, q                       -> order #1042
t, q                             -> totals and averages for the loaded file
n, Ada Test,1234,Testville,TX,75001, t, q
                                 -> statistics include the new order
```

It should also accept a file containing header and footer text, skip those
lines, and continue loading valid `ORD-...` records.

## One implementation

The following walkthrough demonstrates one coherent implementation of that
brief. Some decisions—such as using records for menu dispatch, seeds for
invariants, and overloaded methods for lookup—could be replaced by other valid
designs.

Use the existing project. Keep each change small, run the app or its specs,
and proceed only when the new behavior is visible.

## Step 1: Switch from tuples to a choice record

The first tutorial stored menu choices as `(number, callback)` tuples and
searched the array for a matching number. The completed application only needs
one lookup by user-entered key, so a record is a better fit:

```sigils
#(s: {
  "State (for example OR): " !console:prompt ->state
  orders !fromState#(state_code: state) !printOrders
  .true
}, q: { .false }) ->choices
```

The remaining menu callback bodies can be added as each feature is completed.
The record's keys are the keys the user sees, and each value is a callable.

Change `Menu.display` from tuple scanning:

```sigils
choices^@choice ->callback
```

Computed record access consumes the record and returns `.null` when the key is
missing. That makes the existing truthiness gate sufficient:

```sigils
!(?
  [callback]
  { !callback }
  { "Unknown menu choice." !console:print .true }
) ->retry
```

Do not convert the prompt to a number. A menu record deliberately keeps keys
such as `s`, `u`, and `q` as strings.

The current menu text can now describe the same letter-based choices:

```text
Orders Menu

Lookups:
  by [s]tate
  by [u]ser
  by order [i]d

Statistics:
  order [t]otals

Updates:
  [n]ew order

Or: [q]uit

Select an option by [letter]:
```

Checkpoint the new menu with an invalid key followed by `q`. Invalid input
should print an explanation, redisplay the menu, and continue.

## Step 2: Make menu callbacks use the saved aggregate

The application callbacks need to update `orders` when a new order is added.
Ordinary `->orders` writes a local binding in the callback, so use the
root-scoped binding form:

```sigils
:orders
```

Inside `invoke.sigils`, `:orders` reads the root binding. Later, this writes a
new aggregate back to it:

```sigils
ordering:Orders#(values) ->:orders
```

Use `:orders` only when a callback intentionally needs the application's
shared state. Ordinary helper code should continue to use the current lexical
scope.

## Step 3: Let a parser reject one bad line without stopping the file

The original `Order.parse` assumes every line matches the regex. Add an empty
match fallback before constructing the struct:

```sigils
{:parse<1
  :order_pattern !regex:firstMatch
    ~regex:emptyMatch
    ->match

  Order#match.named$.null
}>1
```

There are two different recovery boundaries:

- `~regex:emptyMatch` replaces the missing regex result;
- `$ .null` recovers a failed `Order` hydration and returns `.null`.

Spacing may separate `$` from `.null`; the recovery expression still belongs
to the constructor.

`parseAll` can now filter malformed lines:

```sigils
{:parseAll<1
  !collections:map%parse
  !collections:filter%{ [?@0] }
}>1
```

`[?@0]` coerces the current value to a boolean gate. Parsed `Order` values
continue; `.null` values are dropped.

Add this test-shaped input:

```text
Here is the list of orders you asked for:

ORD-1042 | Ada Lovelace | 1847 | Seattle | WA | 98101

Thanks!
```

The count should still be one. The parser's job is now per-line recovery rather
than all-or-nothing failure.

## Step 4: Move parser policy into replaceable state

Save the original line pattern and a mutable root binding in `Order.rune`:

```sigils
/.../x
?->default_order_pattern
 ->:order_pattern
```

Export two small policy methods:

```sigils
{:setLinePattern<1 ->:order_pattern }>0
{:resetLinePattern<0 default_order_pattern ->:order_pattern }>0
```

`setLinePattern` lets the application accept a different external record
without duplicating the parser. `resetLinePattern` restores the normal file
format afterward if that change should be temporary.

This is the key boundary:

- `parse` owns hydration and recovery;
- the caller owns which line syntax is currently accepted.

## Step 5: Use a struct seed to preserve invariants

The first tutorial sorted after every filtering operation. Move invariant
maintenance into the `Orders` seed:

```sigils
{sortOrders<1
  ...
}>1

{#:Orders<#(values:)
    values !sortOrders ->values
  ;

  ...
}
```

The seed runs between the struct contract and the method body. Once an
`Orders` value exists, its `values` field has already been normalized.

Methods can therefore return a fresh `Orders` without sorting again:

```sigils
{:from#(state:string)<0
  values !collections:filter%{<1
    ->order
    order !inState#(wanted: state)
  }>1
  .type#(values: <-)
}>1
```

`.type` is the declaring struct type. `.type#(...)` constructs a new value of
that same type, which runs the seed and preserves the sorted-order invariant.

Inspect a constructed `Orders` value in Studio. The seed is observable through
the field order even though no explicit sorting call appears in `from`.

## Step 6: Give one `Order` an optional key and an initialization seed

New hand-entered orders do not have a number in the CSV-like input. Change the
shape's `number` field to an omitted-input field:

```sigils
#<(
  ~number:integer %numbers:parse,
  customer:string,
  cents:integer %numbers:parse,
  ...
) ->:OrderShape
```

`~number:integer` permits the key to be absent. It does not provide a value.
The `Order` seed must initialize it:

```sigils
0 ->max_number

{#:Order<OrderShape
    number~{ :max_number 1+ } ->number
    (? [number > :max_number] number ->:max_number)
  ;

  ...
}
```

The fallback supplies `max_number + 1` only when `number` is omitted or null.
The parsed-file case still uses the converter when a number is present.

After seeding, validate two paths:

```sigils
Order#(
  customer: "Ada Test",
  cents: "1234",
  city: "Testville",
  state: "TX",
  postal: "75001"
)
```

This should allocate the next number. Parsing an existing line should preserve
the line's explicit number and still update `max_number`.

## Step 7: Overload a method by its option shape

Replace `fromState` and `fromDestination` with one method name:

```sigils
{:from#(state:string)<0
  ...
}>1

{:from#(user:string)<0
  ...
}>1
```

Both methods are named `from`, but the attached option contracts differ.
Dispatch uses the supplied record's keys and runtime value types:

```sigils
orders !from#(state: "OR")
orders !from#(user: "lov")
```

Do not encode the option kind into both the method name and the options record.
The overload shape is already the signature.

If two declarations could accept the same options, the language reports
ambiguity rather than choosing by declaration order.

## Step 8: Build a regex from interpolated input

The customer lookup uses the entered fragment as part of a case-insensitive
pattern:

```sigils
{:from#(user:string)<0
  "(?i){{user}}" !regex:compile ->username_pattern

  values !collections:filter%{<1
    ^@"customer" username_pattern !isMatch
  }>1
  .type#(values: <-)
}>1
```

`/(?i)/` is not an interpolating regex literal. Interpolate an ordinary string,
then pass the resulting pattern through `regex:compile`.

Treat the entered fragment as regex syntax. Escape or validate metacharacters
before this step if user input should always mean literal text.

The filter callback also demonstrates direct stack field access:

```sigils
^@"customer"
```

The current `Order` is consumed from the private stack, and its `customer`
field is pushed. No `->order` binding is needed for this read.

Because computed `^@"field"` access returns `.null` for a missing key, a
production version of this helper should default or validate it before passing
it to `isMatch`. The `Order` contract guarantees the field exists here.

## Step 9: Add a converter to the overload signature

The prompt returns a string, but the order number is stored as an integer:

```sigils
{:find#(number:integer%numbers:parse)
  values !collections:first%{->v [v.number == number] }
}>1
```

The `%numbers:parse` converter belongs to the option declaration. It prepares
the option before the method body runs:

```sigils
orders !find#(number: "1042")
```

The body receives `number` as an integer. `first` returns the matching `Order`
or `.null` if no order has that number.

The entry-point callback can then format the returned order directly:

```sigils
:orders !find#(number: order_number) !summary !print
```

## Step 10: Let a struct own `print`

The first tutorial used a separate `printOrders` function. Move presentation
into the aggregate:

```sigils
{:print<0
  #values ->count
  (? [count == 0] "No orders." !console:print)
  (? [count > 0]
    "Matched {{count}} order(s):" !console:print
    values (!summary !console:print)
  )
}>0
```

`!print` now dispatches to a public `print` method when the top stack value is
a struct that declares one. A struct without `print`, and every non-struct
value, continues to use the imported console `print`.

The state and customer callbacks become:

```sigils
:orders !from#(state) !print
:orders !from#(user: user_partial) !print
```

Receiver method dispatch is based on the actual value on top of the stack.

## Step 11: Add a hand-entered order

Define a second regex in the application:

```sigils
/^
  (?<customer>[^,]+?)
\s*\,\s*
  (?<cents>\d+)
\s*\,\s*
  (?<city>[^|]+?)
\s*\,\s*
  (?<state>[A-Z]{2})
\s*\,\s*
  (?<postal>\d{5})$
/x
->handEnteredPattern
```

This format intentionally omits `number`. Add the `n` callback:

```sigils
"Enter in customer name, amount (in cents), city, state, and zip (all fields comma separated):\n"
  !console:print
"> " !console:prompt ->str

handEnteredPattern !ordering:Order:setLinePattern
str !ordering:Order:parse ->new_order

:orders.values | new_order |< !collections:concat ->values
ordering:Orders#(values) ->:orders
.true
```

Read the update from left to right:

1. replace the parser's accepted line pattern;
2. parse the entered line into an `Order`;
3. concatenate that one order onto the aggregate's values;
4. reconstruct `Orders`, which runs its sorting seed;
5. replace the root application binding.

The concatenation expression adds a structural boundary before collecting the
existing array and the new order into one array.

For a one-off parser change, call `resetLinePattern` after parsing:

```sigils
!ordering:Order:resetLinePattern
```

## Step 12: Exercise every path

Run the letter-keyed workflows:

```sh
printf 's\nOR\nq\n' | bin/sigils Samples/OrderingSystem/invoke.sigils
printf 'u\nlov\nq\n' | bin/sigils Samples/OrderingSystem/invoke.sigils
printf 'i\n1042\nq\n' | bin/sigils Samples/OrderingSystem/invoke.sigils
printf 't\nq\n' | bin/sigils Samples/OrderingSystem/invoke.sigils
printf 'n\nAda Test,1234,Testville,TX,75001\nt\nq\n' \
  | bin/sigils Samples/OrderingSystem/invoke.sigils
```

Then run the real sample specs:

```sh
bin/sigils spec Samples/OrderingSystem
```

Use the Tests navigator in Studio with **Run Tests on Save** enabled while
editing. Failed cases now show expected and received values side by side.

## Review the advanced boundaries

| Feature | Owner |
| --- | --- |
| malformed-line recovery | `Order.parse` |
| accepted line syntax | `Order.order_pattern` policy |
| next order number | `Order` seed |
| collection sorting invariant | `Orders` seed |
| state/customer lookup | overloaded `Orders.from` |
| numeric lookup conversion | `Orders.find` option converter |
| aggregate presentation | `Orders.print` |
| menu key dispatch | `Menu` record lookup |
| user interaction and app replacement state | `invoke.sigils` |

The main design lesson is that Sigils keeps several responsibilities separate:

- shapes and converters determine completed values;
- seeds establish invariants across fields or collections;
- method option shapes participate in dispatch;
- attached callbacks configure library operations;
- root-scoped bindings preserve application state;
- callable records and struct methods make presentation code compositional.
