# Build an Ordering System

This walkthrough builds the completed Tutorial 1 snapshot in
[`Samples/OrderingSystemTutorial1`](../../Samples/OrderingSystemTutorial1): a console application
that reads orders from a text file, converts each line into a typed `Order`,
filters and sorts matching records, and presents aggregate statistics through a
reusable menu.

This is a **project walkthrough**, not a reference dump. Start by putting working
code in `invoke.sigils`, run it after every small milestone, inspect the result,
and move code into a rune only after its behavior is understood. The final
layout will look like this:

```text
OrderingSystemTutorial1/
├── invoke.sigils
├── orders.txt
├── menu.txt
├── ordering/
│   ├── Order.rune
│   └── Orders.rune
└── menu/
    └── Menu.rune
```

Run the entry point from the repository root:

```sh
bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

## Before you start

This guide introduces syntax from several tutorial chapters. You do not need to
memorize them before beginning, but these are useful side references:

- [The stack and scalar values](../Tutorial/01-stack.md)
- [Bindings and stack access](../Tutorial/02-bindings.md)
- [Functions and callbacks](../Tutorial/04-functions.md)
- [Decisions and defaults](../Tutorial/05-control.md)
- [Loops and transformations](../Tutorial/06-loops.md)
- [Imports and libraries](../Tutorial/08-libraries.md)
- [Files and interactive I/O](../Tutorial/09-io.md)
- [Strings](../Tutorial/10-strings.md)
- [Composite values](../Tutorial/11-composite-values.md)

For exact syntax when an example is unclear, keep the
[quick reference](../Reference/README.md) and
[sigil glossary](../Reference/sigils.md) nearby.

The sample follows these naming conventions:

- **TitleCase** for types, structs, modules, and reusable shape/type bindings;
- **camelCase** for functions and methods;
- **snake_case** for ordinary variables, option names, and record fields.

These are project conventions rather than language requirements.

## Step 1: Create the input and read one line

Create `orders.txt` in the project directory:

```text
ORD-1042 | Ada Lovelace | 1847 | Seattle | WA | 98101
ORD-1007 | Grace Hopper | 3250 | Arlington | VA | 22201
ORD-1088 | Katherine Johnson | 2199 | Newport News | VA | 23606
ORD-1019 | Alan Turing | 875 | Portland | OR | 97205
ORD-1064 | Margaret Hamilton | 4125 | Cambridge | MA | 02139
ORD-1031 | Annie Easley | 1575 | Portland | OR | 97214
ORD-1075 | Donald Knuth | 2890 | Stanford | CA | 94305
ORD-1023 | Hedy Lamarr | 1325 | Seattle | WA | 98109
```

Create `invoke.sigils`:

```sigils
&:collections

file://orders.txt !open ->input
input !readLine !print
input !close
```

Read this from left to right:

1. `file://orders.txt` creates a resource value.
2. `!open` receives that resource from the stack and returns an open handle.
3. `->input` consumes the handle into the `input` binding.
4. `input` pushes the saved handle.
5. `!readLine` reads one line and returns a string.
6. `!print` consumes and displays that string.
7. `input !close` closes the handle.

Run it:

```sh
bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

You should see the first order line.

### Why start with `readLine`?

It makes the file handle’s state visible: one call advances the handle and the
next call would read the next line. Once that behavior is clear, switch to
`!readLines`:

```sigils
file://orders.txt !open ->input
input !readLines ->lines
input !close
#lines !print
```

The console prints `8`. In Studio, inspect the Runtime tab as well: `lines` is
one array value containing eight strings, not eight separate stack values.

`#lines` is the attached count sigil: it asks for the cardinality of the named
array without calling a library function.

Further reading:

- [Files and interactive I/O](../Tutorial/09-io.md)
- [Boundaries, arrays, and sequences](../Tutorial/03-collections.md)

## Step 2: Parse one line before adding a type

Begin the first parsing experiment in `invoke.sigils`:

```sigils
&:regex

"ORD-1042 | Ada Lovelace | 1847 | Seattle | WA | 98101"
/^ORD-(?<number>\d+)\s*\|\s*(?<customer>[^|]+?)\s*\|\s*(?<cents>\d+)\s*\|\s*(?<city>[^|]+?)\s*\|\s*(?<state>[A-Z]{2})\s*\|\s*(?<postal>\d{5})$/
!regex:firstMatch
```

The stack order matters: the source string is below the regex value because
`firstMatch` expects `source, pattern`.

Run this and inspect the result. `firstMatch` returns one record-like match
value containing:

- `text`;
- `start` and `end`;
- `captures`;
- `named`.

Now select the named captures:

```sigils
!regex:firstMatch ->match
match.named.number !print
match.named.customer !print
```

The console prints:

```text
1042
Ada Lovelace
```

Both values are still strings. `match.named` is a record whose keys are
`number`, `customer`, `cents`, `city`, `state`, and `postal`.

### Make the regex readable

The one-line pattern is difficult to compare with the file format. The extended
`x` flag permits whitespace:

```sigils
/^
  ORD-(?<number>\d+)
  \s*\|\s*
  (?<customer>[^|]+?)
  \s*\|\s*
  (?<cents>\d+)
  \s*\|\s*
  (?<city>[^|]+?)
  \s*\|\s*
  (?<state>[A-Z]{2})
  \s*\|\s*
  (?<postal>\d{5})$
/x
```

With `x`, layout whitespace is ignored. Regex comments use `#`, but significant
spaces and `#` characters must be escaped.

Store the regex for reuse:

```sigils
/.../x ->order_pattern
```

Checkpoint: `match.named.number` should be `"1042"` as a string.

Further reading:

- [Working with strings](../Tutorial/10-strings.md)
- [Regex library reference](../Reference/libraries.md#regex)

## Step 3: Add a shape without adding a struct yet

The parsed fields are not yet typed values: `number` and `cents` are strings.
Describe the desired conversion contract before introducing methods:

```sigils
&:numbers

#<(
  number:integer %numbers:parse,
  customer:string,
  cents:integer %numbers:parse,
  city:string,
  state:string,
  postal:string
) ->OrderShape
```

Read a field declaration as:

```text
field name : required type % converter
```

- `number` must finish as an `integer`;
- `%numbers:parse` converts a present string before validation;
- `customer`, `city`, `state`, and `postal` must already be strings.

`field:` with no type is unconstrained and would accept any existing value.

Create one typed struct contract next:

```sigils
{#Order<OrderShape}
```

Construct it from the named-capture record:

```sigils
Order#match.named
```

This uses a record expression directly as the constructor input. The converter
for `number` and `cents` runs during hydration.

Inspect the resulting struct in Studio. Its `number` and `cents` fields should
now be numbers, not quoted strings.

Checkpoint:

```sigils
Order#match.named ->order
order.number !print
order.cents !print
```

The console prints:

```text
1042
1847
```

Further reading:

- [Composite values](../Tutorial/11-composite-values.md)
- [Record shape reference](../Reference/README.md)

## Step 4: Add behavior to `Order`

Now expand the struct declaration:

```sigils
{#Order<OrderShape
  {:summary<0
    "#{{number}} | {{customer}} | ${{cents 100 / }} | {{city}}, {{state}} {{postal}}"
  }>1
}
```

Break down the method name and signature:

- `{:summary` names an exported struct method.
- `<0` takes no ordinary private-stack inputs. It uses the receiver’s fields.
- `}>1` returns one formatted string.

Try it and print the returned string:

```sigils
order !summary !print
```

Expected:

```text
#1042 | Ada Lovelace | $18.47 | Seattle, WA 98101
```

Add predicate methods:

```sigils
{:inState#(wanted:string)<0
  [state == wanted]
}>1

{:inCity#(wanted:string)<0
  [city == wanted]
}>1
```

The attached `#(...)` introduces named options. `wanted` is a typed method
option, not an ordinary private-stack input:

```sigils
order !inState#(wanted: "WA")
```

That distinction is why the call has `#` and why the declaration uses
`#(wanted:string)`.

Further reading:

- [Functions and callbacks](../Tutorial/04-functions.md)
- [Struct contracts](../../Spec/TestCases/11.06-struct-contracts.yml)

## Step 5: Turn one parsed line into a parser function

Keep the prototype in `invoke.sigils`:

```sigils
{parse<1
  ->line
  line order_pattern !regex:firstMatch ->match
  Order#match.named
}>1
```

Walk through the call:

```sigils
"ORD-1042 | ..." !parse
```

1. `<1` transfers one string into the function’s private stack.
2. `->line` binds that private value.
3. `line` and `order_pattern` become the two operands for `firstMatch`.
4. `match.named` supplies the constructor record.
5. `}>1` returns exactly one `Order`.

Then map the parser across every line:

```sigils
lines !collections:map%parse
```

The `%parse` attached to `map` supplies a callback. It is not the modulo
operator in this position.

Inspect the result: `lines` was an array of strings; the new value is an array
of typed `Order` values.

Checkpoint:

```sigils
lines !collections:map%parse ->orders
#orders !print
```

Expected: `8`.

`invoke.sigils` now contains a working parser. Extract it once this behavior is
verified.

## Step 6: Move the one-order logic into `ordering/Order.rune`

Create `ordering/Order.rune` and move these pieces from `invoke.sigils`:

- the `OrderShape`;
- the `Order` struct;
- the regex;
- `parse`;
- a `parseAll` wrapper.

The rune begins with its dependencies:

```sigils
&:numbers
&:collections
&:regex
```

The shape is stored in the rune’s scope:

```sigils
#<(...) ->:OrderShape
```

The exported struct uses the root export marker:

```sigils
{#:Order<OrderShape
  ...
}
```

The parser becomes:

```sigils
{:parse<1
  order_pattern !regex:firstMatch ->match
  Order#match.named
}>1

{:parseAll<1
  !collections:map%{<1
    !parse
  }>1
}>1
```

Notice the public names:

- `{#:Order` exports the struct type;
- `{:parse` exports a parsing function;
- `{:parseAll` exports the batch operation.

Unmarked definitions remain private to the rune.

In `invoke.sigils`, import the folder:

```sigils
&ordering
```

Replace local parsing with:

```sigils
lines !ordering:Order:parseAll ->parsed
```

Run it immediately. The app should still expose the same array of parsed
orders. If it does, the extraction preserved behavior.

Further reading:

- [Imports and libraries](../Tutorial/08-libraries.md)
- [Collections standard library](../Reference/libraries.md#collections)

## Step 7: Add filtering in the entry point

Before creating an aggregate module, prove the filter logic directly:

```sigils
parsed !collections:filter%{<1
  ->order
  order !inState#(wanted: "OR")
}>1 ->oregonOrders
```

Print the selected orders:

```sigils
oregonOrders (->order order !summary !print)
```

Parentheses create a collection loop. `->order` reads each array element into
the surrounding lexical scope, and the body prints its summary.

Expected:

```text
#1019 | Alan Turing | $8.75 | Portland, OR 97205
#1031 | Annie Easley | $15.75 | Portland, OR 97214
```

Try destination filtering the same way:

```sigils
parsed !collections:filter%{<1
  ->order
  order !inCity#(wanted: "Seattle")
}>1
```

This confirms the predicate method works before adding another abstraction.

Further reading:

- [Loops and transformations](../Tutorial/06-loops.md)

## Step 8: Define and test sorting separately

The output order should be stable by `Order.number`, regardless of file order.
Add this function in the entry point for the first working version:

```sigils
{sortOrders<1
  ->items
  #items ->count
  | |>sorted
  -1 ->previous
  0 ->completed
  (*
    ?[completed < count]
    .false ->has_best
    items (
      ->candidate
      (? [candidate.number > previous]
        (? [has_best == .false]
          candidate ->best
          .true ->has_best
        )
        (? has_best
          (? [candidate.number < best.number] candidate ->best)
        )
      )
    )
    sorted best !collections:append ->sorted
    best.number ->previous
    completed 1 + ->completed
  )
  sorted
}>1
```

This is selection-style sorting:

1. The loop repeats exactly `count` times.
2. It searches for the smallest `candidate.number` greater than `previous`.
3. `has_best` avoids reading `best` before one exists.
4. The selected order is appended to `sorted`.
5. `previous` advances for the next selection.

Run:

```sigils
parsed !sortOrders ->sorted
sorted (->order order.number !print)
```

Expected numbers begin `1007`, `1019`, `1023`, and continue ascending.

## Step 9: Extract an `Orders` aggregate

Once filtering and sorting work independently, create
`ordering/Orders.rune`:

```sigils
&:collections
&:console
&Order
```

Move `sortOrders` into the rune, then declare the aggregate:

```sigils
#<(values:) ->OrderCollectionFields

{#:Orders<OrderCollectionFields
  {:fromState#(state_code:string)<0
    values !collections:filter%{<1
      ->order
      order !inState#(wanted: state_code)
    }>1 !sortOrders
  }>1

  {:fromDestination#(city_name:string)<0
    values !collections:filter%{<1
      ->order
      order !inCity#(wanted: city_name)
    }>1 !sortOrders
  }>1
}
```

`#items` is the count form of the same cardinality sigil used earlier. It makes
the loop bound visually local to the collection being counted.

`Orders` owns a collection; `Order` owns one item. That division is important:

- methods about one record belong to `Order`;
- methods that need the whole set belong to `Orders`;
- parser and formatting helpers live beside the type they produce or consume.

Add a rune-level constructor helper:

```sigils
{:parseOrders<1
  !Order:parseAll ->values
  Orders#(values)
}>1
```

The entry point becomes:

```sigils
lines !ordering:Orders:parseOrders ->orders
```

Checkpoint:

```sigils
orders !fromState#(state_code: "OR")
  (->order order !summary !print)
```

This prints the two Oregon orders in number order.

## Step 10: Add statistics

Still in `Orders`, add:

```sigils
{:stats<0
  #values ->count
  values !collections:map%{<1
    ->order
    order.cents
  }>1 !collections:sum ->total_cents

  total_cents count / ->average_cents
  #(count, total_cents, average_cents)
}>1
```

This method deliberately combines several intermediate values:

- `length` reports the count;
- `map` extracts cents;
- `sum` reduces the extracted numbers;
- division calculates the average;
- an anonymous record groups the result.

Test it directly:

```sigils
orders !stats ->summary
```

Print the returned fields before formatting them:

```sigils
summary.count !print
summary.total_cents !print
summary.average_cents !print
```

```text
8
18086
2260.75
```

Only after checking those raw values should the UI divide cents by 100 for
display.

## Step 11: Add a reusable output helper

Move repeated display formatting into `Orders.rune`:

```sigils
{:printOrders<1
  ->orders
  #orders ->count
  (? [count == 0] "No matching orders." !console:print)
  (? [count > 0]
    "Matched {{count}} order(s):" !console:print
    orders (->order order !summary !console:print)
  )
}>0
```

`}>0` is intentional: printing is an effect and returns no ordinary values.
`fromState` and `fromDestination` can now feed directly into it:

```sigils
orders !fromState#(state_code: "OR") !printOrders
```

## Step 12: Prototype a menu in `invoke.sigils`

Create `menu.txt`:

```text
Order lookup:

1 - by state
2 - by destination
3 - order stats
4 - quit
```

Start with one hard-coded choice in `invoke.sigils`:

```sigils
file://menu.txt !open !read ->menuText
menuText !console:print
"enter menu choice: " !console:prompt ->choice
choice !print
```

Run it and enter `1`. Inspect the stack value. It is a **string**, because
`console:prompt` reads text. Convert it before numeric comparisons:

```sigils
"enter menu choice: " !console:prompt !numbers:parse ->choice
choice !print
```

Now the value is a number.

Further reading:

- [Files and interactive I/O](../Tutorial/09-io.md)
- [Numbers library](../Reference/libraries.md#numbers)

## Step 13: Store callbacks beside their choice numbers

A tuple is a good menu entry because each choice has a fixed shape:

```sigils
(1, callback)
```

Build the final choice array:

```sigils
|
  (1, {
    "state (for example OR): " !console:prompt ->state
    orders !fromState#(state_code: state) !printOrders
    .true
  })
  (2, {
    "destination city: " !console:prompt ->city
    orders !fromDestination#(city_name: city) !printOrders
    .true
  })
  (3, {
    orders !stats ->summary
    "Orders: {{summary.count}}" !console:print
    "Total: ${{summary.total_cents 100 / }}" !console:print
    "Average: ${{summary.average_cents 100 / }}" !console:print
    .true
  })
  (4, { .false })
|>choices
```

Read `choices` as one array containing four tuples. Each tuple’s first element
is a number; its second element is an anonymous function.

The callbacks return `.true` to continue the menu and `.false` to stop it.
Tuple function values let the number and behavior travel together.

Test selecting the first matching tuple:

```sigils
choices !collections:first%{<1
  ^@0 ->number
  [number == choice]
}>1 ->callbackTuple
```

If a tuple exists, select and invoke the second value:

```sigils
callbackTuple^@1 ->callback
!callback
```

If no tuple exists, `first` returns `.null`.

## Step 14: Add the retry loop

Add a repetition loop in the entry point before extracting the menu module:

```sigils
(*
  menuText !console:print
  "enter menu choice: " !console:prompt !numbers:parse ->choice

  choices !collections:first%{<1
    ^@0 ->number
    [number == choice]
  }>1 ->callbackTuple

  !(?
    [callbackTuple] {
      callbackTuple^@1 ->callback
      !callback
    }
    {
      "Unknown menu choice." !console:print
      .true
    }
  ) ->retry

  ?[retry]
)
```

The conditional result controls the loop:

- valid callback returns `.true` or `.false`;
- invalid choice prints a message and returns `.true`;
- `?[retry]` continues when true and exits when false.

Using existence truthiness, `[callbackTuple]` asks only “does a tuple exist?”
The tuple’s contents are irrelevant to that test.

This is preferable to recursion: each attempt reuses the same method frame
instead of adding a new `display` call.

## Step 15: Extract the menu into `menu/Menu.rune`

Once the loop works in `invoke.sigils`, move it into a reusable struct:

```sigils
&:collections
&:numbers
&:console

{#:Menu<#(menu_file:, choices:)
  {:display<0
    menu_file !open !read ->menuText
    (*
      menuText !console:print
      "enter menu choice: " !console:prompt !numbers:parse ->choice

      choices !collections:first%{<1
        ^@0 ->number
        [number == choice]
      }>1 ->callbackTuple

      !(?
        [callbackTuple] {
          callbackTuple^@1 ->callback
          !callback
        }
        {
          "Unknown menu choice." !console:print
          .true
        }
      ) ->retry

      ?[retry]
    )
  }>0
}
```

The contract leaves `menu_file` and `choices` unconstrained with `field:`. To
make the menu-file contract stricter, declare the resource type explicitly:

```sigils
menu_file:resource
```

The relative resource keeps its declaration base. Therefore a
`file://menu.txt` created in `invoke.sigils` resolves from the project root even
when `Menu.display` opens it inside `menu/Menu.rune`.

Add:

```sigils
&menu
```

to the entry point and replace the inline loop with:

```sigils
Menu#(
  menu_file: file://menu.txt,
  choices
) ->menu

menu !display
```

The completed `invoke.sigils` is now an application composition file rather
than a parser, sorter, or menu implementation.

## Step 16: Exercise each behavior

Run from the repository root and feed scripted input to check complete paths.

State lookup:

```sh
printf '1\nOR\n4\n' | bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

City lookup:

```sh
printf '2\nSeattle\n4\n' | bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

Statistics:

```sh
printf '3\n4\n' | bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

Invalid choice recovery:

```sh
printf '99\n4\n' | bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

The invalid-choice case should:

1. print “Unknown menu choice.”;
2. redisplay the same menu;
3. accept `4`;
4. exit without recursion.

## Step 17: Review the final boundaries

The final project separates responsibilities into four layers:

| File/module | Responsibility |
| --- | --- |
| `invoke.sigils` | load data, assemble callbacks, construct app objects |
| `ordering/Order.rune` | parse and model one order |
| `ordering/Orders.rune` | filter, sort, summarize, and present orders |
| `menu/Menu.rune` | display a menu and dispatch one choice until quit |

This is not only organizational. It gives you useful test boundaries:

- change the regex without changing menu code;
- add a new order method without changing file I/O;
- add a menu choice without changing the menu implementation;
- reuse the menu with a different tuple callback array.

## Common syntax questions from this app

### Why do functions have `<1` and `}>1`?

They are input and output contracts. `<1` consumes one private input from the
caller; `}>1` returns one private result.

See [Functions and callbacks](../Tutorial/04-functions.md).

### Why is `->name` sometimes `->:name`?

Bare `->name` writes in the current callable/local scope. `->:name` writes in
the immediate parent scope. Closures and callback branches use their own
lexical scopes, so the colon is required only when an outer binding must be
updated.

### Why is `%` used in `map%parse`?

Attached `%` supplies a callback contract. Detached `%` is modulo. The parser
uses attachment to distinguish `!collections:map%parse`.

### Why are menu entries tuples?

Each entry has a stable ordered pair: choice number and callback. Tuple
selection with `^@0` and `^@1` is compact, and tuples can contain anonymous
function values.

### Why can `[callbackTuple]` test the result?

Explicit boolean coercion is existence-oriented for composite and opaque
values. `.null` is false; a real tuple, even one containing null, is true.
Empty arrays, tuples, and records are still existing values and therefore true.

### Why does `first` return `.null` instead of an error?

`collections:first` describes optional lookup. A missing result is expected
control flow, which lets the menu display its invalid-choice branch.

## Testing the code

Place a spec beside the project files and enable project fixtures:

```yaml
name: ordering queries filter by state
confidence: medium
project: true
code: |
  &ordering
  file://orders.txt !open !readLines
    !ordering:Orders:parseOrders ->orders
  orders !fromState#(state_code: "OR") !printOrders
output: |
  Matched 2 order(s):
  #1019 | Alan Turing | $8.75 | Portland, OR 97205
  #1031 | Annie Easley | $15.75 | Portland, OR 97214
stack: []
```

`project: true` copies the neighboring non-spec files into an isolated temporary
fixture. Imports execute the project's runes in that fixture. Use `files:`
overlays to vary data or isolate an edge case.

Run the sample's complete project spec set with:

```sh
bin/sigils spec Samples/OrderingSystemTutorial1
```

The specs stay beside the modules they exercise:

```text
ordering/
├── Order.rune
├── Order.spec.yml
├── Orders.rune
└── Orders.spec.yml

menu/
├── Menu.rune
└── Menu.spec.yml
```

## Next experiments

After completing the walkthrough:

- add a customer-name query;
- add a callback that calls `Order:setLinePattern`;
- parse postal code as a typed integer or preserve it as a string and compare;
- replace selection sorting with a stable generic sort;
- include input-line errors in a report instead of stopping at the first one;
- parameterize the menu prompt and invalid-choice text.

Each extension should start in `invoke.sigils`, be run in a small checkpoint,
and move into a rune only after its responsibility is clear.
