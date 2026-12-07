(* Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

open Types

let node_kind_to_json = function
  | Fight id -> `Assoc [ ("type", `String "fight"); ("enemy", `String id) ]
  | Elite id -> `Assoc [ ("type", `String "elite"); ("enemy", `String id) ]
  | Rest -> `Assoc [ ("type", `String "rest") ]
  | Boss id -> `Assoc [ ("type", `String "boss"); ("enemy", `String id) ]

let node_to_json node =
  `Assoc
    [ ("id", `Int node.node_id);
      ("row", `Int node.node_row);
      ("kind", node_kind_to_json node.node_kind);
      ("next", `List (List.map (fun id -> `Int id) node.node_next)) ]

let phase_to_json = function
  | On_map -> `Assoc [ ("type", `String "on_map") ]
  | Reward_pending offer ->
      `Assoc [ ("type", `String "reward_pending");
              ("offer", `List (List.map (fun id -> `String id) offer)) ]
  | Fighting enemy ->
      `Assoc [ ("type", `String "fighting"); ("enemy", `String enemy) ]
  | Won -> `Assoc [ ("type", `String "won") ]
  | Lost -> `Assoc [ ("type", `String "lost") ]

let to_json run =
  `Assoc
    [ ("version", `Int 1);
      ("seed", `Int run.run_seed);
      ("map", `List (List.map node_to_json run.run_map));
      ("current_node", (match run.run_current_node with None -> `Null | Some id -> `Int id));
      ("visited", `List (List.map (fun id -> `Int id) run.run_visited));
      ("deck", `List (List.map (fun id -> `String id) run.run_deck));
      ("hp", `Int run.run_hp);
      ("max_hp", `Int run.run_max_hp);
      ("gold", `Int run.run_gold);
      ("next_encounter", `Int run.run_next_encounter);
      ("phase", phase_to_json run.run_phase) ]

let ( let* ) = Result.bind

let field name = function
  | `Assoc fields ->
      (match List.assoc_opt name fields with
       | Some value -> Ok value
       | None -> Error (Printf.sprintf "%s: missing field" name))
  | _ -> Error "save: expected a JSON object"

let int_value name = function
  | `Int value -> Ok value
  | _ -> Error (Printf.sprintf "%s: expected an integer" name)

let string_value name = function
  | `String value -> Ok value
  | _ -> Error (Printf.sprintf "%s: expected a string" name)

let int_field name json = let* value = field name json in int_value name value

let int_list name = function
  | `List values ->
      let rec loop i acc = function
        | [] -> Ok (List.rev acc)
        | `Int n :: rest -> loop (i + 1) (n :: acc) rest
        | _ :: _ -> Error (Printf.sprintf "%s[%d]: expected an integer" name i)
      in
      loop 0 [] values
  | _ -> Error (Printf.sprintf "%s: expected a list" name)

let string_list name = function
  | `List values ->
      let rec loop i acc = function
        | [] -> Ok (List.rev acc)
        | `String s :: rest -> loop (i + 1) (s :: acc) rest
        | _ :: _ -> Error (Printf.sprintf "%s[%d]: expected a string" name i)
      in
      loop 0 [] values
  | _ -> Error (Printf.sprintf "%s: expected a list" name)

let int_list_field name json = let* value = field name json in int_list name value
let string_list_field name json = let* value = field name json in string_list name value

let parse_node index json =
  let prefix = Printf.sprintf "map[%d]" index in
  let get name =
    match field name json with
    | Ok value -> Ok value
    | Error _ -> Error (Printf.sprintf "%s.%s: missing or invalid field" prefix name)
  in
  let* node_id = let* value = get "id" in int_value (prefix ^ ".id") value in
  let* node_row = let* value = get "row" in int_value (prefix ^ ".row") value in
  let* next_json = get "next" in
  let* node_next = int_list (prefix ^ ".next") next_json in
  let* kind_json = get "kind" in
  let* kind_type =
    match field "type" kind_json with
    | Ok value -> string_value (prefix ^ ".kind.type") value
    | Error _ -> Error (prefix ^ ".kind.type: missing field")
  in
  let* node_kind =
    match kind_type with
    | "rest" -> Ok Rest
    | "fight" | "elite" | "boss" ->
        let* enemy =
          match field "enemy" kind_json with
          | Ok value -> string_value (prefix ^ ".kind.enemy") value
          | Error _ -> Error (prefix ^ ".kind.enemy: missing field")
        in
        Ok (match kind_type with
            | "fight" -> Fight enemy
            | "elite" -> Elite enemy
            | _ -> Boss enemy)
    | other -> Error (Printf.sprintf "%s.kind.type: unknown node kind %S" prefix other)
  in
  Ok { node_id; node_kind; node_row; node_next }

let map_value = function
  | `List nodes ->
      let rec loop i acc = function
        | [] -> Ok (List.rev acc)
        | node :: rest ->
            let* node = parse_node i node in
            loop (i + 1) (node :: acc) rest
      in
      loop 0 [] nodes
  | _ -> Error "map: expected a list"

let parse_phase json =
  let* ty =
    match field "type" json with
    | Ok value -> string_value "phase.type" value
    | Error _ -> Error "phase.type: missing field"
  in
  match ty with
  | "on_map" -> Ok On_map
  | "reward_pending" ->
      let* offer =
        match field "offer" json with
        | Ok value -> string_list "phase.offer" value
        | Error _ -> Error "phase.offer: missing field"
      in
      Ok (Reward_pending offer)
  | "fighting" -> Error "phase: cannot load a fighting run"
  | "won" | "lost" -> Error (Printf.sprintf "phase: cannot load a %s run" ty)
  | other -> Error (Printf.sprintf "phase.type: unknown phase %S" other)

let validate_history map current visited phase =
  let ids = List.map (fun node -> node.node_id) map in
  let known id = List.mem id ids in
  if List.length visited <> List.length (List.sort_uniq compare visited) then
    Error "visited: duplicate node ID"
  else if not (List.for_all known visited) then Error "visited: unknown node ID"
  else
    let expected_current =
      match List.rev visited with [] -> None | id :: _ -> Some id
    in
    if current <> expected_current then Error "current_node: does not match visited route"
    else
      let rec connected = function
        | [] | [ _ ] -> true
        | from_id :: (to_id :: _ as rest) ->
            (match List.find_opt (fun n -> n.node_id = from_id) map with
             | Some node when List.mem to_id node.node_next -> connected rest
             | _ -> false)
      in
      if not (connected visited) then Error "visited: nodes do not follow map edges"
      else
        match phase, current with
        | Reward_pending _, Some id ->
            (match List.find_opt (fun n -> n.node_id = id) map with
             | Some { node_kind = (Fight _ | Elite _); _ } -> Ok ()
             | _ -> Error "phase: reward is not attached to a fight node")
        | Reward_pending _, None -> Error "current_node: reward phase requires a current node"
        | _ -> Ok ()

let of_json content json =
  let* version = int_field "version" json in
  if version <> 1 then Error (Printf.sprintf "version: unsupported save version %d" version)
  else
    let* run_seed = int_field "seed" json in
    let* map_json = field "map" json in
    let* run_map = map_value map_json in
    let* current_json = field "current_node" json in
    let* run_current_node =
      match current_json with
      | `Null -> Ok None
      | `Int id -> Ok (Some id)
      | _ -> Error "current_node: expected an integer or null"
    in
    let* run_visited = int_list_field "visited" json in
    let* run_deck = string_list_field "deck" json in
    let* run_hp = int_field "hp" json in
    let* run_max_hp = int_field "max_hp" json in
    let* run_gold = int_field "gold" json in
    let* run_next_encounter = int_field "next_encounter" json in
    let* phase_json = field "phase" json in
    let* run_phase = parse_phase phase_json in
    if run_max_hp <= 0 then Error "max_hp: must be positive"
    else if run_hp < 1 || run_hp > run_max_hp then
      Error (Printf.sprintf "hp: must be between 1 and max_hp (%d)" run_max_hp)
    else if run_gold < 0 then Error "gold: must be non-negative"
    else if run_next_encounter < 0 then Error "next_encounter: must be non-negative"
    else
      let* () =
        match Map.validate run_map with
        | Ok () -> Ok ()
        | Error errors -> Error ("map: " ^ String.concat "; " errors)
      in
      let enemy_ids =
        List.filter_map
          (fun node -> match node.node_kind with
            | Fight id | Elite id | Boss id -> Some id
            | Rest -> None)
          run_map
      in
      let* () =
        match Validate.enemy_ids_known content enemy_ids with
        | Ok () -> Ok ()
        | Error errors -> Error ("map: " ^ String.concat "; " errors)
      in
      let offers = match run_phase with Reward_pending ids -> ids | _ -> [] in
      let* () =
        match Validate.card_ids_known content (run_deck @ offers) with
        | Ok () -> Ok ()
        | Error errors -> Error ("deck/phase.offer: " ^ String.concat "; " errors)
      in
      let* () = validate_history run_map run_current_node run_visited run_phase in
      Ok { run_seed; run_map; run_current_node; run_visited; run_deck;
           run_hp; run_max_hp; run_gold; run_next_encounter; run_phase }

let writable_phase = function On_map | Reward_pending _ -> true | _ -> false

let write path run =
  if not (writable_phase run.run_phase) then
    Error "phase: saves are allowed only on the map or reward screen"
  else
    try
      Yojson.Safe.to_file path (to_json run);
      Ok ()
    with Sys_error message -> Error (Printf.sprintf "save: %s" message)

let read content path =
  try of_json content (Yojson.Safe.from_file path) with
  | Sys_error message -> Error (Printf.sprintf "save: %s" message)
  | Yojson.Json_error message -> Error (Printf.sprintf "save: invalid JSON: %s" message)
