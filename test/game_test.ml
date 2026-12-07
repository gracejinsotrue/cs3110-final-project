(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

(** Tests for [Game], the game loop's logic, using the real [../data]. *)

open OUnit2
open Types

let data = "../data"
let read_file path = In_channel.with_open_bin path In_channel.input_all

let write_file path text =
  Out_channel.with_open_bin path (fun oc -> output_string oc text)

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

let () = run_test_tt_main ("game" >::: [ load_content_tests ])
