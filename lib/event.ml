type kind = Book | Trade | Sample
type book = { bid : int; ask : int; bid_size : int; ask_size : int }
type trade = { price : int; quantity : int }
type payload = Book_update of book | Trade_print of trade | Sample_request
type t = { seq : int; payload : payload }

let max_price = 1_000_000
let max_quantity = 10_000
let max_window = 100_000

let kind event =
  match event.payload with
  | Book_update _ -> Book
  | Trade_print _ -> Trade
  | Sample_request -> Sample

let kind_name = function Book -> "BOOK" | Trade -> "TRADE" | Sample -> "SAMPLE"
let within bound x = x > 0 && x <= bound

let validate_window window =
  if within max_window window then Ok ()
  else Error "window must be in 1..100000"

let validate ~last_seq ~has_book event =
  if event.seq <= 0 || event.seq <= last_seq then
    Error "sequence numbers must be positive and strictly increasing"
  else
    match event.payload with
    | Book_update b ->
        if not (within max_price b.bid && within max_price b.ask) then
          Error "quote prices must be in 1..1000000 ticks"
        else if b.bid > b.ask then Error "crossed quote: bid exceeds ask"
        else if not (within max_quantity b.bid_size && within max_quantity b.ask_size) then
          Error "quote sizes must be in 1..10000 units"
        else Ok ()
    | Trade_print t ->
        if not (within max_price t.price) then Error "trade price must be in 1..1000000 ticks"
        else if not (within max_quantity t.quantity) then Error "trade quantity must be in 1..10000 units"
        else if not has_book then Error "trade requires an earlier BOOK event"
        else Ok ()
    | Sample_request -> Ok ()
