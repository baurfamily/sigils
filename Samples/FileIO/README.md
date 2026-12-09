# File I/O

`line-statistics.sigils` demonstrates a small file-processing program:

1. Open and read all lines from `line-lengths.txt`.
2. Count each line's graphemes.
3. Reduce the lengths to their total and average.
4. Write a report to `line-statistics.txt` with one marked segment call.
5. Reopen and print the generated report.

Run it from the repository with:

```sh
swift run sigils run Samples/FileIO/line-statistics.sigils
```

Relative file URIs resolve beside the executing source file.

`numeric-statistics.sigils` demonstrates the same file flow with parsed numeric
data:

```sh
swift run sigils run Samples/FileIO/numeric-statistics.sigils
```

It converts line text with `numbers:parse`, then computes the count, total, and
average. A production parser could instead use `numbers:tryParse` to retain or
report malformed lines.
