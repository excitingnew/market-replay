let source ~count ~seed ~sample_every =
  if count < 1 || count > 2_000_000 then Error "count must be in 1..2000000"
  else if seed < 0 then Error "seed must be nonnegative"
  else if sample_every < 2 || sample_every > count then
    Error "sample-every must be in 2..count"
  else
    let rng = Random.State.make [|seed|] in
    let seq = ref 0 in
    let book = ref { Event.bid = 10000; ask = 10002; bid_size = 10; ask_size = 20 } in
    Ok (fun () ->
        incr seq;
        let payload =
          if !seq = 1 then Event.Book_update !book
          else if !seq mod sample_every = 0 then Event.Sample_request
          else if Random.State.int rng 100 < 30 then begin
            let bid = max 100 (min 900000 ((!book).bid + Random.State.int rng 7 - 3)) in
            book := { Event.bid = bid; ask = bid + 1 + Random.State.int rng 5;
                      bid_size = 1 + Random.State.int rng 100;
                      ask_size = 1 + Random.State.int rng 100 };
            Event.Book_update !book
          end else
            Event.Trade_print { price = (!book).bid + Random.State.int rng ((!book).ask - (!book).bid + 1);
                                quantity = 1 + Random.State.int rng 20 } in
        { Event.seq = !seq; payload })

let make ~count ~seed ~sample_every =
  match source ~count ~seed ~sample_every with
  | Error message -> Error message
  | Ok next -> Ok (Array.init count (fun _ -> next ()))

let iter ~count ~seed ~sample_every consume =
  match source ~count ~seed ~sample_every with
  | Error message -> Error message
  | Ok next -> for _ = 1 to count do consume (next ()) done; Ok ()
