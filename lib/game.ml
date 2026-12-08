(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

open Types
module Battle = Combat.Make (Status) (Enemy_ai)

let sprintf = Printf.sprintf

(* Which screen the player is on, carrying what that screen needs. Combat
   state lives only inside [In_fight]; the run state alongside it is still the
   one from before the fight, until [Run.after_combat] replaces it.
   [Run_over] keeps the run as it ended: [Won] or [Lost], or as it stood when
   an error stopped it or the map had no node left. *)
type state =
  | At_title
  | At_map of run_state
  | In_fight of run_state * Battle.t
  | At_reward of run_state
  | Run_over of run_state

let initial = At_title
let save_file = "slay_save.json"

let screen = function
  | At_title -> Ui.Title
  | At_map _ -> Ui.Map
  | In_fight _ -> Ui.Combat
  | At_reward _ -> Ui.Reward
  | Run_over _ -> Ui.Game_over

let run = function
  | At_title -> None
  | At_map r | In_fight (r, _) | At_reward r | Run_over r -> Some r

let fight = function In_fight (_, f) -> Some (Battle.view f) | _ -> None

let find_card c id = List.find_opt (fun d -> d.card_id = id) c.content_cards
let find_enemy c id = List.find_opt (fun e -> e.enemy_id = id) c.content_enemies

(* IDs are checked against the content at startup (starter deck) or come from
   the validated reward pool, so [filter_map] drops nothing in practice. *)
let cards_of c ids = List.filter_map (find_card c) ids
let one_to k = if k = 1 then "1" else sprintf "1 to %d" k
let reward_ids r = match r.run_phase with Reward_pending ids -> ids | _ -> []
let blocks parts = String.concat "\n\n" (List.filter (fun s -> s <> "") parts)

(* Each node gets its own random stream from the seed and the encounter
   counter, so replaying a seed or reloading a save reproduces the same
   shuffles, intents and reward offers. The trailing tag keeps the combat and
   reward streams independent. *)
let node_rng r tag =
  Random.State.make [| r.run_seed; r.run_next_encounter; tag |]

let show_map c r =
  match Run.available_nodes r with
  | [] -> (Run_over r, Ui.render_run_over r)
  | choices -> (At_map r, Ui.render_map c r choices)

(* After a won fight or a load: the reward offer, or the map if there is none.
   An empty reward pool leaves nothing to choose, and [Run.choose_reward] would
   reject every choice, so an empty offer goes straight back to the map.
   Callers never pass a [Fighting], [Won] or [Lost] run. *)
let show_offer c r =
  match r.run_phase with
  | Reward_pending (_ :: _ as ids) ->
      (At_reward r, Ui.render_rewards (cards_of c ids))
  | Reward_pending [] | On_map | Fighting _ | Won | Lost ->
      show_map c { r with run_phase = On_map }

let start_run c seed =
  let seed =
    match seed with
    | Some s -> s
    | None -> Random.State.bits (Random.State.make_self_init ())
  in
  let st, text = show_map c (Run.new_run ~seed) in
  (st, blocks [ sprintf "Starting a new run (seed %d)." seed; text ])

let start_fight c r enemy_id =
  match find_enemy c enemy_id with
  | None ->
      (Run_over r, sprintf "The map names an unknown enemy \"%s\"." enemy_id)
  | Some enemy -> (
      match
        Battle.init (node_rng r 0) ~deck:(cards_of c r.run_deck) ~hp:r.run_hp
          ~max_hp:r.run_max_hp [ enemy ]
      with
      | Error e -> (Run_over r, "Could not start the fight: " ^ e)
      | Ok f ->
          ( In_fight (r, f),
            blocks
              [
                sprintf "%s blocks your path!" enemy.enemy_name;
                Ui.render_combat ~new_turn:true (Battle.view f);
              ] ))

let enter_node c r n =
  let choices = Run.available_nodes r in
  if n < 1 || n > List.length choices then
    ( At_map r,
      sprintf "There is no choice %d; choose from %s." n
        (one_to (List.length choices)) )
  else
    match Run.enter_node r (List.nth choices (n - 1)).node_id with
    | Error e -> (At_map r, e)
    | Ok r' -> (
        match r'.run_phase with
        | Fighting enemy_id -> start_fight c r' enemy_id
        | _ ->
            let st, text = show_map c r' in
            ( st,
              blocks
                [
                  sprintf "You rest and recover %d HP." (r'.run_hp - r.run_hp);
                  text;
                ] ))

let finish_fight c r res =
  let offer =
    if res.res_won then
      Rewards.generate (node_rng r 1) (cards_of c c.content_reward_pool)
      |> List.map (fun d -> d.card_id)
    else []
  in
  let headline = Ui.render_result res in
  match Run.after_combat r res ~reward_ids:offer with
  | Error e -> (Run_over r, blocks [ headline; e ])
  | Ok r -> (
      match r.run_phase with
      | Won | Lost -> (Run_over r, blocks [ headline; Ui.render_run_over r ])
      | Reward_pending _ | On_map | Fighting _ ->
          let st, text = show_offer c r in
          (st, blocks [ headline; text ]))

let continue_fight c r f ~new_turn prefix =
  match Battle.result f with
  | None ->
      ( In_fight (r, f),
        blocks [ prefix; Ui.render_combat ~new_turn (Battle.view f) ] )
  | Some res ->
      let st, text = finish_fight c r res in
      (st, blocks [ prefix; text ])

let play c r f ~card ~target =
  let name =
    match List.assoc_opt card (Battle.view f).cv_hand with
    | Some d -> d.card_name
    | None -> "the card"
  in
  match Battle.play_card f ~hand_index:card ~target_index:target with
  | Error e -> (In_fight (r, f), e)
  | Ok f' -> continue_fight c r f' ~new_turn:false (sprintf "You play %s." name)

let end_turn c r f =
  match Battle.end_turn f with
  | Error e -> (In_fight (r, f), e)
  | Ok f' ->
      continue_fight c r f' ~new_turn:true
        (Ui.render_enemy_turn ~before:(Battle.view f) ~after:(Battle.view f'))

let choose_reward c r n =
  let ids = reward_ids r in
  match Run.choose_reward r n with
  | Error _ ->
      ( At_reward r,
        sprintf "There is no reward %d; choose from %s." n
          (one_to (List.length ids)) )
  | Ok r' ->
      let added =
        match find_card c (List.nth ids (n - 1)) with
        | Some d -> d.card_name
        | None -> List.nth ids (n - 1)
      in
      let st, text = show_map c r' in
      (st, blocks [ sprintf "%s was added to your deck." added; text ])

(* [Save]'s messages can start with "save: " and Yojson's can run over two
   lines; the player gets them on one line. *)
let tidy msg =
  let msg =
    if String.starts_with ~prefix:"save: " msg then
      String.sub msg 6 (String.length msg - 6)
    else msg
  in
  String.map (fun ch -> if ch = '\n' then ' ' else ch) msg

(* [Save.read] returns only runs saved on the map or at a reward. A missing
   file gets a plain message instead of the system's. *)
let load_run c state file =
  match Save.read c file with
  | Error _ when not (Sys.file_exists file) ->
      (state, sprintf "Could not load %s: file not found." file)
  | Error e -> (state, sprintf "Could not load %s: %s." file (tidy e))
  | Ok r ->
      let st, text = show_offer c r in
      (st, blocks [ sprintf "Loaded %s (seed %d)." file r.run_seed; text ])

(* [Quit] never reaches here: Main's loop handles it before calling [step]. *)
let dispatch c state cmd =
  match (state, cmd) with
  | _, Help -> (state, Ui.help (screen state))
  | (At_title | Run_over _), New seed -> start_run c seed
  | (At_title | Run_over _), Load file -> load_run c state file
  | At_map r, Choose n -> enter_node c r n
  | (At_map r | At_reward r), Show_deck ->
      (state, Ui.render_deck (cards_of c r.run_deck))
  | In_fight (r, f), Play (card, target) -> play c r f ~card ~target
  | In_fight (r, f), End_turn -> end_turn c r f
  | In_fight (_, f), Show_deck -> (state, Ui.render_deck (Battle.fight_cards f))
  | At_reward r, Choose n -> choose_reward c r n
  | _, cmd -> (state, Ui.not_available (screen state) cmd)

(* Keeps [file] in step with the run: written each time a step reaches the map
   or a reward, deleted once the run is won or lost. A step that changes
   nothing (help, deck, an invalid command) leaves the file alone, so a failing
   disk warns once per arrival rather than on every command. *)
let autosave file before (after, text) =
  let changed = screen before <> screen after || run before <> run after in
  let warn msg = (after, blocks [ text; "Warning: " ^ msg ]) in
  match after with
  | (At_map r | At_reward r) when changed -> (
      match Save.write file r with
      | Ok () -> (after, text)
      | Error e ->
          warn (sprintf "could not autosave to %s (%s)." file (tidy e)))
  | Run_over r when changed && Run.is_terminal r -> (
      try
        if Sys.file_exists file then Sys.remove file;
        (after, text)
      with Sys_error e -> warn (sprintf "could not delete %s (%s)." file e))
  | _ -> (after, text)

let step ?save_file c state cmd =
  let result = dispatch c state cmd in
  match save_file with
  | Some file -> autosave file state result
  | None -> result

(* [Map.enemy_ids] lists every enemy any seed's map can place, so a missing
   enemy stops the game at startup instead of partway through a run. *)
let load_content dir =
  let ( let* ) = Result.bind in
  let* c = Loader.load dir in
  let* () = Validate.content c in
  let* () = Validate.card_ids_known c (Run.new_run ~seed:0).run_deck in
  let* () = Validate.enemy_ids_known c Map.enemy_ids in
  Ok c
