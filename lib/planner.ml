type handler = { on : Event.kind; reads : string list; run : Event.t -> unit }
type node = {
  name : string;
  eval_reads : string list;
  eval : unit -> unit;
  handlers : handler list;
}
type action = Evaluate of node | Handle of string * handler
type t = { book : action array; trade : action array; sample : action array }
exception Invalid_graph of string

let create ~outputs nodes =
  try
    if outputs = [] then raise (Invalid_graph "choose at least one output");
    let registry = Hashtbl.create (List.length nodes) in
    List.iter (fun node ->
        if node.name = "" || Hashtbl.mem registry node.name then
          raise (Invalid_graph ("empty or duplicate node: " ^ node.name));
        Hashtbl.add registry node.name node;
        let kinds = List.map (fun h -> h.on) node.handlers in
        if List.length kinds <> List.length (List.sort_uniq compare kinds) then
          raise (Invalid_graph ("duplicate handler on node: " ^ node.name))) nodes;
    let get name = match Hashtbl.find_opt registry name with
      | Some node -> node
      | None -> raise (Invalid_graph ("unknown dependency/output: " ^ name)) in
    List.iter (fun n ->
        List.iter (fun d -> ignore (get d)) n.eval_reads;
        List.iter (fun h -> List.iter (fun d -> ignore (get d)) h.reads) n.handlers) nodes;
    let needed = Hashtbl.create (List.length nodes) in
    let rec reach name =
      if not (Hashtbl.mem needed name) then begin
        let node = get name in
        Hashtbl.add needed name ();
        List.iter reach node.eval_reads;
        List.iter (fun h -> List.iter reach h.reads) node.handlers
      end in
    List.iter reach outputs;
    let compile kind =
      let visiting = Hashtbl.create 16 and finished = Hashtbl.create 16 in
      let actions = ref [] in
      let visit key dependencies action =
        if Hashtbl.mem visiting key then raise (Invalid_graph ("dependency cycle at " ^ key));
        if not (Hashtbl.mem finished key) then begin
          Hashtbl.add visiting key ();
          dependencies ();
          Hashtbl.remove visiting key;
          Hashtbl.add finished key ();
          actions := action :: !actions
        end in
      let rec evaluate name =
        let node = get name in
        visit ("eval:" ^ name)
          (fun () -> handle node; List.iter evaluate node.eval_reads)
          (Evaluate node)
      and handle node =
        match List.find_opt (fun h -> h.on = kind) node.handlers with
        | None -> ()
        | Some h -> visit ("handle:" ^ node.name)
            (fun () -> List.iter evaluate h.reads) (Handle (node.name, h)) in
      List.iter (fun n -> if Hashtbl.mem needed n.name then handle n) nodes;
      if kind = Event.Sample then List.iter evaluate outputs;
      Array.of_list (List.rev !actions) in
    Ok { book = compile Event.Book; trade = compile Event.Trade; sample = compile Event.Sample }
  with Invalid_graph message -> Error message

let actions t = function Event.Book -> t.book | Event.Trade -> t.trade | Event.Sample -> t.sample
let run t event = Array.iter (function
    | Evaluate node -> node.eval ()
    | Handle (_, handler) -> handler.run event) (actions t (Event.kind event))
let describe t kind = Array.to_list (Array.map (function
    | Evaluate node -> "eval:" ^ node.name
    | Handle (name, _) -> "handle:" ^ name) (actions t kind))
