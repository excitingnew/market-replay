open Market_replay

let usage = "market-replay\n\n\
  replay --input FILE [--window N] [--features all|NAME,...] [--mode planned|reference]\n\
  plan [--window N] [--features all|NAME,...]\n\
  generate [--count N] [--seed N] [--sample-every N]\n\
  bench [--count N] [--seed N] [--sample-every N] [--window N] [--trials N]\n\n\
Defaults: window=128, count=100000, seed=42, sample-every=10, trials=5.\n\
Input/output prices are integer ticks, not currency amounts. All generated data is synthetic.\n"

exception Cli_error of string
let get = function Ok x -> x | Error message -> raise (Cli_error message)

let parse allowed arguments =
  let values = Hashtbl.create 8 in
  let rec loop = function
    | [] -> values
    | key :: value :: rest ->
        if not (List.mem key allowed) then raise (Cli_error ("unknown option: " ^ key));
        if Hashtbl.mem values key then raise (Cli_error ("duplicate option: " ^ key));
        Hashtbl.add values key value;
        loop rest
    | [key] -> raise (Cli_error ("missing value for option: " ^ key)) in
  loop arguments

let text options key default = Option.value (Hashtbl.find_opt options key) ~default
let integer options key default =
  match Hashtbl.find_opt options key with
  | None -> default
  | Some raw -> (match int_of_string_opt raw with
      | Some n -> n
      | None -> raise (Cli_error (key ^ " expects an integer")))
let window options = integer options "--window" 128
let features options = get (Feature.parse (text options "--features" "all"))

let replay options =
  let path = text options "--input" "" in
  if path = "" then raise (Cli_error "replay requires --input FILE");
  let selected = features options in
  let process = match text options "--mode" "planned" with
    | "planned" -> Engine.process (get (Engine.create ~window:(window options) ~features:selected))
    | "reference" -> Reference.process (get (Reference.create ~window:(window options) ~features:selected))
    | _ -> raise (Cli_error "mode must be planned or reference") in
  print_endline (Feature.csv_header selected);
  get (Csv.iter_file path (fun event ->
      match process event with
      | Error message -> Error message
      | Ok None -> Ok ()
      | Ok (Some snapshot) -> print_endline (Feature.csv_row ~seq:event.Event.seq snapshot); Ok ()))

let plan options =
  let engine = get (Engine.create ~window:(window options) ~features:(features options)) in
  List.iter (fun kind ->
      Printf.printf "%s\n" (Event.kind_name kind);
      match Engine.plan engine kind with
      | [] -> print_endline "  (no actions)"
      | actions -> List.iter (fun action -> Printf.printf "  %s\n" action) actions)
    [Event.Book; Event.Trade; Event.Sample]

let generate options =
  (* Validate before printing the header. Iteration streams without keeping all events. *)
  let count = integer options "--count" 100000 in
  let seed = integer options "--seed" 42 in
  let sample_every = integer options "--sample-every" 10 in
  let header_printed = ref false in
  get (Synthetic.iter ~count ~seed ~sample_every (fun event ->
      if not !header_printed then begin print_endline Csv.header; header_printed := true end;
      print_endline (Csv.event_row event)))

let median values =
  let values = Array.of_list (List.sort Float.compare values) in
  let n = Array.length values in
  if n mod 2 = 1 then values.(n / 2)
  else (values.(n / 2 - 1) +. values.(n / 2)) /. 2.

let bench options =
  let count = integer options "--count" 100000 in
  let seed = integer options "--seed" 42 in
  let sample_every = integer options "--sample-every" 10 in
  let size = window options in
  let trials = integer options "--trials" 5 in
  let results = get (Bench.run ~count ~seed ~sample_every ~window:size ~trials) in
  Printf.printf "# ocaml=%s os_type=%s word_size=%d seed=%d count=%d sample_every=%d window=%d trials=%d\n"
    Sys.ocaml_version Sys.os_type Sys.word_size seed count sample_every size trials;
  print_endline "# timer=process_cpu_time; generation, checking, warmup and setup excluded";
  print_endline "mode,trial,events,samples,cpu_seconds,cpu_ns_per_event,allocated_words_per_event,checksum";
  List.iter (fun (m : Bench.measurement) ->
      let per_event = if m.cpu_seconds <= 0. then "NA"
        else Printf.sprintf "%.3f" (m.cpu_seconds *. 1e9 /. float_of_int m.events) in
      Printf.printf "%s,%d,%d,%d,%.9f,%s,%.3f,%.10g\n"
        m.mode m.trial m.events m.samples m.cpu_seconds per_event
        (m.allocated_words /. float_of_int m.events) m.checksum) results;
  let times mode = List.filter_map (fun (m : Bench.measurement) ->
      if m.mode = mode then Some m.cpu_seconds else None) results in
  let fast = median (times "planned") and slow = median (times "reference") in
  if fast > 0. && slow > 0. then
    Printf.printf "# median_reference_over_planned_cpu_ratio=%.4f\n" (slow /. fast)
  else print_endline "# median ratio unavailable: increase --count to exceed timer resolution"

let main () =
  match Array.to_list Sys.argv with
  | [_] | [_; "--help"] | [_; "help"] -> print_string usage
  | _ :: command :: arguments ->
      (match command with
       | "replay" -> replay (parse ["--input"; "--window"; "--features"; "--mode"] arguments)
       | "plan" -> plan (parse ["--window"; "--features"] arguments)
       | "generate" -> generate (parse ["--count"; "--seed"; "--sample-every"] arguments)
       | "bench" -> bench (parse ["--count"; "--seed"; "--sample-every"; "--window"; "--trials"] arguments)
       | _ -> raise (Cli_error ("unknown command: " ^ command)))
  | [] -> assert false

let () =
  try main () with
  | Cli_error message | Sys_error message -> prerr_endline ("error: " ^ message); exit 2
