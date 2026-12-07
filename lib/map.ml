(* Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

open Types

let enemy_ids =
  [ "training_slime"; "sand_viper"; "dune_guard"; "mirage_wisp";
    "oasis_warden"; "camel_king" ]

let ordinary_ids = [ "training_slime"; "sand_viper"; "dune_guard"; "mirage_wisp" ]

let pick rng xs = List.nth xs (Random.State.int rng (List.length xs))

let generate rng =
  let row2_count = 2 + Random.State.int rng 2 in
  let row1_ids = [ 1; 2 ] in
  let row2_ids = List.init row2_count (fun i -> 3 + i) in
  let row3_fight = 3 + row2_count in
  let row3_elite = row3_fight + 1 in
  let rest_id = row3_elite + 1 in
  let boss_id = rest_id + 1 in
  let node id kind row next =
    { node_id = id; node_kind = kind; node_row = row; node_next = next }
  in
  let row1 =
    List.map (fun id -> node id (Fight (pick rng ordinary_ids)) 1 row2_ids) row1_ids
  in
  let row2 =
    List.map (fun id -> node id (Fight (pick rng ordinary_ids)) 2
      [ row3_fight; row3_elite ]) row2_ids
  in
  let row3 =
    [ node row3_fight (Fight (pick rng ordinary_ids)) 3 [ rest_id ];
      node row3_elite (Elite "oasis_warden") 3 [ rest_id ] ]
  in
  row1 @ row2 @ row3
  @ [ node rest_id Rest 4 [ boss_id ]; node boss_id (Boss "camel_king") 5 [] ]

let validate nodes =
  let errors = ref [] in
  let add message = errors := message :: !errors in
  let ids = List.map (fun n -> n.node_id) nodes in
  let row n = List.filter (fun node -> node.node_row = n) nodes in
  let fights ns = List.filter (function { node_kind = Fight _; _ } -> true | _ -> false) ns in
  let elites ns = List.filter (function { node_kind = Elite _; _ } -> true | _ -> false) ns in
  let rests ns = List.filter (function { node_kind = Rest; _ } -> true | _ -> false) ns in
  let bosses ns = List.filter (function { node_kind = Boss _; _ } -> true | _ -> false) ns in
  if nodes = [] then add "map is empty";
  if List.length ids <> List.length (List.sort_uniq compare ids) then
    add "map has duplicate node IDs";
  List.iter
    (fun n ->
      if n.node_id <= 0 then add (Printf.sprintf "node %d: ID must be positive" n.node_id);
      if n.node_row < 1 || n.node_row > 5 then
        add (Printf.sprintf "node %d: row must be between 1 and 5" n.node_id);
      if List.length n.node_next <> List.length (List.sort_uniq compare n.node_next) then
        add (Printf.sprintf "node %d: duplicate outgoing edge" n.node_id);
      List.iter
        (fun next_id ->
          match List.find_opt (fun x -> x.node_id = next_id) nodes with
          | None -> add (Printf.sprintf "node %d: edge to missing node %d" n.node_id next_id)
          | Some next when next.node_row <> n.node_row + 1 ->
              add (Printf.sprintf "node %d: edge must go to the next row" n.node_id)
          | Some _ -> ())
        n.node_next;
      if n.node_row < 5 && n.node_next = [] then
        add (Printf.sprintf "node %d: non-boss node has no outgoing edge" n.node_id);
      if n.node_row < 3 && (match n.node_kind with Elite _ -> true | _ -> false) then
        add (Printf.sprintf "node %d: elite appears before row 3" n.node_id))
    nodes;
  List.iter
    (fun r -> if row r = [] then add (Printf.sprintf "map is missing row %d" r))
    [ 1; 2; 3; 4; 5 ];
  if List.length (row 1) <> 2 || List.length (fights (row 1)) <> 2 then
    add "row 1 must contain exactly two fights";
  if not (List.length (fights (row 2)) = 2 || List.length (fights (row 2)) = 3)
     || List.length (row 2) <> List.length (fights (row 2)) then
    add "row 2 must contain two or three fights";
  if List.length (row 3) <> 2 || List.length (fights (row 3)) <> 1
     || List.length (elites (row 3)) <> 1 then
    add "row 3 must contain one fight and one elite";
  if List.length (row 4) <> 1 || List.length (rests (row 4)) <> 1 then
    add "row 4 must contain exactly one rest node";
  let row5_bosses = bosses (row 5) in
  let all_bosses = bosses nodes in
  if List.length all_bosses <> 1 then add "map must contain exactly one boss";
  if List.length row5_bosses <> 1 || List.length (row 5) <> 1 then
    add "boss must be alone in the final row";
  (match rests (row 4) with
   | [ rest ] ->
       List.iter
         (fun n ->
           if not (List.mem rest.node_id n.node_next) then
             add (Printf.sprintf "row 3 node %d must lead to the row 4 rest" n.node_id))
         (row 3);
       (match row5_bosses with
        | [ boss ] when not (List.mem boss.node_id rest.node_next) ->
            add "row 4 rest must lead to the boss"
        | _ -> ())
   | _ -> ());
  let starts = row 1 in
  let rec reachable seen = function
    | [] -> seen
    | id :: todo when List.mem id seen -> reachable seen todo
    | id :: todo ->
        let seen = id :: seen in
        let next = match List.find_opt (fun n -> n.node_id = id) nodes with
          | None -> [] | Some n -> n.node_next
        in
        reachable seen (next @ todo)
  in
  let reached = reachable [] (List.map (fun n -> n.node_id) starts) in
  List.iter
    (fun n -> if not (List.mem n.node_id reached) then
      add (Printf.sprintf "node %d is unreachable from row 1" n.node_id))
    nodes;
  let rec paths_to_boss visited id passed_rest =
    if List.mem (id, passed_rest) visited then visited
    else
      let visited = (id, passed_rest) :: visited in
      match List.find_opt (fun n -> n.node_id = id) nodes with
      | None -> visited
      | Some n ->
          let passed_rest = passed_rest || (match n.node_kind with Rest -> true | _ -> false) in
          (match n.node_kind with
           | Boss _ when not passed_rest -> add "a path reaches the boss without passing a rest node"
           | _ -> ());
          List.fold_left (fun seen next -> paths_to_boss seen next passed_rest)
            visited n.node_next
  in
  List.iter (fun n -> ignore (paths_to_boss [] n.node_id false)) starts;
  match List.rev !errors with [] -> Ok () | es -> Error es

let available nodes visited current =
  let ids =
    match current with
    | None ->
        List.filter (fun n -> n.node_row = 1) nodes |> List.map (fun n -> n.node_id)
    | Some id ->
        (match List.find_opt (fun n -> n.node_id = id) nodes with
         | None -> [] | Some n -> n.node_next)
  in
  List.filter (fun n -> List.mem n.node_id ids && not (List.mem n.node_id visited)) nodes
