# Rolling trade-price extrema

The engine now exposes `min_trade_price_ticks`, `max_trade_price_ticks` and `trade_price_range_ticks` over the last N trades. The window uses arrival order, not elapsed time or differences between sequence numbers. Quantities do not weight extrema; book updates and samples do not expire trades. No trades gives `NA`; one trade or equal prices gives range zero.

## Reference and optimized calculation

The reference scans its retained queue on every sample and finds the minimum and maximum alongside the existing sums. This is a direct O(N) calculation that does not use the optimized module.

`Extrema` maintains two array-backed deques of candidates. In the minimum deque, prices increase strictly from front to back; in the maximum deque, they decrease strictly. Candidates remain in arrival order. The front contains the current answer.

For each new trade:

1. Expire a candidate at the front if it belongs to the window slot being overwritten.
2. Remove candidates from the back while the new price is at least as good: less than or equal for minimum, greater than or equal for maximum.
3. Append the new candidate and advance the window slot modulo N.

A newer price that is equally good can replace an older one because it expires later. A worse older candidate can never become the answer while the better, newer candidate remains in the window. Consequently, candidates removed from the back are never needed again.

The slot is a bounded identifier, not an absolute event counter. Each slot is reused only after N trade arrivals. Before reuse, any surviving candidate for its old observation is necessarily at the front because it is the oldest retained trade. This avoids an ever-growing internal counter and makes expiration independent of gaps in input sequence numbers.

Each observation is appended once and removed at most once from each deque. Across T trades this gives O(T) work, hence amortized O(1) per trade. A single trade can still remove O(N) candidates. Bounds are read in O(1); the two arrays consume O(N) storage. These are algorithmic bounds, not benchmark measurements.

## Worked example

For N = 3:

| New price | Retained trades | Minimum | Maximum | Range |
| --- | --- | --- | --- | --- |
| 100 | 100 | 100 | 100 | 0 |
| 100 | 100, 100 | 100 | 100 | 0 |
| 102 | 100, 100, 102 | 100 | 102 | 2 |
| 103 | 100, 102, 103 | 100 | 103 | 3 |
| 104 | 102, 103, 104 | 102 | 104 | 2 |

The first 100 expiring must not remove the second 100 prematurely. The last row must remove the remaining 100. Both cases have explicit tests.

The supplied fixture has ranges `NA, 0, 7, 8, 8, 4` at its six samples. The repeated 8 includes a quote update without a trade: changing the current book must not change historical trade-price extrema.

## Verification and measurement

The test suite adds empty-state and capacity checks, duplicate extrema, increasing/decreasing/constant/alternating streams, repeated array wrap, invalid-event preservation, bounds and sequence-gap cases. It also compares every prefix of all 2,187 seven-price streams over three price values against a direct scan, for windows 1, 2, 3 and 8: 8,748 stream/window combinations. Existing randomized full-engine comparisons include extrema-only output selection.

These OCaml tests have not yet been run in the preparation environment. The fixture has been checked independently. The existing benchmark now computes all eleven features in both modes, but cannot isolate how much of a measured difference comes specifically from the deques. Follow [the benchmark protocol](BENCHMARKS.md) and report actual measurements before claiming a speed improvement.

## Objašnjenje na srpskom

Obična suma dozvoljava da oduzmeš izbačenu cenu. Minimum to ne dozvoljava: ako je izbačena baš najmanja cena, moraš znati koja je sledeća najmanja. Zato nam treba posebna struktura.

Za minimum čuvamo samo kandidate koji još mogu da postanu najmanji. Ako iza cene 105 stigne 102, staro 105 više nije potrebno u tom redu: novije 102 je manje i duže ostaje u prozoru. Ako stigne još jedno 102, zadržavamo novije. Za maksimum koristimo isto pravilo sa obrnutim poređenjem.

Čitaj ovim redom:

1. U `reference.ml` pronađi `bounds`: jednostavan prolaz kroz sve zadržane trgovine.
2. U `extrema.ml` pogledaj `candidate` i `deque`: slot označava mesto trgovine u kružnom prozoru, a `head` i `length` opisuju aktivni deo reda kandidata.
3. U `update` prvo prati izbacivanje zastarelog kandidata, zatim `while` petlju koja uklanja slabije kandidate.
4. U `push` vidi zašto istu funkciju pozivamo sa `<=` za minimum i `>=` za maksimum.
5. U `window.ml` pronađi gde se redovi ažuriraju i gde se njihovi rezultati pretvaraju u feature vrednosti.

Ručno nacrtaj red za minimum kroz primer `100, 100, 102, 103, 104`. Zašto na četvrtom koraku 100 još postoji, a na petom nestaje? Zatim nacrtaj red za maksimum pri rastućim cenama: u njemu je dovoljan samo najnoviji kandidat.

**Važno za složenost:** `while` može u jednom pozivu da izbaci mnogo elemenata. O(1) je amortizovana, a ne najgora složenost pojedinačnog poziva. Ukupno ne možemo izbaciti više kandidata nego što smo prethodno dodali.

Sledeća samostalna vežba je opisana na kraju [glavnog vodiča](LEARNING_SR.md). U opisu projekta možeš navesti da sadrži monotone redove i referentnu implementaciju; lični doprinos i rezultate merenja opiši prema onome što stvarno uradiš.
