type t
val create : window:int -> features:Feature.t list -> (t, string) result
(* A rejected event leaves state and the accepted sequence unchanged.
    Only SAMPLE emits a snapshot. *)
val process : t -> Event.t -> (Feature.snapshot option, string) result
val plan : t -> Event.kind -> string list
