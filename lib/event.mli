type kind = Book | Trade | Sample
type book = { bid : int; ask : int; bid_size : int; ask_size : int }
type trade = { price : int; quantity : int }
type payload = Book_update of book | Trade_print of trade | Sample_request
type t = { seq : int; payload : payload }

val kind : t -> kind
val kind_name : kind -> string
val max_price : int
val max_quantity : int
val max_window : int
val validate_window : int -> (unit, string) result
(* Validate before mutating any engine state. A trade needs an earlier quote.
    Prices are positive integer ticks, quantities are positive units. *)
val validate : last_seq:int -> has_book:bool -> t -> (unit, string) result
