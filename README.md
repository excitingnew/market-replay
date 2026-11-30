# Market Replay

An educational OCaml engine that replays market events and computes features from their history. It includes a dependency planner, a bounded rolling trade window, an independent reference implementation, synthetic data, tests and a comparative benchmark.

**Validation status:** the initial implementation has been reviewed and the small fixture independently checked, but it has **not been compiled or executed in OCaml** in the preparation environment. OCaml and Dune were unavailable; no software was installed. Tests and benchmark measurements must still be run. See [validation](docs/VALIDATION.md).

## The problem

Two trades at the same price are still two trades. A later quote must not change the midpoint recorded for an earlier trade. This project makes those event-history rules explicit while separating state updates from feature evaluation.

The engine accepts three event types for one instrument:

- `BOOK`: replace the best bid, best ask and their sizes.
- `TRADE`: record a trade and the midpoint at that moment.
- `SAMPLE`: emit the selected features without adding a trade.

This is a feature computation project, not an exchange matching engine. Book events are complete top-of-book snapshots, and trade prints do not modify quoted sizes. All included data is synthetic.

## Run with an existing OCaml environment

Requirements: **OCaml 4.14 or later** and **Dune 3.8 or later**. There are no third-party OCaml library dependencies. Run these commands from the project directory:

```sh
dune build
dune runtest
dune exec bin/main.exe -- replay --input data/example.csv --window 3
```

Compare the planned engine with the checked example:

```sh
dune exec bin/main.exe -- replay --input data/example.csv --window 3 > example.actual.csv
diff -u data/example.expected.csv example.actual.csv
```

An empty diff means the printed output matches. The test suite also checks the reference implementation against the same fixture.

Inspect which actions execute for each event kind:

```sh
dune exec bin/main.exe -- plan --features mid_ticks
dune exec bin/main.exe -- plan --features vwap_ticks,mean_trade_minus_mid_ticks
```

Generate a larger input and replay it:

```sh
dune exec bin/main.exe -- generate --count 100000 --seed 42 --sample-every 10 > synthetic.csv
dune exec bin/main.exe -- replay --input synthetic.csv --window 128 --features mid_ticks,vwap_ticks
dune exec bin/main.exe -- replay --input synthetic.csv --window 128 --mode reference
```

The seed reproduces a stream within the same OCaml PRNG implementation; identical streams across OCaml versions are not guaranteed. `--count` includes all event kinds. `--sample-every 10` emits a sample at sequence numbers 10, 20, etc.

## Features

For the last `N` trades, let `p` be price, `q` quantity and `m_at_trade` the midpoint saved when that trade arrived. `N` is configured by `--window` and counts trades, not seconds or input rows.

| Output | Definition |
| --- | --- |
| `mid_ticks` | Current `(bid + ask) / 2` |
| `spread_ticks` | Current `ask - bid` |
| `book_imbalance` | Current `(bid_size - ask_size) / (bid_size + ask_size)` |
| `trade_count` | Number of trades currently in the window |
| `volume` | Sum of window quantities |
| `mean_trade_price_ticks` | Unweighted mean of window prices |
| `vwap_ticks` | `sum(p * q) / sum(q)` |
| `mean_trade_minus_mid_ticks` | Unweighted mean of `p - m_at_trade` |
| `min_trade_price_ticks` | Lowest trade price in the window |
| `max_trade_price_ticks` | Highest trade price in the window |
| `trade_price_range_ticks` | Window maximum minus window minimum |

Prices use integer **ticks**, without an assumed currency or tick value. Midpoints may be half ticks. Before any trades, count and volume are zero; trade averages, extrema and range are `NA`. A single trade has range zero. Before any book, book features are also `NA`.

The price range describes the extent of recent trade prices. It is neither statistical variance nor a trading signal. It ignores quantities and counts only trades toward the window. [Read the algorithm and worked example](docs/PRICE_RANGE.md).

```sh
dune exec bin/main.exe -- replay --input data/example.csv --window 3 --features min_trade_price_ticks,max_trade_price_ticks,trade_price_range_ticks
```

## Input and errors

The CSV header must be:

```csv
seq,type,bid_ticks,ask_ticks,bid_size,ask_size,price_ticks,quantity
```

Every row has eight fields. Fields unrelated to its event type must be empty; quoted CSV fields are deliberately unsupported. See [the fixture](data/example.csv).

- Sequence numbers are positive and strictly increasing; gaps are allowed.
- Prices must be in `1..1000000`; sizes and quantities in `1..10000`.
- The window must be in `1..100000` trades.
- A trade needs an earlier valid book. Trades need not be inside the current spread.
- Locked quotes (`bid = ask`) are accepted; crossed quotes (`bid > ask`) are rejected.
- Invalid events are rejected before engine state or the sequence number changes.

CLI errors go to stderr and return exit code 2. Replay streams its output, so a failing file can leave a header and earlier valid rows on stdout. Check the exit status before treating an output file as complete.

## Implementation and checks

The planned engine compiles action arrays at startup. Selected output dependencies determine which handlers are active. A ring buffer maintains exact integer totals, and two monotonic deques maintain price extrema. Trade updates are amortized O(1), with O(N) worst-case work for an individual trade; reading the window summary is O(1). Output evaluation converts totals to floats. The reference engine keeps a queue and independently scans the retained trades on each sample, including for minimum and maximum.

The 34 named tests cover the checked fixture, repeated prices, trade-time midpoints, half ticks, eviction, input validation, dependency ordering, pruning, cycles, CSV handling and seeded differential replay. Extrema tests include equal candidates, monotone streams, repeated wraparound and exhaustive short streams. The randomized test compares 240 traces across seeds, windows and feature selections. These tests are written but have not yet been executed here.

```sh
dune exec --profile release bin/main.exe -- bench --count 100000 --seed 42 --sample-every 10 --window 128 --trials 5
```

The benchmark checks both implementations before timing them, then reports process CPU time and allocated words per event. No measured speedup is claimed. Read [benchmark methodology](docs/BENCHMARKS.md) before interpreting results.

## Read the code

| File | Role |
| --- | --- |
| `lib/event.ml` | Event types and validation |
| `lib/window.ml` | Ring buffer and exact rolling totals |
| `lib/extrema.ml` | Bounded monotonic deques for rolling minimum and maximum |
| `lib/planner.ml` | Dependency validation and per-event action planning |
| `lib/engine.ml` | Feature graph and planned replay |
| `lib/reference.ml` | Independent queue-based calculation |
| `lib/csv.ml` / `lib/synthetic.ml` | Input parsing and synthetic generation |
| `lib/bench.ml` | Correctness gate, warmup and timing |
| `bin/main.ml` | Command-line entry point |
| `test/test_market_replay.ml` | Tests |

See [design decisions](docs/DESIGN.md) and the [step-by-step Serbian learning guide](docs/LEARNING_SR.md).

## Inspiration and scope

Inspired by Jane Street's public article [Flex Model: an event-driven feature engineering system](https://blog.janestreet.com/flex-model-an-event-driven-feature-engineering-system/), especially the distinction between event handling and evaluation. This independent educational implementation uses standard OCaml; it is not Jane Street code and is not affiliated with the firm.

The initial implementation was prepared with AI assistance for subsequent study and extension. It allocates memory, uses synthetic data and models one instrument. It does not implement live feeds, order-level books, execution, predictions or production latency guarantees. See the design document for deliberate simplifications and possible next experiments.
