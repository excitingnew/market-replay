type t
(* Independent queue-based implementation. It folds the complete retained
    trade window at each SAMPLE, without Planner or Window. *)
val create : window:int -> features:Feature.t list -> (t, string) result
val process : t -> Event.t -> (Feature.snapshot option, string) result
