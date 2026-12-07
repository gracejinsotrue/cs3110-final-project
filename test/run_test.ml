(* Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

open OUnit2
open Types

let combat_result won hp gold =
  { res_won = won; res_hp_left = hp; res_gold = gold }

let valid_map () =
  [ { node_id = 1; node_kind = Fight "training_slime"; node_row = 1; node_next = [ 3 ] };
    { node_id = 2; node_kind = Fight "training_slime"; node_row = 1; node_next = [ 4 ] };
    { node_id = 3; node_kind = Fight "training_slime"; node_row = 2; node_next = [ 5 ] };
    { node_id = 4; node_kind = Fight "training_slime"; node_row = 2; node_next = [ 6 ] };
    { node_id = 5; node_kind = Fight "training_slime"; node_row = 3; node_next = [ 7 ] };
    { node_id = 6; node_kind = Elite "oasis_warden"; node_row = 3; node_next = [ 7 ] };
    { node_id = 7; node_kind = Rest; node_row = 4; node_next = [ 8 ] };
    { node_id = 8; node_kind = Boss "camel_king"; node_row = 5; node_next = [] } ]

let contains text substring =
  let n = String.length text and m = String.length substring in
  let rec loop i = i + m <= n && (String.sub text i m = substring || loop (i + 1)) in
  loop 0

let assert_map_error fragment map =
  match Map.validate map with
  | Ok () -> assert_failure ("expected map validation error containing " ^ fragment)
  | Error errors ->
      assert_bool (String.concat "; " errors)
        (List.exists (fun error -> contains error fragment) errors)

let path_to_boss run =
  let rec loop run saw_rest =
    let choices = Run.available_nodes run in
    match choices with
    | [] -> assert_failure "route ended before the boss"
    | node :: _ ->
        let run = match Run.enter_node run node.node_id with
          | Ok run -> run | Error message -> assert_failure message
        in
        (match node.node_kind with
         | Rest ->
             assert_bool "rest happens before the boss" (not saw_rest);
             assert_equal 75 run.run_hp;
             loop run true
         | Boss _ ->
             let run = match Run.after_combat run
               (combat_result true run.run_hp 50) ~reward_ids:[] with
               | Ok run -> run | Error message -> assert_failure message
             in
             assert_equal Won run.run_phase;
             assert_bool "path includes rest" saw_rest
         | Fight _ | Elite _ ->
             let run = match Run.after_combat run
               (combat_result true run.run_hp 5) ~reward_ids:[ "strike" ] with
               | Ok run -> run | Error message -> assert_failure message
             in
             let run = match Run.choose_reward run 1 with
               | Ok run -> run | Error message -> assert_failure message
             in
             loop run saw_rest)
  in
  loop run false

let tests =
  "run" >::: [
    "seeded maps repeat and vary" >:: (fun _ ->
      let make seed = Map.generate (Random.State.make [| seed |]) in
      assert_equal (make 12) (make 12);
      let map0 = make 0 in
      assert_bool "at least one seed 1-10 differs from seed 0"
        (List.exists (fun seed -> make seed <> map0) (List.init 10 succ)));
    "generated maps validate for 1000 seeds" >:: (fun _ ->
      for seed = 1 to 1000 do
        match Map.validate (Map.generate (Random.State.make [| seed |])) with
        | Ok () -> ()
        | Error errors -> assert_failure
            (Printf.sprintf "seed %d: %s" seed (String.concat "; " errors))
      done);
    "validate rejects no boss" >:: (fun _ ->
      let map = List.filter (fun n -> n.node_id <> 8) (valid_map ()) in
      assert_map_error "exactly one boss" map);
    "validate rejects elite before row three" >:: (fun _ ->
      let map = List.map (fun n -> if n.node_id = 1 then { n with node_kind = Elite "oasis_warden" } else n) (valid_map ()) in
      assert_map_error "elite appears before row 3" map);
    "validate rejects route that bypasses rest" >:: (fun _ ->
      let map = List.map (fun n -> if n.node_id = 5 then { n with node_next = [ 8 ] } else n) (valid_map ()) in
      assert_map_error "without passing a rest node" map);
    "map enemy IDs all resolve in content" >:: (fun _ ->
      let content = match Loader.load "../data" with
        | Ok content -> content | Error errors -> assert_failure (String.concat "; " errors)
      in
      assert_equal (Ok ()) (Validate.enemy_ids_known content Map.enemy_ids));
    "walk seeded map through rest and boss" >:: (fun _ ->
      let run = Run.new_run ~seed:43 in
      let run = { run with run_hp = 50; run_max_hp = 81 } in
      path_to_boss run);
    "rest heal uses ceiling and caps at max HP" >:: (fun _ ->
      let r = Run.new_run ~seed:5 in
      let nodes = valid_map () in
      let r = { r with run_map = nodes; run_current_node = Some 5;
        run_visited = [ 1; 3; 5 ]; run_hp = 50; run_max_hp = 81;
        run_phase = On_map } in
      let r = match Run.enter_node r 7 with Ok r -> r | Error e -> assert_failure e in
      assert_equal 75 r.run_hp;
      let capped = { r with run_hp = 80; run_current_node = Some 5;
        run_visited = [ 1; 3; 5 ] } in
      let capped = match Run.enter_node capped 7 with
        | Ok r -> r | Error e -> assert_failure e in
      assert_equal 81 capped.run_hp);
    "new run uses deterministic map" >:: (fun _ ->
      let a = Run.new_run ~seed:42 and b = Run.new_run ~seed:42 in
      assert_equal a.run_map b.run_map);
    "new run reachable node and phase" >:: (fun _ ->
      let r = Run.new_run ~seed:42 in
      assert_equal [ 1; 2 ]
        (List.map (fun n -> n.node_id) (Run.available_nodes r));
      assert_bool "unreachable choice rejected" (Result.is_error (Run.enter_node r 999)));
    "win reward adds card" >:: (fun _ ->
      let r = Run.new_run ~seed:7 in
      let node = List.hd (Run.available_nodes r) in
      let r = Result.get_ok (Run.enter_node r node.node_id) in
      let r = Result.get_ok (Run.after_combat r (combat_result true 61 5)
        ~reward_ids:[ "twin_jab"; "rally" ]) in
      assert_equal 5 r.run_gold;
      assert_equal (Reward_pending [ "twin_jab"; "rally" ]) r.run_phase;
      let r = Result.get_ok (Run.choose_reward r 2) in
      assert_equal "rally" (List.hd (List.rev r.run_deck));
      assert_equal On_map r.run_phase);
    "loss awards no gold" >:: (fun _ ->
      let r = Run.new_run ~seed:7 in
      let node = List.hd (Run.available_nodes r) in
      let r = Result.get_ok (Run.enter_node r node.node_id) in
      let r = Result.get_ok (Run.after_combat r (combat_result false 0 0)
        ~reward_ids:[]) in
      assert_equal Lost r.run_phase; assert_equal 0 r.run_gold);
    "reject invalid reward choice" >:: (fun _ ->
      let r = Run.new_run ~seed:2 in
      let node = List.hd (Run.available_nodes r) in
      let r = Result.get_ok (Run.enter_node r node.node_id) in
      let r = Result.get_ok (Run.after_combat r (combat_result true 70 5)
        ~reward_ids:[ "rally" ]) in
      assert_bool "zero is invalid" (Result.is_error (Run.choose_reward r 0));
      assert_bool "past offer list is invalid" (Result.is_error (Run.choose_reward r 2)));
    "reject combat result outside fight" >:: (fun _ ->
      let r = Run.new_run ~seed:3 in
      assert_bool "outside fight is rejected"
        (Result.is_error (Run.after_combat r (combat_result true 80 5)
          ~reward_ids:[ "rally" ])));
    "reward offers repeat and are distinct" >:: (fun _ ->
      let cards = match Loader.load "../data" with
        | Ok content -> content.content_cards | Error errors -> assert_failure (String.concat "; " errors)
      in
      let rng () = Random.State.make [| 123 |] in
      let ids cards = List.map (fun card -> card.card_id) cards in
      let first = Rewards.generate (rng ()) cards and second = Rewards.generate (rng ()) cards in
      assert_equal (ids first) (ids second);
      assert_equal 3 (List.length first);
      assert_equal 3 (List.length (List.sort_uniq String.compare (ids first))))
  ]

let () = run_test_tt_main tests
