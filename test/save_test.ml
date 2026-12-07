(* Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

open OUnit2
open Types

let content = match Loader.load "../data" with
  | Ok content -> content
  | Error errors -> failwith (String.concat "; " errors)

let get_ok = function Ok value -> value | Error error -> assert_failure error

let assert_round_trip run =
  match Save.of_json content (Save.to_json run) with
  | Ok decoded -> assert_equal run decoded
  | Error error -> assert_failure error

let contains text substring =
  let n = String.length text and m = String.length substring in
  let rec loop i = i + m <= n && (String.sub text i m = substring || loop (i + 1)) in
  loop 0

let first_fight run =
  Run.available_nodes run
  |> List.find (fun node -> match node.node_kind with Fight _ -> true | _ -> false)

let winning_fight run =
  let node = first_fight run in
  let run = get_ok (Run.enter_node run node.node_id) in
  Run.after_combat run { res_won = true; res_hp_left = run.run_hp - 3; res_gold = 5 }
    ~reward_ids:[ "twin_jab" ]
  |> get_ok

let replace_field name value = function
  | `Assoc fields ->
      `Assoc (List.map (fun (key, old) -> if key = name then (key, value) else (key, old)) fields)
  | json -> json

let alter_node_kind json =
  match json with
  | `Assoc fields ->
      let map = List.assoc "map" fields in
      let map = match map with
        | `List (first :: rest) ->
            let first = match first with
              | `Assoc node_fields ->
                  let kind = List.assoc "kind" node_fields in
                  let kind = replace_field "enemy" (`String "ghost_enemy") kind in
                  replace_field "kind" kind first
              | other -> other
            in
            `List (first :: rest)
        | other -> other
      in
      replace_field "map" map json
  | other -> other

let alter_first_node_edge json =
  match json with
  | `Assoc fields ->
      let map = List.assoc "map" fields in
      let map = match map with
        | `List (first :: rest) ->
            let first = replace_field "next" (`List []) first in
            `List (first :: rest)
        | other -> other
      in
      replace_field "map" map json
  | other -> other

let tests = "save" >::: [
  "fresh run round trip" >:: (fun _ ->
    let run = Run.new_run ~seed:100 in
    assert_round_trip run);
  "mid-run state round trip" >:: (fun _ ->
    let run = winning_fight (Run.new_run ~seed:101) in
    let run = Run.choose_reward run 1 |> get_ok in
    assert_round_trip run);
  "reward pending state round trip" >:: (fun _ ->
    let run = winning_fight (Run.new_run ~seed:102) in
    assert_round_trip run);
  "missing field names field" >:: (fun _ ->
    let json = Save.to_json (Run.new_run ~seed:1) in
    let json = match json with
      | `Assoc fields -> `Assoc (List.remove_assoc "seed" fields)
      | other -> other in
    match Save.of_json content json with
    | Error message -> assert_bool message (String.starts_with ~prefix:"seed" message)
    | Ok _ -> assert_failure "missing seed unexpectedly loaded");
  "wrong save version rejected" >:: (fun _ ->
    let json = replace_field "version" (`Int 99) (Save.to_json (Run.new_run ~seed:1)) in
    match Save.of_json content json with
    | Error message -> assert_bool message (String.starts_with ~prefix:"version" message)
    | Ok _ -> assert_failure "unsupported version unexpectedly loaded");
  "unknown card ID rejected" >:: (fun _ ->
    let json = replace_field "deck" (`List [ `String "ghost_card" ])
      (Save.to_json (Run.new_run ~seed:1)) in
    match Save.of_json content json with
    | Error message -> assert_bool message (contains message "ghost_card")
    | Ok _ -> assert_failure "unknown card unexpectedly loaded");
  "unknown map enemy ID rejected" >:: (fun _ ->
    match Save.of_json content (alter_node_kind (Save.to_json (Run.new_run ~seed:1))) with
    | Error message -> assert_bool message (contains message "ghost_enemy")
    | Ok _ -> assert_failure "unknown enemy unexpectedly loaded");
  "invalid map rejected" >:: (fun _ ->
    let json = replace_field "map" (`List []) (Save.to_json (Run.new_run ~seed:1)) in
    match Save.of_json content json with
    | Error message -> assert_bool message (String.starts_with ~prefix:"map:" message)
    | Ok _ -> assert_failure "invalid map unexpectedly loaded");
  "HP outside range rejected" >:: (fun _ ->
    let base = Save.to_json (Run.new_run ~seed:1) in
    List.iter (fun hp ->
      let json = replace_field "hp" (`Int hp) base in
      match Save.of_json content json with
      | Error message -> assert_bool message (String.starts_with ~prefix:"hp" message)
      | Ok _ -> assert_failure (Printf.sprintf "HP %d save unexpectedly loaded" hp))
      [ 0; 81 ]);
  "fighting phase rejected" >:: (fun _ ->
    let json = replace_field "phase"
      (`Assoc [ ("type", `String "fighting"); ("enemy", `String "training_slime") ])
      (Save.to_json (Run.new_run ~seed:1)) in
    match Save.of_json content json with
    | Error message -> assert_bool message (String.starts_with ~prefix:"phase" message)
    | Ok _ -> assert_failure "fighting save unexpectedly loaded");
  "run state with bad edge rejected" >:: (fun _ ->
    match Save.of_json content (alter_first_node_edge (Save.to_json (Run.new_run ~seed:1))) with
    | Error message -> assert_bool message (contains message "map:")
    | Ok _ -> assert_failure "map with missing onward edge unexpectedly loaded");
  "write then read temp file" >:: (fun _ ->
    let run = Run.new_run ~seed:103 in
    let path = Filename.temp_file "slay-save" ".json" in
    Fun.protect ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
      (fun () ->
        assert_equal (Ok ()) (Save.write path run);
        assert_equal (Ok run) (Save.read content path)));
  "write refuses combat and terminal phases" >:: (fun _ ->
    let base = Run.new_run ~seed:104 in
    let fighting = { base with run_phase = Fighting "training_slime" } in
    let won = { base with run_phase = Won } in
    let lost = { base with run_phase = Lost } in
    List.iter (fun run -> assert_bool "save phase rejected" (Result.is_error (Save.write "/tmp/unused-slay-save.json" run)))
      [ fighting; won; lost ])
]

let () = run_test_tt_main tests
