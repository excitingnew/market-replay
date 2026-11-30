type t

(** A bounded pair of monotonic deques over the last [capacity] trade prices. *)
val create : int -> (t, string) result

(** The price must have passed Event.validate. Amortized O(1), worst-case
    O(capacity) per push; quotes and samples must not call this function. *)
val push : t -> price:int -> unit

(** Minimum and maximum, or None before the first trade. O(1). *)
val bounds : t -> (int * int) option
