# Batching

Ways to split and regroup values using stack segments, bounded functions,
and loop batch widths.

- **batch-five.sigils** — groups an array into fives with a `(<5` loop batch
  width and a shared helper that appends each batch
- **batch-ten.sigils** — peels ten values at a time with a bounded function
  that returns the batch and the remaining tail
- **batcher-factory.sigils** — a factory closure that makes batchers for any
  width, demonstrating named loop widths from a captured variable
- **head-and-tail.sigils** — splits a segment into its first value and an
  array of the rest
- **split-on-five.sigils** — walks a collection and starts a new group each
  time it sees a 5, using conditional invocation to pick an action
