(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

(** Tests for [Game], the game loop's logic, using the real [../data]. They
    drive {!Game.step} with [Types.command] values, as [bin/main.ml] does after
    parsing, and read the hand and enemies from {!Game.fight} instead of
    assuming what was drawn. Every test that saves uses its own temporary file
    rather than [slay_save.json]. *)

open OUnit2
open Types

let data = "../data"
let read_file path = In_channel.with_open_bin path In_channel.input_all

let write_file path text =
  Out_channel.with_open_bin path (fun oc -> output_string oc text)

let contains s sub =
  let n = String.length s and m = String.length sub in
  let rec go i = i + m <= n && (String.sub s i m = sub || go (i + 1)) in
  go 0

let assert_contains s sub =
  assert_bool (Printf.sprintf "expected %S in:\n%s" sub s) (contains s sub)

(* ---------- Startup checks ---------- *)

(* The enemy IDs fixed by the team's MS3 decisions: four ordinary enemies, the
   elite and the boss. They are written out here rather than taken from
   [Map.enemy_ids], so an ID missing from that list fails a test instead of
   silently dropping one. *)
let map_enemies =
  [
    "training_slime";
    "sand_viper";
    "dune_guard";
    "mirage_wisp";
    "oasis_warden";
    "camel_king";
  ]

let node_enemy n =
  match n.node_kind with
  | Fight id | Elite id | Boss id -> Some id
  | Rest -> None

(* [without_enemy id f] copies the real content into a fresh folder, removes
   enemy [id] from its enemies.json, and passes the folder to [f]. *)
let without_enemy id f =
  let dir = Filename.temp_dir "slay-game-test" "" in
  let cards = Filename.concat dir "cards.json" in
  let enemies = Filename.concat dir "enemies.json" in
  let keep = function
    | `Assoc e -> List.assoc_opt "id" e <> Some (`String id)
    | _ -> true
  in
  let drop_enemy = function
    | "enemies", `List es -> ("enemies", `List (List.filter keep es))
    | field -> field
  in
  Fun.protect
    ~finally:(fun () ->
      List.iter
        (fun p -> if Sys.file_exists p then Sys.remove p)
        [ cards; enemies ];
      Sys.rmdir dir)
    (fun () ->
      write_file cards (read_file (Filename.concat data "cards.json"));
      (match Yojson.Safe.from_file (Filename.concat data "enemies.json") with
      | `Assoc fields ->
          Yojson.Safe.to_file enemies (`Assoc (List.map drop_enemy fields))
      | _ -> assert_failure "data/enemies.json is not a JSON object");
      f dir)

let load_content_tests =
  "load_content"
  >::: [
         ( "the real data loads" >:: fun _ ->
           match Game.load_content data with
           | Ok _ -> ()
           | Error msgs -> assert_failure (String.concat "\n" msgs) );
         ( "Map.enemy_ids is the six enemies the team fixed" >:: fun _ ->
           assert_equal ~printer:(String.concat ", ")
             (List.sort compare map_enemies)
             (List.sort compare Map.enemy_ids) );
         ( "every enemy on the maps of seeds 0 to 999 is in Map.enemy_ids"
         >:: fun _ ->
           for seed = 0 to 999 do
             List.iter
               (fun id ->
                 assert_bool
                   (Printf.sprintf "seed %d places %s" seed id)
                   (List.mem id Map.enemy_ids))
               (List.filter_map node_enemy (Run.new_run ~seed).run_map)
           done );
       ]
       @ List.map
           (fun id ->
             "rejects data without " ^ id >:: fun _ ->
             without_enemy id (fun dir ->
                 match Game.load_content dir with
                 | Ok _ -> assert_failure ("loaded without enemy " ^ id)
                 | Error msgs ->
                     assert_equal ~printer:(String.concat "; ")
                       [ Printf.sprintf "unknown enemy ID %S" id ]
                       msgs))
           map_enemies

(* ---------- Helpers for playing through Game.step ---------- *)

let loaded = lazy (Game.load_content data)

(* The real content. If it does not load, each test that needs it fails with
   the loader's messages. *)
let content () =
  match Lazy.force loaded with
  | Ok c -> c
  | Error msgs -> assert_failure (String.concat "\n" msgs)

let show_screen = function
  | Ui.Title -> "Title"
  | Ui.Map -> "Map"
  | Ui.Combat -> "Combat"
  | Ui.Reward -> "Reward"
  | Ui.Game_over -> "Game_over"

let assert_screen expected st =
  assert_equal ~printer:show_screen expected (Game.screen st)

let show_run r = Yojson.Safe.pretty_to_string (Save.to_json r)
let assert_run expected actual = assert_equal ~printer:show_run expected actual

(* [with_save_file f] passes [f] a fresh path with no file there yet, and
   removes whatever [f] leaves at it. *)
let with_save_file f =
  let path = Filename.temp_file "slay-game-test" ".json" in
  Sys.remove path;
  Fun.protect
    ~finally:(fun () -> if Sys.file_exists path then Sys.remove path)
    (fun () -> f path)

(* Autosaves to [save] as [bin/main.ml] does to slay_save.json. *)
let step save st cmd = Game.step ~save_file:save (content ()) st cmd

(* [steps save st cmds] runs the commands in order from [st]. *)
let steps save st cmds =
  List.fold_left (fun st c -> fst (step save st c)) st cmds

let read_save path =
  match Save.read (content ()) path with
  | Ok r -> r
  | Error e -> assert_failure ("could not read the save: " ^ e)

let run_of st =
  match Game.run st with
  | Some r -> r
  | None -> assert_failure "expected a run on this screen"

let offer st =
  match (run_of st).run_phase with
  | Reward_pending ids -> ids
  | _ -> assert_failure "expected a reward offer"

let needs_target (d : card_def) =
  List.exists
    (function
      | Deal (Selected_enemy, _) | Apply_status (Selected_enemy, _, _) -> true
      | _ -> false)
    d.card_effects

(* The greedy fight policy, read from the combat screen: play the first hand
   card the energy covers (at the first living enemy if it needs a target),
   else end the turn. *)
let fight_move (v : combat_view) =
  let target =
    match v.cv_enemies with e :: _ -> Some e.ce_number | [] -> None
  in
  match List.find_opt (fun (_, d) -> d.card_cost <= v.cv_energy) v.cv_hand with
  | Some (n, d) -> Play (n, if needs_target d then target else None)
  | None -> End_turn

(* Which map choice the policy takes: the first, as the smoke test asks, or
   the last, which also reaches the elite. Rewards are always the first. *)
type pick =
  | First
  | Last

let next_move pick st =
  match (Game.screen st, Game.fight st) with
  | Ui.Combat, Some v -> Some (fight_move v)
  | Ui.Map, _ -> (
      match pick with
      | First -> Some (Choose 1)
      | Last -> Some (Choose (List.length (Run.available_nodes (run_of st)))))
  | Ui.Reward, _ -> Some (Choose 1)
  | _ -> None

let max_steps = 5000

(* [play_until stop save st] follows the policy from [st] until [stop] holds.
   It fails if the game rejects a move (the state does not change), if the
   policy has no move (the run ended first), or after [max_steps] moves. *)
let play_until ?(pick = First) stop save st =
  let rec go n st =
    if stop st then st
    else if n = max_steps then
      assert_failure (Printf.sprintf "no result after %d moves" max_steps)
    else
      match next_move pick st with
      | None ->
          let details =
            match Game.run st with
            | Some r ->
                Printf.sprintf " (seed %d, HP %d, nodes visited: %d)"
                  r.run_seed r.run_hp
                  (List.length r.run_visited)
            | None -> ""
          in
          assert_failure
            (Printf.sprintf "the run reached the %s screen%s before the target"
               (show_screen (Game.screen st))
               details)
      | Some cmd ->
          let st', text = step save st cmd in
          if st' = st then
            assert_failure
              (Printf.sprintf "the game rejected %s on the %s screen: %s"
                 (Ui.command_name cmd)
                 (show_screen (Game.screen st))
                 text);
          go (n + 1) st'
  in
  go 0 st

let on screen st = Game.screen st = screen

(* On the map, having just rested. *)
let rested st =
  on Ui.Map st
  &&
  let r = run_of st in
  List.exists
    (fun n -> Some n.node_id = r.run_current_node && n.node_kind = Rest)
    r.run_map

(* [lose save st] ends the turn until the run is over, a fight in which no card
   is played, and returns the last state and text. *)
let lose save st =
  let rec go n (st, text) =
    if on Ui.Game_over st then (st, text)
    else if n = max_steps then
      assert_failure
        ("still on the " ^ show_screen (Game.screen st) ^ " screen after "
       ^ string_of_int max_steps ^ " turns")
    else go (n + 1) (step save st End_turn)
  in
  go 0 (st, "")

(* ---------- Autosave and load ---------- *)

let save_tests =
  "autosave and load"
  >::: [
         ( "a new run is saved as soon as the map shows" >:: fun _ ->
           with_save_file (fun save ->
               let st = steps save Game.initial [ New (Some 7) ] in
               assert_screen Ui.Map st;
               assert_run (run_of st) (read_save save)) );
         ( "plain new picks a seed and says which" >:: fun _ ->
           with_save_file (fun save ->
               let st, text = step save Game.initial (New None) in
               assert_screen Ui.Map st;
               let seed = (run_of st).run_seed in
               assert_contains text
                 (Printf.sprintf "Starting a new run (seed %d)." seed);
               assert_run (Run.new_run ~seed) (read_save save)) );
         ( "the save follows the run to a reward and back to the map"
         >:: fun _ ->
           with_save_file (fun save ->
               let st = steps save Game.initial [ New (Some 7); Choose 1 ] in
               let st = play_until (on Ui.Reward) save st in
               assert_run (run_of st) (read_save save);
               assert_bool "the save has no offer" (offer st <> []);
               let st = steps save st [ Choose 1 ] in
               assert_screen Ui.Map st;
               assert_run (run_of st) (read_save save)) );
         ( "resting is saved, though the screen stays the map" >:: fun _ ->
           with_save_file (fun save ->
               let st =
                 play_until rested save
                   (steps save Game.initial [ New (Some 7) ])
               in
               assert_run (run_of st) (read_save save)) );
         ( "a step that changes nothing does not write" >:: fun _ ->
           with_save_file (fun save ->
               let st = steps save Game.initial [ New (Some 7) ] in
               Sys.remove save;
               List.iter
                 (fun cmd -> ignore (step save st cmd))
                 [ Help; Show_deck; Choose 0; End_turn; Load save ];
               assert_bool "the save was written again"
                 (not (Sys.file_exists save))) );
         ( "without ~save_file, step writes and deletes nothing" >:: fun _ ->
           let snapshot () =
             if Sys.file_exists Game.save_file then
               Some (read_file Game.save_file)
             else None
           in
           let before = snapshot () in
           let c = content () in
           let st = fst (Game.step c Game.initial (New (Some 7))) in
           assert_bool "slay_save.json changed on the map"
             (snapshot () = before);
           let rec go n st =
             if n = max_steps || on Ui.Game_over st then st
             else go (n + 1) (fst (Game.step c st End_turn))
           in
           let st = go 0 (fst (Game.step c st (Choose 1))) in
           assert_screen Ui.Game_over st;
           assert_bool "slay_save.json changed at the end"
             (snapshot () = before) );
         ( "a lost run deletes the save" >:: fun _ ->
           with_save_file (fun save ->
               let st = steps save Game.initial [ New (Some 7); Choose 1 ] in
               assert_bool "no save before the fight" (Sys.file_exists save);
               let st, _ = lose save st in
               assert_equal ~printer:Fun.id "lost"
                 (match (run_of st).run_phase with
                 | Lost -> "lost"
                 | _ -> "not lost");
               assert_bool "the save is still there"
                 (not (Sys.file_exists save))) );
         ( "a run stopped by an error keeps its save" >:: fun _ ->
           with_save_file (fun save ->
               let map = steps save Game.initial [ New (Some 7) ] in
               let enemy =
                 match Run.available_nodes (run_of map) with
                 | n :: _ -> Option.get (node_enemy n)
                 | [] -> assert_failure "no node to enter"
               in
               (* Content that lacks the first node's enemy, which
                  load_content would have refused. *)
               let c = content () in
               let c =
                 {
                   c with
                   content_enemies =
                     List.filter
                       (fun e -> e.enemy_id <> enemy)
                       c.content_enemies;
                 }
               in
               let st, text = Game.step ~save_file:save c map (Choose 1) in
               assert_screen Ui.Game_over st;
               assert_contains text "unknown enemy";
               assert_bool "a warning was printed"
                 (not (contains text "Warning"));
               assert_run (run_of map) (read_save save)) );
         ( "a failed write adds one warning line and play goes on" >:: fun _ ->
           (* A path under a regular file can never be created. *)
           let file = Filename.temp_file "slay-game-test" ".txt" in
           Fun.protect
             ~finally:(fun () -> Sys.remove file)
             (fun () ->
               let save = Filename.concat file "slay_save.json" in
               let st, text = step save Game.initial (New (Some 7)) in
               assert_screen Ui.Map st;
               let lines = String.split_on_char '\n' text in
               let warnings =
                 List.filter (String.starts_with ~prefix:"Warning: ") lines
               in
               assert_equal ~printer:string_of_int 1 (List.length warnings);
               assert_contains (List.hd warnings) "could not autosave";
               assert_screen Ui.Combat (fst (step save st (Choose 1)))) );
         ( "a failed delete at the end of a run warns" >:: fun _ ->
           (* A folder at the save path can be neither written nor removed. *)
           let dir = Filename.temp_dir "slay-game-test" "" in
           Fun.protect
             ~finally:(fun () -> Sys.rmdir dir)
             (fun () ->
               let st = steps dir Game.initial [ New (Some 7); Choose 1 ] in
               let st, text = lose dir st in
               assert_screen Ui.Game_over st;
               let lines = String.split_on_char '\n' text in
               let warnings =
                 List.filter (String.starts_with ~prefix:"Warning: ") lines
               in
               assert_equal ~printer:string_of_int 1 (List.length warnings);
               let warning = List.hd warnings in
               assert_contains warning ("could not delete " ^ dir)) );
         ( "new on the game-over screen starts another run" >:: fun _ ->
           with_save_file (fun save ->
               let over, _ =
                 lose save (steps save Game.initial [ New (Some 7); Choose 1 ])
               in
               let st = steps save over [ New (Some 3) ] in
               assert_screen Ui.Map st;
               assert_run (Run.new_run ~seed:3) (run_of st);
               assert_run (Run.new_run ~seed:3) (read_save save)) );
         ( "an empty reward pool sends a won fight back to the map" >:: fun _ ->
           with_save_file (fun save ->
               let c = { (content ()) with content_reward_pool = [] } in
               let step st cmd = fst (Game.step ~save_file:save c st cmd) in
               let rec win n st =
                 match Game.fight st with
                 | Some v when n < max_steps ->
                     win (n + 1) (step st (fight_move v))
                 | _ -> st
               in
               let fight =
                 List.fold_left step Game.initial [ New (Some 7); Choose 1 ]
               in
               let st = win 0 fight in
               assert_screen Ui.Map st;
               assert_bool "the run is not back on the map"
                 ((run_of st).run_phase = On_map);
               assert_run (run_of st) (read_save save)) );
         ( "load on the title restores a run saved on the map" >:: fun _ ->
           with_save_file (fun save ->
               let saved = steps save Game.initial [ New (Some 7) ] in
               let st, text = step save Game.initial (Load save) in
               assert_screen Ui.Map st;
               assert_run (run_of saved) (run_of st);
               assert_contains text ("Loaded " ^ save ^ " (seed 7).");
               assert_contains text "Where to next?") );
         ( "load works on the game-over screen" >:: fun _ ->
           with_save_file (fun save ->
               with_save_file (fun file ->
                   let over, _ =
                     lose save
                       (steps save Game.initial [ New (Some 7); Choose 1 ])
                   in
                   let other = Run.new_run ~seed:3 in
                   assert_equal (Ok ()) (Save.write file other);
                   let st = steps save over [ Load file ] in
                   assert_screen Ui.Map st;
                   assert_run other (run_of st);
                   (* From then on the loaded run is autosaved to [save]. *)
                   assert_run other (read_save save))) );
         ( "a file that cannot be loaded leaves the screen as it was"
         >:: fun _ ->
           with_save_file (fun save ->
               let over, _ =
                 lose save (steps save Game.initial [ New (Some 7); Choose 1 ])
               in
               let missing = save ^ ".missing" in
               let broken = "{ \"version\": 1, \"seed\": " in
               (* Well-formed JSON that is not a save: Save's own reason,
                  which has no "save: " to drop, is passed on as it is. *)
               let not_a_save = "{}" in
               let reason =
                 write_file save not_a_save;
                 match Save.read (content ()) save with
                 | Error e -> e
                 | Ok _ -> assert_failure "{} loaded as a save"
               in
               let refused st file =
                 let st', text = step save st (Load file) in
                 assert_bool "state changed" (st' = st);
                 text
               in
               List.iter
                 (fun st ->
                   assert_equal ~printer:Fun.id
                     ("Could not load " ^ missing ^ ": file not found.")
                     (refused st missing);
                   write_file save broken;
                   let text = refused st save in
                   assert_contains text ("Could not load " ^ save ^ ": ");
                   assert_bool "the message spans lines"
                     (not (String.contains text '\n'));
                   assert_bool "the message keeps Save's \"save: \""
                     (not (contains text ": save: "));
                   assert_equal ~printer:Fun.id broken (read_file save);
                   write_file save not_a_save;
                   assert_equal ~printer:Fun.id
                     ("Could not load " ^ save ^ ": " ^ reason ^ ".")
                     (refused st save);
                   assert_equal ~printer:Fun.id not_a_save (read_file save))
                 [ Game.initial; over ]) );
         ( "load is not available during a run" >:: fun _ ->
           with_save_file (fun save ->
               let st = steps save Game.initial [ New (Some 7) ] in
               let st', text = step save st (Load save) in
               assert_bool "state changed" (st' = st);
               assert_equal ~printer:Fun.id
                 (Ui.not_available Ui.Map (Load save))
                 text) );
         ( "the title names the file Main autosaves to" >:: fun _ ->
           assert_contains Ui.title ("saved to " ^ Game.save_file);
           assert_contains Ui.title ("load " ^ Game.save_file) );
       ]

(* ---------- Smoke tests ---------- *)

let parse line =
  match Ui.parse line with
  | Ok cmd -> cmd
  | Error e -> assert_failure (Printf.sprintf "%S did not parse: %s" line e)

(* [refuses save st lines] types commands that are not legal on [st]'s
   screen: the state must stay the same and the text must be the standard
   refusal, so a command accepted by mistake fails even if it then fails for
   another reason. *)
let refuses save st lines =
  List.iter
    (fun line ->
      let cmd = parse line in
      let st', text = step save st cmd in
      assert_bool (line ^ " changed the state") (st' = st);
      assert_equal ~printer:Fun.id
        (Ui.not_available (Game.screen st) cmd)
        text)
    lines

(* [rejects save st cases] types commands that are legal here but invalid:
   the state must stay the same and the text must be the expected message, or
   any explanation at all when [expected] is [None] (Combat's own errors,
   checked in combat_test). *)
let rejects save st cases =
  List.iter
    (fun (line, expected) ->
      let st', text = step save st (parse line) in
      assert_bool (line ^ " changed the state") (st' = st);
      match expected with
      | Some msg -> assert_equal ~printer:Fun.id msg text
      | None ->
          assert_bool (line ^ " gave no message") (String.trim text <> ""))
    cases

let find_card id =
  match List.find_opt (fun d -> d.card_id = id) (content ()).content_cards with
  | Some d -> d
  | None -> assert_failure ("unknown card " ^ id)

let hand st =
  match Game.fight st with
  | Some v -> List.map (fun (n, d) -> (n, d.card_id)) v.cv_hand
  | None -> assert_failure "expected a fight"

let show_hand h =
  String.concat ", " (List.map (fun (n, id) -> Printf.sprintf "%d. %s" n id) h)

(* Seeds 1 to 30 alternate between the first and the last map choice. *)
let pick_for seed = if seed mod 2 = 0 then Last else First

let play_seed save seed =
  play_until ~pick:(pick_for seed) (on Ui.Game_over) save
    (steps save Game.initial [ New (Some seed) ])

let fought_elite r =
  List.exists
    (fun n ->
      List.mem n.node_id r.run_visited
      && match n.node_kind with Elite _ -> true | _ -> false)
    r.run_map

let no_choice n range =
  Some (Printf.sprintf "There is no choice %d; choose from %s." n range)

let no_reward n range =
  Some (Printf.sprintf "There is no reward %d; choose from %s." n range)

(* Plays seed 7 from the title to the game-over screen, typing invalid
   commands on every screen. [other] gets a different run, so a load accepted
   by mistake would change the state. *)
let check_invalid_commands save other =
  assert_equal (Ok ()) (Save.write other (Run.new_run ~seed:3));
  let missing = save ^ ".missing" in
  let load_missing =
    let msg = "Could not load " ^ missing ^ ": file not found." in
    ("load " ^ missing, Some msg)
  in
  refuses save Game.initial [ "choose 1"; "play 1"; "end"; "deck" ];
  rejects save Game.initial [ load_missing ];
  let map = steps save Game.initial [ New (Some 7) ] in
  (* Row 1 always holds two fights. *)
  rejects save map
    [ ("choose 0", no_choice 0 "1 to 2"); ("choose 3", no_choice 3 "1 to 2") ];
  refuses save map [ "end"; "play 99"; "new"; "load " ^ other ];
  let fight = steps save map [ Choose 1 ] in
  assert_screen Ui.Combat fight;
  let v = Option.get (Game.fight fight) in
  let targeted, untargeted =
    List.partition (fun (_, d) -> needs_target d) v.cv_hand
  in
  assert_bool "the opening hand lacks one kind of card"
    (targeted <> [] && untargeted <> []);
  let each fmt cards =
    List.map (fun (n, _) -> (Printf.sprintf fmt n, None)) cards
  in
  rejects save fight
    ([ ("play 99", None); ("play 0", None) ]
    @ each "play %d 99" targeted
    @ each "play %d" targeted
    @ each "play %d 1" untargeted);
  refuses save fight [ "choose 1"; "new 3"; "load " ^ other ];
  let reward = play_until (on Ui.Reward) save fight in
  (* Every reward offers three cards. *)
  rejects save reward
    [ ("choose 0", no_reward 0 "1 to 3"); ("choose 4", no_reward 4 "1 to 3") ];
  refuses save reward [ "end"; "play 1"; "new 3"; "load " ^ other ];
  (* After the rest, the boss is the only way on. *)
  let rest = play_until rested save reward in
  rejects save rest [ ("choose 2", no_choice 2 "1") ];
  let over, _ = lose save (steps save rest [ Choose 1 ]) in
  refuses save over [ "choose 1"; "play 1"; "end"; "deck" ];
  rejects save over [ load_missing ]

let seed_tests =
  "seeds 1 to 30"
  >::: List.init 30 (fun i ->
           let seed = i + 1 in
           Printf.sprintf "seed %d plays to a win or a loss (%s map choice)"
             seed
             (if pick_for seed = First then "first" else "last")
           >:: fun _ ->
           with_save_file (fun save ->
               let r = run_of (play_seed save seed) in
               assert_bool "the run ended without a win or a loss"
                 (Run.is_terminal r);
               assert_bool "the save outlived the run"
                 (not (Sys.file_exists save))))

let smoke_tests =
  "smoke"
  >::: [
         ( "new 7 plays to a win or a loss, taking the first choice each time"
         >:: fun _ ->
           with_save_file (fun save ->
               let st =
                 play_until (on Ui.Game_over) save
                   (steps save Game.initial [ New (Some 7) ])
               in
               assert_bool "the run ended without a win or a loss"
                 (Run.is_terminal (run_of st));
               assert_bool "the save outlived the run"
                 (not (Sys.file_exists save))) );
         ( "seeds 1 to 30 include a win, a loss and an elite fight" >:: fun _ ->
           (* So that both ways of deleting the save, and the elite, stay
              covered if the balance changes. *)
           with_save_file (fun save ->
               let runs =
                 List.init 30 (fun i -> run_of (play_seed save (i + 1)))
               in
               let ended phase =
                 List.exists (fun r -> r.run_phase = phase) runs
               in
               assert_bool "no run was won" (ended Won);
               assert_bool "no run was lost" (ended Lost);
               assert_bool "no run fought the elite"
                 (List.exists fought_elite runs)) );
         ( "invalid commands leave the state unchanged on every screen"
         >:: fun _ ->
           with_save_file (fun save ->
               with_save_file (fun other -> check_invalid_commands save other))
         );
         ( "help and deck show the right text on each screen" >:: fun _ ->
           with_save_file (fun save ->
               let map = steps save Game.initial [ New (Some 7) ] in
               let fight = steps save map [ Choose 1 ] in
               let reward = play_until (on Ui.Reward) save fight in
               let over, _ =
                 lose save (steps save reward [ Choose 1; Choose 1 ])
               in
               List.iter
                 (fun st ->
                   let st', text = step save st Help in
                   assert_bool "help changed the state" (st' = st);
                   assert_equal ~printer:Fun.id (Ui.help (Game.screen st)) text)
                 [ Game.initial; map; fight; reward; over ];
               List.iter
                 (fun st ->
                   let st', text = step save st Show_deck in
                   assert_bool "deck changed the state" (st' = st);
                   assert_equal ~printer:Fun.id
                     (Ui.render_deck (List.map find_card (run_of st).run_deck))
                     text)
                 [ map; reward ];
               (* At the start of a fight every card of the run deck is in it;
                  deck lists them sorted by name to hide the draw order. *)
               let by_name =
                 List.stable_sort
                   (fun a b -> compare a.card_name b.card_name)
                   (List.map find_card (run_of fight).run_deck)
               in
               assert_equal ~printer:Fun.id (Ui.render_deck by_name)
                 (snd (step save fight Show_deck))) );
         ( "choosing a reward adds that card" >:: fun _ ->
           with_save_file (fun save ->
               let reward =
                 play_until (on Ui.Reward) save
                   (steps save Game.initial [ New (Some 7); Choose 1 ])
               in
               let second = List.nth (offer reward) 1 in
               let st, text = step save reward (Choose 2) in
               assert_contains text
                 ((find_card second).card_name ^ " was added to your deck.");
               assert_equal ~printer:(String.concat ", ")
                 ((run_of reward).run_deck @ [ second ])
                 (run_of st).run_deck) );
         ( "a reloaded reward offers the same cards and the same next fight"
         >:: fun _ ->
           with_save_file (fun save ->
               let reward =
                 play_until (on Ui.Reward) save
                   (steps save Game.initial [ New (Some 7); Choose 1 ])
               in
               let loaded, text = step save Game.initial (Load save) in
               assert_screen Ui.Reward loaded;
               assert_run (run_of reward) (run_of loaded);
               assert_contains text
                 (Ui.render_rewards (List.map find_card (offer reward)));
               let next_fight st =
                 play_until (on Ui.Combat) save (steps save st [ Choose 1 ])
               in
               let without_reload = next_fight reward in
               let with_reload = next_fight loaded in
               assert_equal ~printer:show_hand (hand without_reload)
                 (hand with_reload);
               assert_equal
                 (Game.fight without_reload)
                 (Game.fight with_reload);
               assert_run (run_of without_reload) (run_of with_reload)) );
         ( "each fight's reward comes from its own random stream" >:: fun _ ->
           (* With one stream for every node, a run would be offered the same
              cards after every fight. *)
           with_save_file (fun save ->
               (* A seed whose run ends before its second reward does not
                  count; the next seed is tried instead. *)
               let reward_or_end st = on Ui.Reward st || on Ui.Game_over st in
               let first_two seed =
                 let r1 =
                   play_until reward_or_end save
                     (steps save Game.initial [ New (Some seed) ])
                 in
                 on Ui.Reward r1
                 &&
                 let r2 =
                   play_until reward_or_end save (steps save r1 [ Choose 1 ])
                 in
                 on Ui.Reward r2 && offer r1 <> offer r2
               in
               assert_bool "every run was offered the same cards twice"
                 (List.exists first_two (List.init 10 (fun i -> i + 1)))) );
         ( "a new turn opens with a banner, and a play does not" >:: fun _ ->
           with_save_file (fun save ->
               let rule = String.make 60 '=' in
               let banner n = Printf.sprintf "%s\n  TURN %d\n%s" rule n rule in
               let map = steps save Game.initial [ New (Some 7) ] in
               let fight, text = step save map (Choose 1) in
               assert_screen Ui.Combat fight;
               assert_contains text (banner 1);
               let n, d = List.hd (Option.get (Game.fight fight)).cv_hand in
               let target = if needs_target d then Some 1 else None in
               let played, text = step save fight (Play (n, target)) in
               assert_screen Ui.Combat played;
               assert_contains text "-- Turn 1 --";
               assert_bool "a play redrew the turn banner"
                 (not (contains text rule));
               let next, text = step save played End_turn in
               assert_screen Ui.Combat next;
               assert_contains text "Enemy turn:";
               assert_contains text (banner 2)) );
       ]

let () =
  run_test_tt_main
    ("game" >::: [ load_content_tests; save_tests; seed_tests; smoke_tests ])
