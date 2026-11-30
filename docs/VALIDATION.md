# Validation record

Prepared on 2026-11-30. This records the limits of verification in the preparation environment; it is not a passing OCaml build report.

| Check | Status |
| --- | --- |
| Read through event validation, state updates, planner and benchmark logic | Reviewed |
| Independently calculate the fixture using Python standard-library rational arithmetic | Checked: 14 events, 6 samples, 11 features |
| File inventory, 34 distinct named tests and local documentation links | Checked |
| OCaml compilation and interface matching | **Not run: toolchain unavailable** |
| OCaml unit and differential tests | **Not run: toolchain unavailable** |
| CLI behavior in an OCaml executable | **Not run: toolchain unavailable** |
| Benchmark timing and allocation measurements | **Not run: toolchain unavailable** |

The independent fixture check validates the expected calculations and CSV data, not the OCaml implementation. Static reading cannot replace compilation. No compiler, package manager or library was installed, and no benchmark results were inferred from the Python check.

## Checks to run in an existing OCaml environment

```sh
dune build
dune runtest
dune exec bin/main.exe -- replay --input data/example.csv --window 3 > example.actual.csv
diff -u data/example.expected.csv example.actual.csv
dune exec bin/main.exe -- replay --input data/example.csv --window 3 --mode reference > reference.actual.csv
diff -u data/example.expected.csv reference.actual.csv
dune exec bin/main.exe -- plan --features mid_ticks
dune exec bin/main.exe -- replay --input data/example.csv --window 3 --features min_trade_price_ticks,max_trade_price_ticks,trade_price_range_ticks
```

The midpoint-only plan should contain no trade actions. For command-line error handling, run these separately and check the exit status immediately with `echo $?`; each should return 2:

```sh
dune exec bin/main.exe -- replay
dune exec bin/main.exe -- replay --input data/example.csv --window 0
dune exec bin/main.exe -- plan --features misspelled
dune exec bin/main.exe -- generate --count 100 --sample-every 1
dune exec bin/main.exe -- plan --window 3 --window 4
```

After successful execution, record the actual versions, commands and outcomes here. Keep benchmark results separate and follow [the benchmark protocol](BENCHMARKS.md). Do not change the status to passed based only on this checklist.
