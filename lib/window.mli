type t
type summary = {
  count : int;
  volume : int64;
  mean_price : float option;
  vwap : float option;
  mean_delta : float option;
  min_price : float option;
  max_price : float option;
  price_range : float option;
}
val create : int -> (t, string) result
(* Inputs must have passed Event.validate. mid_twice preserves half ticks exactly. *)
val push : t -> price:int -> quantity:int -> mid_twice:int -> unit
val summary : t -> summary
