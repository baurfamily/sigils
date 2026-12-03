# Fibonacci

The companion to Factorial/: the same three idioms on a different sequence.

- **fibonacci.sigils** — a factory returns a stateful closure that yields the
  next Fibonacci number on each call
- **fibonacci-loop.sigils** — a guarded `(*` loop computes the first n values
  with constant call depth
- **fibonacci-recursive.sigils** — the classic `!!` self-invoking definition;
  exponential and kept deliberately as a teaching example
