type observation = { price : int; quantity : int; delta_twice : int }
type t = {
  items : observation array;
  extrema : Extrema.t;
  mutable next : int;
  mutable count : int;
  mutable price_sum : int64;
  mutable volume : int64;
  mutable notional : int64;
  mutable delta_sum_twice : int64;
}
type summary = {
  count : int;
  volume : int64;
  mean_price : float option;
  vwap : float option;
  mean_delta : float option;
  min_price : float option;
  max_price : float option;
  price_range : float option;
}

let create capacity =
  match Extrema.create capacity with
  | Error message -> Error message
  | Ok extrema ->
      Ok { items = Array.make capacity { price = 0; quantity = 0; delta_twice = 0 };
           extrema; next = 0; count = 0; price_sum = 0L; volume = 0L; notional = 0L;
           delta_sum_twice = 0L }

let account t operation item =
  t.price_sum <- operation t.price_sum (Int64.of_int item.price);
  t.volume <- operation t.volume (Int64.of_int item.quantity);
  t.notional <- operation t.notional
      (Int64.mul (Int64.of_int item.price) (Int64.of_int item.quantity));
  t.delta_sum_twice <- operation t.delta_sum_twice (Int64.of_int item.delta_twice)

let push (t : t) ~price ~quantity ~mid_twice =
  if t.count = Array.length t.items then account t Int64.sub t.items.(t.next)
  else t.count <- t.count + 1;
  let item = { price; quantity; delta_twice = 2 * price - mid_twice } in
  t.items.(t.next) <- item;
  account t Int64.add item;
  Extrema.push t.extrema ~price;
  t.next <- (t.next + 1) mod Array.length t.items

let summary (t : t) =
  let min_price, max_price, price_range = match Extrema.bounds t.extrema with
    | None -> None, None, None
    | Some (low, high) -> Some (float_of_int low), Some (float_of_int high),
                         Some (float_of_int (high - low)) in
  if t.count = 0 then
    { count = 0; volume = 0L; mean_price = None; vwap = None; mean_delta = None;
      min_price; max_price; price_range }
  else
    { count = t.count; volume = t.volume;
      mean_price = Some (Int64.to_float t.price_sum /. float_of_int t.count);
      vwap = Some (Int64.to_float t.notional /. Int64.to_float t.volume);
      mean_delta = Some (Int64.to_float t.delta_sum_twice /. (2. *. float_of_int t.count));
      min_price; max_price; price_range }
