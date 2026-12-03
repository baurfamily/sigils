# Factorial

One computation, three idioms.

- **factorial.sigils** — a factory returns a stateful closure; each call
  produces the next factorial via live writes to captured state
- **factorial-loop.sigils** — a guarded `(*` loop multiplies down from n,
  with no state retained between calls
- **factorial-recursive.sigils** — self invocation with `!!` and conditional
  base/recursive cases
