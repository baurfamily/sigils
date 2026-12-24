# Ordering System — Tutorial 1

This is the preserved end state of
[Build an Ordering System](../../Docs/CreateAnApp/ordering-system.md). The
advanced sample continues in
[`OrderingSystem`](../OrderingSystem).

A full-featured interactive example combining:

- line-oriented text-file input;
- a compiled multiline regex stored in the `Order` rune;
- named capture extraction and typed `Order` construction;
- an `Orders` aggregate with state and destination filters;
- selection-style output ordering by order number;
- count, revenue, and average-order statistics;
- terminal prompts through `console`.

Run it from the repository root:

```sh
bin/sigils Samples/OrderingSystemTutorial1/invoke.sigils
```

For a step-by-step construction of the project, read
[Build an Ordering System](../../Docs/CreateAnApp/ordering-system.md).

Example state lookup:

```text
Order lookup
1 - by state
2 - by destination
3 - order stats
4 - quit
enter menu choice: 1
state (for example OR): OR
Matched 2 order(s):
#1019 | Alan Turing | $8.75 | Portland, OR 97205
#1031 | Annie Easley | $15.75 | Portland, OR 97214
```

The menu can instead query a destination city or print aggregate statistics.
The input format is one order per line in [orders.txt](orders.txt).

Run the real-sample integration specs with:

```sh
bin/sigils spec Samples/OrderingSystemTutorial1
```
