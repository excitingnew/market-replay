type t = {
  book : Event.book option ref;
  mutable last_seq : int;
  planner : Planner.t;
  selected : (Feature.t * float option ref) list;
}

let create ~window ~features =
  if features = [] || List.length features <> List.length (List.sort_uniq compare features) then
    Error "features must be nonempty and unique"
  else match Window.create window with
  | Error message -> Error message
  | Ok history ->
      let book = ref None in
      let mid_twice = ref 0 in
      let totals = ref (Window.summary history) in
      let slots = List.map (fun f -> f, ref None) Feature.all in
      let slot feature = List.assoc feature slots in
      let book_node : Planner.node = {
        name = "book"; eval_reads = []; eval = (fun () -> ());
        handlers = [{ on = Event.Book; reads = []; run = (fun event ->
            match event.Event.payload with
            | Event.Book_update b -> book := Some b
            | _ -> assert false) }]
      } in
      let window_node : Planner.node = {
        name = "window"; eval_reads = []; eval = (fun () -> totals := Window.summary history);
        handlers = [{ on = Event.Trade; reads = [Feature.name Feature.Mid];
          run = (fun event -> match event.Event.payload with
              | Event.Trade_print trade ->
                  Window.push history ~price:trade.price ~quantity:trade.quantity ~mid_twice:!mid_twice
              | _ -> assert false) }]
      } in
      let feature_node feature : Planner.node =
        let dependencies, evaluate = match feature with
          | Feature.Mid -> ["book"], (fun () ->
              match !book with
              | None -> None
              | Some b -> mid_twice := b.bid + b.ask; Some (float_of_int !mid_twice /. 2.))
          | Feature.Spread -> ["book"], (fun () ->
              Option.map (fun (b : Event.book) -> float_of_int (b.ask - b.bid)) !book)
          | Feature.Imbalance -> ["book"], (fun () ->
              Option.map (fun (b : Event.book) ->
                  float_of_int (b.bid_size - b.ask_size) /. float_of_int (b.bid_size + b.ask_size)) !book)
          | Feature.Trade_count -> ["window"], (fun () -> Some (float_of_int (!totals).count))
          | Feature.Volume -> ["window"], (fun () -> Some (Int64.to_float (!totals).volume))
          | Feature.Mean_price -> ["window"], (fun () -> (!totals).mean_price)
          | Feature.Vwap -> ["window"], (fun () -> (!totals).vwap)
          | Feature.Mean_delta -> ["window"], (fun () -> (!totals).mean_delta)
          | Feature.Min_price -> ["window"], (fun () -> (!totals).min_price)
          | Feature.Max_price -> ["window"], (fun () -> (!totals).max_price)
          | Feature.Price_range -> ["window"], (fun () -> (!totals).price_range) in
        { name = Feature.name feature; eval_reads = dependencies;
          eval = (fun () -> slot feature := evaluate ()); handlers = [] } in
      let nodes = book_node :: window_node :: List.map feature_node Feature.all in
      match Planner.create ~outputs:(List.map Feature.name features) nodes with
      | Error message -> Error message
      | Ok planner ->
          Ok { book; last_seq = 0; planner;
               selected = List.map (fun f -> f, slot f) features }

let process t event =
  match Event.validate ~last_seq:t.last_seq ~has_book:(Option.is_some !(t.book)) event with
  | Error message -> Error message
  | Ok () ->
      Planner.run t.planner event;
      t.last_seq <- event.Event.seq;
      if Event.kind event = Event.Sample then
        Ok (Some (List.map (fun (f, value) -> f, !value) t.selected))
      else Ok None

let plan t kind = Planner.describe t.planner kind
