type measurement = {
  mode : string;
  trial : int;
  events : int;
  samples : int;
  cpu_seconds : float;
  allocated_words : float;
  checksum : float;
}
(* Input generation, a full differential check, engine construction, warm-up
    and a full major collection are excluded from each timed replay. *)
val run : count:int -> seed:int -> sample_every:int -> window:int -> trials:int ->
  (measurement list, string) result
