type observation = { price : int; quantity : int; mid_twice : int }
type t = {
  window : int;
  features : Feature.t list;
  trades : observation Queue.t;
  mutable book : Event.book option;
  mutable last_seq : int;
}

let create ~window ~features =
  if features = [] || List.length features <> List.length (List.sort_uniq compare features) then
    Error "features must be nonempty and unique"
  else match Event.validate_window window with
  | Error message -> Error message
  | Ok () -> Ok { window; features; trades = Queue.create (); book = None; last_seq = 0 }

let snapshot t =
  let count = Queue.length t.trades in
  let volume = ref 0L and price_sum = ref 0L and notional = ref 0L and delta = ref 0L in
  let bounds = ref None in
  Queue.iter (fun trade ->
      let p = Int64.of_int trade.price and q = Int64.of_int trade.quantity in
      bounds := Some (match !bounds with
          | None -> trade.price, trade.price
          | Some (low, high) -> min low trade.price, max high trade.price);
      volume := Int64.add !volume q;
      price_sum := Int64.add !price_sum p;
      notional := Int64.add !notional (Int64.mul p q);
      delta := Int64.add !delta (Int64.of_int (2 * trade.price - trade.mid_twice))) t.trades;
  let average total divisor = if count = 0 then None else Some (Int64.to_float total /. divisor) in
  let value = function
    | Feature.Mid -> Option.map (fun (b : Event.book) -> float_of_int (b.bid + b.ask) /. 2.) t.book
    | Feature.Spread -> Option.map (fun (b : Event.book) -> float_of_int (b.ask - b.bid)) t.book
    | Feature.Imbalance -> Option.map (fun (b : Event.book) ->
        float_of_int (b.bid_size - b.ask_size) /. float_of_int (b.bid_size + b.ask_size)) t.book
    | Feature.Trade_count -> Some (float_of_int count)
    | Feature.Volume -> Some (Int64.to_float !volume)
    | Feature.Mean_price -> average !price_sum (float_of_int count)
    | Feature.Vwap -> average !notional (Int64.to_float !volume)
    | Feature.Mean_delta -> average !delta (2. *. float_of_int count)
    | Feature.Min_price -> Option.map (fun (low, _) -> float_of_int low) !bounds
    | Feature.Max_price -> Option.map (fun (_, high) -> float_of_int high) !bounds
    | Feature.Price_range -> Option.map (fun (low, high) -> float_of_int (high - low)) !bounds in
  List.map (fun f -> f, value f) t.features

let process t event =
  match Event.validate ~last_seq:t.last_seq ~has_book:(Option.is_some t.book) event with
  | Error message -> Error message
  | Ok () ->
      let result = match event.Event.payload with
        | Event.Book_update book -> t.book <- Some book; None
        | Event.Trade_print trade ->
            let book = Option.get t.book in
            Queue.add { price = trade.price; quantity = trade.quantity;
                        mid_twice = book.bid + book.ask } t.trades;
            if Queue.length t.trades > t.window then ignore (Queue.take t.trades);
            None
        | Event.Sample_request -> Some (snapshot t) in
      t.last_seq <- event.seq;
      Ok result
