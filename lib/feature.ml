type t = Mid | Spread | Imbalance | Trade_count | Volume | Mean_price | Vwap | Mean_delta
       | Min_price | Max_price | Price_range
type snapshot = (t * float option) list

let all = [Mid; Spread; Imbalance; Trade_count; Volume; Mean_price; Vwap; Mean_delta;
           Min_price; Max_price; Price_range]
let name = function
  | Mid -> "mid_ticks"
  | Spread -> "spread_ticks"
  | Imbalance -> "book_imbalance"
  | Trade_count -> "trade_count"
  | Volume -> "volume"
  | Mean_price -> "mean_trade_price_ticks"
  | Vwap -> "vwap_ticks"
  | Mean_delta -> "mean_trade_minus_mid_ticks"
  | Min_price -> "min_trade_price_ticks"
  | Max_price -> "max_trade_price_ticks"
  | Price_range -> "trade_price_range_ticks"

let parse text =
  if text = "all" then Ok all
  else
    let rec loop seen = function
      | [] -> if seen = [] then Error "choose at least one feature" else Ok (List.rev seen)
      | raw :: rest ->
          let item = String.trim raw in
          match List.find_opt (fun f -> name f = item) all with
          | None -> Error ("unknown feature: " ^ item)
          | Some f when List.mem f seen -> Error ("duplicate feature: " ^ item)
          | Some f -> loop (f :: seen) rest
    in
    loop [] (String.split_on_char ',' text)

let equal_value a b =
  match a, b with
  | None, None -> true
  | Some x, Some y ->
      Float.is_finite x && Float.is_finite y
      && abs_float (x -. y) <= 1e-10 *. max 1. (max (abs_float x) (abs_float y))
  | _ -> false

let rec equal_snapshot a b =
  match a, b with
  | [], [] -> true
  | (fa, va) :: aa, (fb, vb) :: bb -> fa = fb && equal_value va vb && equal_snapshot aa bb
  | _ -> false

let csv_header features = String.concat "," ("seq" :: List.map name features)
let csv_row ~seq values =
  let value = function None -> "NA" | Some x -> Printf.sprintf "%.10g" x in
  String.concat "," (string_of_int seq :: List.map (fun (_, v) -> value v) values)
