type measurement = {
  mode : string;
  trial : int;
  events : int;
  samples : int;
  cpu_seconds : float;
  allocated_words : float;
  checksum : float;
}
exception Replay_error of string
let get = function Ok x -> x | Error message -> raise (Replay_error message)

let planned window =
  let engine = get (Engine.create ~window ~features:Feature.all) in
  Engine.process engine

let reference window =
  let engine = get (Reference.create ~window ~features:Feature.all) in
  Reference.process engine

let consume process events =
  let samples = ref 0 and checksum = ref 0. in
  Array.iter (fun event ->
      match get (process event) with
      | None -> ()
      | Some snapshot ->
          incr samples;
          List.iter (fun (_, value) ->
              match value with None -> () | Some v -> checksum := !checksum +. v) snapshot) events;
  !samples, !checksum

let allocated (s : Gc.stat) = s.minor_words +. s.major_words -. s.promoted_words

let measure ~mode ~trial ~window events =
  let process = if mode = "planned" then planned window else reference window in
  Gc.full_major ();
  let before = allocated (Gc.quick_stat ()) in
  let started = Sys.time () in
  let samples, checksum = consume process events in
  let elapsed = Sys.time () -. started in
  let words = allocated (Gc.quick_stat ()) -. before in
  { mode; trial; events = Array.length events; samples;
    cpu_seconds = elapsed; allocated_words = words; checksum }

let run ~count ~seed ~sample_every ~window ~trials =
  if trials < 1 || trials > 30 then Error "trials must be in 1..30"
  else try
    ignore (get (Event.validate_window window));
    let events = get (Synthetic.make ~count ~seed ~sample_every) in
    let fast = planned window and slow = reference window in
    Array.iter (fun event ->
        let a = get (fast event) and b = get (slow event) in
        let equal = match a, b with
          | None, None -> true
          | Some x, Some y -> Feature.equal_snapshot x y
          | _ -> false in
        if not equal then raise (Replay_error (Printf.sprintf "differential mismatch at seq %d" event.Event.seq))) events;
    ignore (consume (planned window) events);
    ignore (consume (reference window) events);
    let results = ref [] in
    for trial = 1 to trials do
      (* Alternate order to reduce systematic first/second-run bias. *)
      let modes = if trial mod 2 = 1 then ["planned"; "reference"] else ["reference"; "planned"] in
      List.iter (fun mode -> results := measure ~mode ~trial ~window events :: !results) modes
    done;
    Ok (List.rev !results)
  with Replay_error message -> Error message
