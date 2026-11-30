open Market_replay

let get = function Ok x -> x | Error message -> failwith message
let check condition message = if not condition then failwith message
let error = function Error _ -> () | Ok _ -> failwith "expected an error"
let book seq bid ask = { Event.seq; payload = Event.Book_update { bid; ask; bid_size = 10; ask_size = 30 } }
let trade seq price quantity = { Event.seq; payload = Event.Trade_print { price; quantity } }
let sample seq = { Event.seq; payload = Event.Sample_request }
let create ?(window=3) ?(features=Feature.all) () = get (Engine.create ~window ~features)
let send engine event = ignore (get (Engine.process engine event))
let snapshot engine seq = match get (Engine.process engine (sample seq)) with
  | Some values -> values
  | None -> failwith "SAMPLE did not emit a snapshot"
let value values feature = List.assoc feature values
let close expected = function
  | Some actual -> check (Float.is_finite actual && abs_float (actual -. expected) < 1e-8)
      (Printf.sprintf "expected %.12g, got %.12g" expected actual)
  | None -> failwith "unexpected NA"

let read_file path =
  let channel = open_in path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let with_input contents run =
  let path = Filename.temp_file "market_replay_test_" ".csv" in
  Fun.protect ~finally:(fun () -> Sys.remove path) (fun () ->
      let channel = open_out path in
      Fun.protect ~finally:(fun () -> close_out_noerr channel)
        (fun () -> output_string channel contents);
      run path)

let golden process =
  let output = Buffer.create 512 in
  Buffer.add_string output (Feature.csv_header Feature.all ^ "\n");
  get (Csv.iter_file "../data/example.csv" (fun event ->
      match process event with
      | Error message -> Error message
      | Ok None -> Ok ()
      | Ok (Some values) ->
          Buffer.add_string output (Feature.csv_row ~seq:event.Event.seq values ^ "\n"); Ok ()));
  check (Buffer.contents output = read_file "../data/example.expected.csv") "golden CSV mismatch"

let check_extrema window prices =
  let extrema = get (Extrema.create window) in
  let history = Queue.create () in
  List.iter (fun price ->
      Extrema.push extrema ~price;
      Queue.add price history;
      if Queue.length history > window then ignore (Queue.take history);
      let expected = Queue.fold (fun (low, high) p -> min low p, max high p)
          (max_int, min_int) history in
      check (Extrema.bounds extrema = Some expected)
        (Printf.sprintf "extrema mismatch window=%d price=%d" window price)) prices

let tests = [
  "hand-calculated fixture: planned", (fun () -> golden (Engine.process (create ())));
  "hand-calculated fixture: reference", (fun () ->
      golden (Reference.process (get (Reference.create ~window:3 ~features:Feature.all))));
  "empty state produces NA prices and zero counts", (fun () ->
      let values = snapshot (create ()) 1 in
      List.iter (fun f -> check (value values f = None) "expected NA")
        [Feature.Mid; Feature.Spread; Feature.Imbalance; Feature.Mean_price; Feature.Vwap; Feature.Mean_delta;
         Feature.Min_price; Feature.Max_price; Feature.Price_range];
      close 0. (value values Feature.Trade_count); close 0. (value values Feature.Volume));
  "same-price trades are not deduplicated", (fun () ->
      let engine = create () in
      send engine (book 1 100 102);
      send engine (trade 2 100 2); send engine (trade 3 100 3);
      let values = snapshot engine 4 in
      close 2. (value values Feature.Trade_count); close 5. (value values Feature.Volume));
  "quote change preserves trade-time mid", (fun () ->
      let engine = create () in
      send engine (book 1 100 102); send engine (trade 2 100 1);
      send engine (book 3 110 112);
      let values = snapshot engine 4 in
      close 111. (value values Feature.Mid); close (-1.) (value values Feature.Mean_delta));
  "half tick mid is retained exactly", (fun () ->
      let engine = create () in
      send engine (book 1 100 101); send engine (trade 2 100 1);
      let values = snapshot engine 3 in
      close 100.5 (value values Feature.Mid); close (-0.5) (value values Feature.Mean_delta));
  "window one evicts every previous trade", (fun () ->
      let engine = create ~window:1 () in
      send engine (book 1 100 102); send engine (trade 2 100 2); send engine (trade 3 102 7);
      let values = snapshot engine 4 in
      close 1. (value values Feature.Trade_count); close 7. (value values Feature.Volume);
      close 102. (value values Feature.Vwap);
      close 102. (value values Feature.Min_price); close 102. (value values Feature.Max_price);
      close 0. (value values Feature.Price_range));
  "volume-weighted and unweighted means differ", (fun () ->
      let engine = create () in
      send engine (book 1 100 104); send engine (trade 2 100 1); send engine (trade 3 104 3);
      let values = snapshot engine 4 in
      close 102. (value values Feature.Mean_price); close 103. (value values Feature.Vwap));
  "locked quote allowed", (fun () ->
      let engine = create () in send engine (book 1 100 100);
      close 0. (value (snapshot engine 2) Feature.Spread));
  "invalid events do not consume sequence or change state", (fun () ->
      let engine = create () in
      send engine (book 1 100 102);
      error (Engine.process engine (book 2 105 100));
      error (Engine.process engine (trade 2 100 0));
      send engine (trade 2 101 2);
      error (Engine.process engine (book 1 200 202));
      let values = snapshot engine 3 in
      close 101. (value values Feature.Mid); close 2. (value values Feature.Volume));
  "trade before quote rejected without consuming sequence", (fun () ->
      let engine = create () in error (Engine.process engine (trade 1 100 1));
      send engine (book 1 100 102));
  "sequence gaps allowed but duplicates rejected", (fun () ->
      let engine = create () in send engine (book 5 100 102);
      error (Engine.process engine (sample 5)); ignore (snapshot engine 100));
  "window bounds and empty feature set", (fun () ->
      List.iter (fun window -> error (Engine.create ~window ~features:Feature.all)) [0; -1; 100001];
      error (Engine.create ~window:3 ~features:[]);
      error (Engine.create ~window:3 ~features:[Feature.Mid; Feature.Mid]));
  "price and size bounds", (fun () ->
      let validate = Event.validate ~last_seq:0 ~has_book:true in
      List.iter (fun event -> error (validate event))
        [trade 1 0 1; trade 1 1000001 1; trade 1 1 10001; trade 0 1 1;
         { Event.seq = 1; payload = Event.Book_update { bid = 1; ask = 2; bid_size = 0; ask_size = 1 } }]);
  "upper numeric bounds and repeated ring wrap", (fun () ->
      let engine = create ~window:2 () in
      send engine (book 1 999999 1000000);
      for seq = 2 to 1001 do send engine (trade seq 1000000 10000) done;
      let values = snapshot engine 1002 in
      close 20000. (value values Feature.Volume); close 1000000. (value values Feature.Vwap);
      close 0.5 (value values Feature.Mean_delta));
  "selected roots prune trade processing", (fun () ->
      let engine = create ~features:[Feature.Mid] () in
      check (Engine.plan engine Event.Trade = []) "unexpected trade actions";
      send engine (book 1 100 102); send engine (trade 2 100 1);
      let values = snapshot engine 3 in
      check (List.length values = 1) "unexpected output columns";
      close 101. (value values Feature.Mid));
  "shared dependency evaluated once per sample", (fun () ->
      let calls = ref 0 in
      let node name deps eval : Planner.node = { name; eval_reads = deps; eval; handlers = [] } in
      let planner = get (Planner.create ~outputs:["b"; "c"]
          [node "a" [] (fun () -> incr calls); node "b" ["a"] ignore; node "c" ["a"] ignore]) in
      Planner.run planner (sample 1); check (!calls = 1) "dependency evaluated more than once";
      Planner.run planner (sample 2); check (!calls = 2) "second event was lost");
  "handler dependencies precede consumer regardless of declaration order", (fun () ->
      let log = ref [] in
      let add x = log := x :: !log in
      let a : Planner.node = { name = "a"; eval_reads = []; eval = (fun () -> add "eval a");
        handlers = [{ on = Event.Trade; reads = []; run = (fun _ -> add "handle a") }] } in
      let b : Planner.node = { name = "b"; eval_reads = ["a"]; eval = (fun () -> add "eval b"); handlers = [] } in
      let c : Planner.node = { name = "c"; eval_reads = []; eval = ignore;
        handlers = [{ on = Event.Trade; reads = ["b"]; run = (fun _ -> add "handle c") }] } in
      let planner = get (Planner.create ~outputs:["c"] [c; b; a]) in
      Planner.run planner (trade 1 100 1);
      check (List.rev !log = ["handle a"; "eval a"; "eval b"; "handle c"]) "bad action ordering");
  "planner rejects cycles, missing nodes and duplicates", (fun () ->
      let node name deps : Planner.node = { name; eval_reads = deps; eval = ignore; handlers = [] } in
      error (Planner.create ~outputs:["a"] [node "a" ["b"]; node "b" ["a"]]);
      error (Planner.create ~outputs:["a"] [node "a" ["missing"]]);
      error (Planner.create ~outputs:["a"] [node "a" []; node "a" []]);
      error (Planner.create ~outputs:["missing"] [node "a" []]);
      error (Planner.create ~outputs:[] [node "a" []]));
  "planner rejects handler/eval cycles and duplicate subscriptions", (fun () ->
      let h : Planner.handler = { on = Event.Trade; reads = ["a"]; run = ignore } in
      let a : Planner.node = { name = "a"; eval_reads = []; eval = ignore; handlers = [h] } in
      error (Planner.create ~outputs:["a"] [a]);
      error (Planner.create ~outputs:["a"] [{ a with handlers = [h; h] }]));
  "CSV strict parsing and round trips", (fun () ->
      List.iter (fun event -> check (get (Csv.parse_event (Csv.event_row event)) = event) "round trip mismatch")
        [book 1 100 102; trade 2 101 4; sample 3];
      List.iter (fun line -> error (Csv.parse_event line))
        ["1,BOOK,100,102"; "1,UNKNOWN,,,,,,"; "1,SAMPLE,1,,,,,";
         "1,TRADE,,,,,bad,1"; "1,TRADE,,,,,100,1,extra";
         "1,TRADE,,,,,0x10,1"; "1,TRADE,,,,,\"100\",1";
         "99999999999999999999999999999,SAMPLE,,,,,,"]);
  "CSV file reader reports the failing line and stops", (fun () ->
      let seen = ref 0 in
      with_input (Csv.header ^ "\n1,BOOK,100,102,10,30,,\n2,UNKNOWN,,,,,,\n3,SAMPLE,,,,,,\n")
        (fun path ->
          let result = Csv.iter_file path (fun _ -> incr seen; Ok ()) in
          check (result = Error "line 3: unknown event type: UNKNOWN") "missing line context";
          check (!seen = 1) "reader continued past invalid row");
      with_input "" (fun path -> error (Csv.iter_file path (fun _ -> Ok ())));
      with_input "bad header\n" (fun path -> error (Csv.iter_file path (fun _ -> Ok ()))));
  "CSV reader propagates semantic errors and accepts blank lines", (fun () ->
      with_input (Csv.header ^ "\n\n1,TRADE,,,,,100,1\n") (fun path ->
          let engine = create () in
          let result = Csv.iter_file path (fun event ->
              match Engine.process engine event with Ok _ -> Ok () | Error message -> Error message) in
          check (result = Error "line 3: trade requires an earlier BOOK event") "wrong semantic error");
      with_input (Csv.header ^ "\n\n1,SAMPLE,,,,,,\n\n") (fun path ->
          let seen = ref 0 in get (Csv.iter_file path (fun _ -> incr seen; Ok ()));
          check (!seen = 1) "blank line handling failed"));
  "feature selection rejects misspellings and duplicates", (fun () ->
      error (Feature.parse "mid"); error (Feature.parse "mid_ticks,mid_ticks"); error (Feature.parse "");
      check (get (Feature.parse "volume, mid_ticks") = [Feature.Volume; Feature.Mid]) "wrong feature order");
  "generator reproducibility and parameter validation", (fun () ->
      let make seed = get (Synthetic.make ~count:100 ~seed ~sample_every:5) in
      check (make 42 = make 42) "seed did not reproduce input";
      check (make 42 <> make 43) "distinct seeds unexpectedly identical";
      error (Synthetic.make ~count:100 ~seed:(-1) ~sample_every:5);
      error (Synthetic.make ~count:100 ~seed:1 ~sample_every:1));
  "randomized differential replay across windows and selections", (fun () ->
      for seed = 0 to 19 do
        let events = get (Synthetic.make ~count:1000 ~seed ~sample_every:7) in
        List.iter (fun window ->
            List.iter (fun features ->
                let fast = create ~window ~features () in
                let slow = get (Reference.create ~window ~features) in
                Array.iter (fun event ->
                    match get (Engine.process fast event), get (Reference.process slow event) with
                    | None, None -> ()
                    | Some a, Some b -> check (Feature.equal_snapshot a b)
                        (Printf.sprintf "differential mismatch seed=%d window=%d seq=%d" seed window event.Event.seq)
                    | _ -> failwith "emission mismatch") events)
              [Feature.all; [Feature.Mid]; [Feature.Mean_delta; Feature.Vwap];
               [Feature.Min_price; Feature.Max_price; Feature.Price_range]]) [1; 3; 32]
      done);
  "extra SAMPLE events do not alter trade history", (fun () ->
      let fast = create () and sparse = create () in
      List.iter (send fast) [book 1 100 102; trade 2 100 1; sample 3; sample 4; trade 5 102 2];
      List.iter (send sparse) [book 1 100 102; trade 2 100 1; trade 5 102 2];
      check (Feature.equal_snapshot (snapshot fast 6) (snapshot sparse 6)) "sampling changed history");
  "extrema empty state and capacity bounds", (fun () ->
      check (Extrema.bounds (get (Extrema.create 3)) = None) "empty extrema must be None";
      List.iter (fun n -> error (Extrema.create n)) [0; -1; Event.max_window + 1]);
  "equal candidates survive the older occurrence expiring", (fun () ->
      let extrema = get (Extrema.create 3) in
      List.iter (fun price -> Extrema.push extrema ~price) [100; 100; 102; 103];
      check (Extrema.bounds extrema = Some (100, 103)) "newer equal minimum lost";
      Extrema.push extrema ~price:104;
      check (Extrema.bounds extrema = Some (102, 104)) "expired minimum retained";
      check_extrema 3 [104; 104; 102; 101; 100]);
  "monotone and alternating prices survive repeated deque wrap", (fun () ->
      List.iter (fun window ->
          check_extrema window (List.init 2000 (fun i -> 100 + i));
          check_extrema window (List.init 2000 (fun i -> 2100 - i));
          check_extrema window (List.init 2000 (fun i -> if i mod 2 = 0 then 1 else Event.max_price));
          check_extrema window (List.init 2000 (fun _ -> 100))) [1; 2; 7; 32]);
  "exhaustive short streams match a scanned window at every trade", (fun () ->
      let rec enumerate remaining reversed =
        if remaining = 0 then
          List.iter (fun window -> check_extrema window (List.rev reversed)) [1; 2; 3; 8]
        else List.iter (fun price -> enumerate (remaining - 1) (price :: reversed)) [100; 101; 102] in
      enumerate 7 []);
  "price range ignores quantities, quote changes and sequence gaps", (fun () ->
      let engine = create ~window:2 ~features:[Feature.Min_price; Feature.Max_price; Feature.Price_range] () in
      send engine (book 1 100 102); send engine (trade 2 100 10000); send engine (trade 10 104 1);
      send engine (book 1000 200 202);
      let before = snapshot engine 2000 in
      close 100. (value before Feature.Min_price); close 104. (value before Feature.Max_price);
      close 4. (value before Feature.Price_range);
      check (Feature.equal_snapshot before (snapshot engine 3000)) "sampling changed range";
      send engine (trade 4000 103 2);
      let after = snapshot engine 5000 in
      close 103. (value after Feature.Min_price); close 104. (value after Feature.Max_price);
      close 1. (value after Feature.Price_range));
  "invalid trade cannot evict extrema and maximum tick range is exact", (fun () ->
      let engine = create ~window:2 () in
      send engine (book 1 100 102);
      send engine (trade 2 1 1); send engine (trade 3 Event.max_price 1);
      error (Engine.process engine (trade 4 100 0));
      let values = snapshot engine 4 in
      close 1. (value values Feature.Min_price);
      close (float_of_int Event.max_price) (value values Feature.Max_price);
      close (float_of_int (Event.max_price - 1)) (value values Feature.Price_range));
  "benchmark smoke checks results without asserting speed", (fun () ->
      let results = get (Bench.run ~count:100 ~seed:42 ~sample_every:5 ~window:3 ~trials:2) in
      check (List.length results = 4) "wrong number of benchmark rows";
      List.iter (fun (m : Bench.measurement) ->
          check (m.events = 100 && m.samples = 20 && Float.is_finite m.checksum) "bad benchmark counters") results);
]

let () =
  let failures = ref 0 in
  List.iter (fun (name, run) ->
      try run (); Printf.printf "PASS %s\n%!" name
      with exn -> incr failures; Printf.eprintf "FAIL %s: %s\n%!" name (Printexc.to_string exn)) tests;
  Printf.printf "%d tests, %d failures\n" (List.length tests) !failures;
  if !failures > 0 then exit 1
