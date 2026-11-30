let header = "seq,type,bid_ticks,ask_ticks,bid_size,ask_size,price_ticks,quantity"
exception Bad_row of string

let parse_event line =
  try
    if String.contains line '"' then raise (Bad_row "quoted fields are not supported");
    let fields = Array.of_list (List.map String.trim (String.split_on_char ',' line)) in
    if Array.length fields <> 8 then raise (Bad_row "expected exactly 8 CSV fields");
    let integer index =
      let value = fields.(index) in
      if value = "" || not (String.for_all (fun c -> c >= '0' && c <= '9') value) then
        raise (Bad_row (Printf.sprintf "field %d must be an unsigned decimal integer" (index + 1)));
      match int_of_string_opt value with
      | Some n -> n
      | None -> raise (Bad_row (Printf.sprintf "field %d exceeds the integer range" (index + 1))) in
    let require_empty indices = List.iter (fun i ->
        if fields.(i) <> "" then raise (Bad_row (Printf.sprintf "unexpected value in field %d" (i + 1)))) indices in
    let seq = integer 0 in
    let payload = match fields.(1) with
      | "BOOK" ->
          require_empty [6; 7];
          Event.Book_update { bid = integer 2; ask = integer 3;
                              bid_size = integer 4; ask_size = integer 5 }
      | "TRADE" ->
          require_empty [2; 3; 4; 5];
          Event.Trade_print { price = integer 6; quantity = integer 7 }
      | "SAMPLE" -> require_empty [2; 3; 4; 5; 6; 7]; Event.Sample_request
      | value -> raise (Bad_row ("unknown event type: " ^ value)) in
    Ok { Event.seq = seq; payload }
  with Bad_row message -> Error message

let event_row event =
  let columns = match event.Event.payload with
    | Event.Book_update b ->
        ["BOOK"; string_of_int b.bid; string_of_int b.ask; string_of_int b.bid_size;
         string_of_int b.ask_size; ""; ""]
    | Event.Trade_print t -> ["TRADE"; ""; ""; ""; ""; string_of_int t.price; string_of_int t.quantity]
    | Event.Sample_request -> ["SAMPLE"; ""; ""; ""; ""; ""; ""] in
  String.concat "," (string_of_int event.seq :: columns)

let iter_file path consume =
  try
    let channel = open_in path in
    Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
        match input_line channel with
        | exception End_of_file -> Error "line 1: missing CSV header"
        | first when String.trim first <> header -> Error "line 1: unexpected CSV header"
        | _ ->
            let rec loop line_number =
              match input_line channel with
              | exception End_of_file -> Ok ()
              | line when String.trim line = "" -> loop (line_number + 1)
              | line ->
                  let result = match parse_event line with
                    | Error message -> Error message
                    | Ok event -> consume event in
                  match result with
                  | Ok () -> loop (line_number + 1)
                  | Error message -> Error (Printf.sprintf "line %d: %s" line_number message) in
            loop 2)
  with Sys_error message -> Error message
