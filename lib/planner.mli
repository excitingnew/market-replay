type handler = { on : Event.kind; reads : string list; run : Event.t -> unit }
type node = {
  name : string;
  eval_reads : string list;
  eval : unit -> unit;
  handlers : handler list;
}
type t
(* Resolve the reachable graph and compile an action array per event kind.
    SAMPLE evaluates selected outputs. Reachable handlers see every event of
    their subscribed kind. Reachable action cycles, missing dependencies and
    duplicate definitions are errors. *)
val create : outputs:string list -> node list -> (t, string) result
val run : t -> Event.t -> unit
val describe : t -> Event.kind -> string list
