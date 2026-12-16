# Build an Ordering System

This walkthrough builds the completed sample in
[`Samples/OrderingSystem`](../../Samples/OrderingSystem): a console application
that reads orders from a text file, converts each line into a typed `Order`,
filters and sorts matching records, and presents aggregate statistics through a
reusable menu.

The result is intentionally split into modules. That keeps the `invoke.sigils`
entry point small and gives each language feature a concrete job.

## What you will build

The final project contains:

```text
OrderingSystem/
├── invoke.sigils
├── orders.txt
├── menu.txt
├── ordering/
│   ├── Order.rune
│   └── Orders.rune
└── menu/
    └── Menu.rune
```

Run it from the repository root with:

```sh
bin/sigils Samples/OrderingSystem/invoke.sigils
```

## Step 1: Create the input data and entry point

Create `orders.txt` with one pipe-delimited order per line:

```text
ORD-1042 | Ada Lovelace | 1847 | Seattle | WA | 98101
ORD-1007 | Grace Hopper | 3250 | Arlington | VA | 22201
ORD-1088 | Katherine Johnson | 2199 | Newport News | VA | 23606
ORD-1019 | Alan Turing | 875 | Portland | OR | 97205
```

Create `invoke.sigils` and read the file:

```sigils
file://orders.txt !open ->input
input !readLines ->lines
input !close
lines
```

`!open` defaults to read mode. `!readLines` produces one array containing the
file lines, and `!close` releases the handle. The resource literal keeps its
origin, so later it remains relative to the file where it was created.

Checkpoint: running the entry point leaves an array of strings on the stack.

## Step 2: Describe one order with a shape and struct

Create `ordering/Order.rune`. Begin by declaring the fields that make a complete
order:

```sigils
&:numbers
&:collections
&:regex

#<(
  number:integer %numbers:parse,
  customer:string,
  cents:integer %numbers:parse,
  city:string,
  state:string,
  postal:string
) ->:OrderShape
```

The `%numbers:parse` converters belong to the validation contract: a matched
record can start with string fields, and construction converts the numeric
fields before the struct is created.

Then define an exported `Order` with its basic methods:

```sigils
{#:Order<OrderShape
  {:summary<0
    "#{{number}} | {{customer}} | ${{cents 100 / }} | {{city}}, {{state}} {{postal}}"
  }>1

  {:inState#(wanted:string)<0
    [state == wanted]
  }>1

  {:inCity#(wanted:string)<0
    [city == wanted]
  }>1
}
```

The shape owns data validation. The struct owns behavior that naturally depends
on one order, such as formatting and predicate methods.

Checkpoint: construct an order directly:

```sigils
Order#(
  number: "1042",
  customer: "Ada Lovelace",
  cents: "1847",
  city: "Seattle",
  state: "WA",
  postal: "98101"
)
```

The converters turn `number` and `cents` into integers.

## Step 3: Parse a line with an extended regex

Keep the text format next to the parser in `Order.rune`:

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
?->defaultOrderPattern
 ->:orderPattern
```

The `x` flag permits line breaks and ignored layout whitespace. Comments can be
added inside this form with `#` when a subpattern needs explanation. Named
captures make the resulting record self-describing:

```sigils
{:parse<1
  orderPattern !regex:firstMatch ->match
  Order#match.named
}>1
```

Passing the named-capture record directly into the struct shape couples the
regex names to the model field names. That is deliberate: a parser mismatch
becomes an immediate construction error instead of an unexplained later field
failure.

Add a map wrapper for complete files:

```sigils
{:parseAll<1
  !collections:map%{<1
    !parse
  }>1
}>1
```

The callback receives each line. `parseAll` returns one array of `Order` values.

Checkpoint: `lines !Order:parseAll` produces the same number of orders as input
lines.

## Step 4: Add parser configuration without changing callers

The default expression is retained separately so an application can replace the
line format and later restore it:

```sigils
{:setLinePattern<1 ->:orderPattern }>0
{:resetLinePattern<0 defaultOrderPattern ->:orderPattern }>0
```

This is also an example of the colon scope prefix: the writes update the rune
scope captured by the exported functions rather than a private call-local
binding.

Most applications can skip this step, but keeping parser policy beside parser
implementation makes later format experiments cheap.

## Step 5: Build an `Orders` aggregate

Create `ordering/Orders.rune`:

```sigils
&:collections
&:console
&Order

#<(values:) ->OrderCollectionFields
{#:Orders<OrderCollectionFields
  // methods added below
}
```

Filtering is naturally expressed as a method over the stored `values`:

```sigils
{:fromState#(stateCode:string)<0
  values !collections:filter%{<1
    ->order
    order !inState#(wanted: stateCode)
  }>1 !sortOrders
}>1
```

Add the equivalent `fromDestination` method. Each method returns a sorted array,
so callers do not need to remember a separate ordering step.

Then add aggregate statistics:

```sigils
{:stats<0
  values !collections:length ->count
  values !collections:map%{<1
    ->order
    order.cents
  }>1 !collections:sum ->totalCents

  totalCents count / ->averageCents
  #(count: count, totalCents: totalCents, averageCents: averageCents)
}>1
```

The record result is intentionally untyped. It is an output report, while
`Orders` remains the long-lived typed model.

## Step 6: Add ordering and display helpers

Selection ordering is a useful larger-loop example. It repeatedly chooses the
smallest order number after the previous value:

```sigils
{:sortOrders<1
  ->items
  items !collections:length ->count
  | |>sorted
  -1 ->previous
  0 ->completed
  (*
    ?[completed < count]
    .false ->hasBest
    items (
      ->candidate
      (? [candidate.number > previous]
        (? [hasBest == .false]
          candidate ->best
          .true ->hasBest
        )
        (? hasBest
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

Add a convenience constructor and output function at the rune level:

```sigils
{:parseOrders<1
  !Order:parseAll ->values
  Orders#(values)
}>1

{:printOrders<1
  ->orders
  orders !collections:length ->count
  (? [count == 0] "No matching orders." !console:print)
  (? [count > 0]
    "Matched {{count}} order(s):" !console:print
    orders (->order order !summary !console:print)
  )
}>0
```

Checkpoint: the entry point can now replace the ad hoc parsing with:

```sigils
lines !ordering:Orders:parseOrders ->orders
```

## Step 7: Build a reusable menu

Create `menu.txt`:

```text
Order lookup:

1 - by state
2 - by destination
3 - order stats
4 - quit
```

Create `menu/Menu.rune`. Its contract accepts a `resource` for the menu text and
an unconstrained collection of choice tuples:

```sigils
{#:Menu<#(menu_file:, choices:)
```

`display` reads the menu once, then enters a repetition loop:

```sigils
{:display<0
  menu_file !open !read ->menu
  (*
    menu !console:print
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
```

The callback returns a boolean:

- `.true` keeps the menu open;
- `.false` exits;
- an invalid choice returns `.true` from the fallback branch.

The conditional branches are anonymous functions, so their final values become
the result of the conditional. Storing that result into `retry` keeps the loop
control in the surrounding method and avoids writing across scopes.

## Step 8: Wire callbacks in the entry point

Import the three application modules and compose the menu choices in
`invoke.sigils`:

```sigils
&:collections
&:console
&:numbers
&:regex

&ordering
&menu
```

The numeric choice and callback are stored together as a tuple:

```sigils
|
  (1, {
    "state (for example OR): " !console:prompt ->state
    orders !fromState#(stateCode: state) !printOrders
    .true
  })
  (2, {
    "destination city: " !console:prompt ->city
    orders !fromDestination#(cityName: city) !printOrders
    .true
  })
  (3, {
    orders !stats ->summary
    "Orders: {{summary.count}}" !console:print
    "Total: ${{summary.totalCents 100 / }}" !console:print
    "Average: ${{summary.averageCents 100 / }}" !console:print
    .true
  })
  (4, { .false })
|>choices
```

Finally, construct and start the menu:

```sigils
Menu#(
  menu_file: file://menu.txt,
  choices
) ->menu

menu !display
```

Tuple function values let the menu selection data and callback live together
without a parallel array or special menu-specific record type.

## Step 9: Exercise the finished app

State lookup:

```text
1
OR
4
```

City lookup:

```text
2
Seattle
4
```

Statistics:

```text
3
4
```

Invalid-choice recovery:

```text
99
4
```

The last case verifies the important control-flow property: an invalid input
prints the diagnostic and redisplays the same menu without recursively calling
`display`.

## Where to go next

Useful follow-up exercises include:

- add a customer-name query;
- add a callback that changes the parser’s regex through `setLinePattern`;
- replace selection sorting with a stable sort module;
- add order-type hydration errors to the display;
- move the menu into a system library once it becomes project-independent.

The app now exercises the main language layers together: I/O, regexes, shapes,
structs, modules, collection callbacks, tuples, conditionals, loops, and scoped
state.
