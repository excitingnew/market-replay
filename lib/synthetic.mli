(** Synthetic single-instrument data, not a market model.
    Reproducible for a fixed seed and OCaml PRNG implementation/version. *)
val make : count:int -> seed:int -> sample_every:int -> (Event.t array, string) result
val iter : count:int -> seed:int -> sample_every:int -> (Event.t -> unit) -> (unit, string) result
