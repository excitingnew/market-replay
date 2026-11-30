# Design decisions

## Scope and event order

The input describes one instrument in an already established total order. `seq` checks that order; it does not infer causality across feeds. There are no timestamps, exchange sequence recovery, order identifiers or time-based windows. A `BOOK` is a full best-bid/best-ask snapshot. A `TRADE` is an independent trade print, not a request to execute against the book.

This boundary keeps the project focused on history-dependent feature calculation. Synthetic trades happen within generated quotes, but validation deliberately permits trades outside the spread: enforcing a matching-engine model would be a different specification.

## Exact state, floating outputs

Input prices are integer ticks. Each retained trade stores `delta_twice = 2 * price - bid - ask`, preserving half-tick midpoints without rounding. Window sums use `Int64`, including price times quantity. With at most 100,000 trades, a maximum price of 1,000,000 and a maximum quantity of 10,000, aggregate notional is at most 10^15, safely within signed 64-bit range. Float conversion happens when reading features. CSV prints ten significant digits; tests compare full internal floats with a tolerance except for the golden formatted output.

The window is a fixed array with a next-write index. Once full, a new trade first subtracts the overwritten observation from the sums, replaces it, adds its contributions and advances the index. The running-sum update is O(1). Price extrema are maintained in two additional bounded monotonic deques: their update is amortized O(1), but one update may remove O(N) candidates. Summary work is O(1); total storage remains O(N), with larger constants for the additional arrays. Unlike a floating running sum, the bounded integer totals do not accumulate rounding drift through repeated eviction. See [price-range design](PRICE_RANGE.md) for expiration, equality and complexity details.

## Handlers and evaluations

A node has an evaluator and optionally a handler for each event kind. These serve different purposes:

- A handler observes the occurrence of an event and may update history.
- An evaluator refreshes a node's current value from its dependencies.

The graph is fixed at engine creation. The planner follows both evaluator dependencies and handler read dependencies from the requested outputs. It builds one action array for each event kind. Each action runs at most once in that array. Needed dependencies precede their consumers, including a dependency's handler for the current event. Missing nodes, duplicate definitions and cycles in reachable action dependencies are errors.

For all features, the meaningful trade path is:

```text
TRADE -> evaluate book -> evaluate midpoint -> append trade to window
SAMPLE -> evaluate book features and window summary -> evaluate selected outputs
BOOK -> replace book snapshot
```

The `book` evaluator itself is a no-op: its handler owns the snapshot. On a trade, midpoint evaluation captures the latest book before the window handler runs. On a sample, shared dependencies are evaluated once even when several features use them.

No input event is deduplicated based on its values. Two identical trade prints with distinct valid sequence numbers both enter the window. Output selection may remove an unused branch: requesting only midpoint produces no trade actions. Input validation still applies to all events.

Pruning is deliberately coarse. The window keeps all aggregate totals and both extrema deques whenever any window feature is needed, and an engine still allocates its window during construction even when only book features are selected. Graph planning removes runtime graph traversal; it does not remove OCaml closures, record allocation or garbage collection.

## Independent reference

`Reference` shares the event specification, validation and output naming, but neither `Window`, `Extrema` nor `Planner`. It keeps a bounded queue of raw observations, including each trade's original midpoint, and recomputes all rolling sums, minimum and maximum at every sample. Trade updates are O(1), samples are O(N), and storage is O(N).

Differential tests compare every emitted feature, not only a final checksum. The reference can still share a misunderstanding of the specification, which is why both implementations also use the hand-calculated fixture and targeted semantic tests.

## Worked example: historical midpoint

With a window of three trades:

1. Book 100/102 gives midpoint 101.
2. Trades at 100 with quantities 2 and 3 each have delta -1.
3. Book changes to 104/108, midpoint 106.
4. Trade at 107 with quantity 1 has delta +1.

The window's volume is 6, mean price is 307/3, VWAP is 607/6 and mean delta is (-1 - 1 + 1)/3 = -1/3. Replacing every historical midpoint with 106 would give the wrong mean delta.

Next, a trade at 108 with quantity 4 evicts the first trade. The remaining volume is 8, mean price is 105, VWAP is 839/8 = 104.875, and mean delta is (-1 + 1 + 2)/3 = 2/3. A later quote change alone leaves these trade statistics unchanged.

## Error behavior

The public engine validates a complete event before running any actions. A rejected input leaves the state and last accepted sequence number unchanged. This guarantee concerns validation errors; the generic planner does not implement transaction rollback for arbitrary user callbacks that raise exceptions. Built-in callbacks assume validated inputs and a successfully constructed graph.

The parser supports a small, explicit CSV dialect. File errors include line numbers where applicable. Blank data lines are skipped. A sample before a book is valid and yields missing book values. A trade before a book is invalid, even if only book features were selected, so the accepted input contract does not depend on output selection.

## Next experiments

Good extensions begin with a specification and a hand-worked case: a configurable trade-window return feature, a multi-instrument dispatcher with independent state, or a timestamp-based window with an explicit late-event policy. Each changes the model in a different way. A useful first performance experiment is varying sample frequency and window size; planning overhead may outweigh saved work on small workloads.

A Python/ML layer is outside this version. These features are inputs that a later model could consume, not a trained model or evidence of predictive power.
