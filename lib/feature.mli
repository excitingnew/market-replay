type t = Mid | Spread | Imbalance | Trade_count | Volume | Mean_price | Vwap | Mean_delta
       | Min_price | Max_price | Price_range
type snapshot = (t * float option) list
val all : t list
val name : t -> string
val parse : string -> (t list, string) result
val equal_snapshot : snapshot -> snapshot -> bool
val csv_header : t list -> string
val csv_row : seq:int -> snapshot -> string
