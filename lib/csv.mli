val header : string
val parse_event : string -> (Event.t, string) result
val event_row : Event.t -> string
(* Read a strict eight-column format, requiring the header. Blank lines are
    ignored; quoting/escaping are deliberately unsupported. Errors include lines. *)
val iter_file : string -> (Event.t -> (unit, string) result) -> (unit, string) result
