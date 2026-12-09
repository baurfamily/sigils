# Math

Small numeric algorithms.

- **collatz-trail.sigils** — follows a Collatz sequence using floor modulo to
  select the even or odd transition
- **moving-average.sigils** — a closure holding a three-reading window that
  slides with each new sample
- **newton-sqrt.sigils** — square root by Newton's method: a guarded `(*`
  loop converging on the root, conditionals for the sign cases, and a `~`
  fallback for negative inputs; used to compute hypotenuses
- **three-reading-statistics.sigils** — mean and range of three readings via
  conditionals, accepting either an array or a stack segment
- **vector-dot-product.sigils** — 3-vector dot product by unpacking arrays
  with bounded functions
