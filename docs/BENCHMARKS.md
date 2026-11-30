# Benchmark protocol

**Results: not measured.** No OCaml compiler or Dune was available in the preparation environment. Do not quote throughput, speedups or allocation numbers until running the executable.

## What is compared

Both modes compute all eleven features, including minimum, maximum and price range, over the same pre-generated event array and use the same window size. Before timing, the benchmark compares every snapshot within relative tolerance 1e-10 (with a minimum scale of 1). It then warms up both implementations with a complete replay. Each measured trial creates a fresh engine. Trial order alternates planned/reference and reference/planned.

`Sys.time` measures process CPU time. A major collection runs before each timed replay. Collection work arising during replay remains included. Allocation uses the change in `Gc.quick_stat` totals, calculated as `minor_words + major_words - promoted_words` to avoid double-counting promoted words. Small measurement overhead is included in these counters.

Included: per-event validation, dispatch, state updates, sample construction and checksum consumption. Excluded: input generation, CSV parsing, graph/engine construction, correctness comparison, warmup, the pre-trial collection and printing. The checksum keeps output consumption explicit; it is not the correctness test.

The reported CPU nanoseconds per event are an average across book, trade and sample events. They are neither per-trade latency nor wall-clock or tail latency. Allocated words per event measure cumulative allocation, not peak memory. Word size is printed in the metadata.

## Run

First run `dune build` and `dune runtest` in an existing OCaml environment. Then:

```sh
mkdir -p benchmark-results
dune exec --profile release bin/main.exe -- bench --count 100000 --seed 42 --sample-every 10 --window 128 --trials 5 > benchmark-results/window128-sample10.txt
```

Repeat with windows `1`, `32`, `128`, `1024` and sample intervals `2`, `10`, `100`, keeping the other arguments constant. These are suggested experiments, not measured results. Increase `--count` when the timer returns zero or trials are too short; the supported maximum is 2,000,000 events. Generation retains the entire event array during a benchmark, so memory usage grows with count.

Record the machine/CPU, operating system version, OCaml version, Dune version, build profile, GC settings if changed, and exact command alongside the raw trial rows. The executable prints runtime version, OS family, word size and input parameters, but not all hardware details. Avoid comparing runs with different compiler versions as if their seeded inputs were necessarily identical.

## Interpret

The final ratio is median reference CPU time divided by median planned CPU time. A ratio above 1 favors the planned engine; below 1 favors the reference. No minimum ratio is asserted in tests.

The planned window has O(1) summaries and amortized O(1) updates, while the reference folds O(N) retained trades per sample. One deque update can remove O(N) candidates; amortized complexity does not guarantee constant per-event latency. Frequent samples and larger occupied windows may make the difference clearer. Small windows or sparse sampling can favor the simpler reference despite its worse sample complexity. The planner, deques, feature boxing and allocation have costs. Report all configurations, including those where the reference is faster, and repeat noisy cases before drawing conclusions.

This experiment compares two complete implementations, so it cannot attribute every difference specifically to planning, running sums or monotonic deques. A separate controlled comparison would be needed to isolate the effect of the extrema algorithm. It uses synthetic data and makes no claim about real exchange traffic or production trading performance.
