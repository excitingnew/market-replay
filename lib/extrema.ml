type candidate = { slot : int; price : int }
type deque = {
  items : candidate array;
  mutable head : int;
  mutable length : int;
}
type t = {
  minimum : deque;
  maximum : deque;
  mutable next_slot : int;
}

let create capacity =
  match Event.validate_window capacity with
  | Error message -> Error message
  | Ok () ->
      let make () = { items = Array.make capacity { slot = 0; price = 0 };
                      head = 0; length = 0 } in
      Ok { minimum = make (); maximum = make (); next_slot = 0 }

let update deque ~slot ~price ~dominates =
  let capacity = Array.length deque.items in
  (* Reusing a window slot expires its old observation. If it is still a
     candidate, it is the oldest candidate and therefore at the front. *)
  if deque.length > 0 && deque.items.(deque.head).slot = slot then begin
    deque.head <- (deque.head + 1) mod capacity;
    deque.length <- deque.length - 1
  end;
  (* A newer, equally good price also dominates the older one: it survives
     at least as long. Each candidate is inserted and removed at most once. *)
  while deque.length > 0
        && dominates price deque.items.((deque.head + deque.length - 1) mod capacity).price do
    deque.length <- deque.length - 1
  done;
  deque.items.((deque.head + deque.length) mod capacity) <- { slot; price };
  deque.length <- deque.length + 1

let push t ~price =
  update t.minimum ~slot:t.next_slot ~price ~dominates:( <= );
  update t.maximum ~slot:t.next_slot ~price ~dominates:( >= );
  t.next_slot <- (t.next_slot + 1) mod Array.length t.minimum.items

let bounds t =
  if t.minimum.length = 0 then None
  else Some (t.minimum.items.(t.minimum.head).price,
             t.maximum.items.(t.maximum.head).price)
