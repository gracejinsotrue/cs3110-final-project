(* AI acknowledgement: written with AI assistance (Claude Code) from the team's
   MS3 plan; owner Nick Lennon (ncl46). AUTHORS.md says how it was checked. *)

(** {1 Full-run simulation}

    For seeds 1 to 200, a greedy bot plays a whole run from [Run.new_run] to
    [Won] or [Lost], driving [Run], [Combat.Make (Status) (Enemy_ai)] and
    [Rewards] directly with the real [../data]. On the map it enters the first
    reachable node; in a fight it plays the first affordable card (enemy 1 if
    the card needs a target) or ends the turn; after a win it takes reward 1.
    Fights and reward offers use Game's per-node random streams, so each seed
    plays exactly the run a player would get from [new <seed>].

    After every step it checks: no exception; every play and [end] is
    accepted; HP stays in 0 to max HP; energy, hand size and turn number
    follow Combat's rules; each node entered is an edge from the last one (on
    the map itself, not via [Run.available_nodes]); no run enters more than 5
    nodes; rest heals ceil(30% max HP) capped at max HP; gold rises by the
    enemy's gold on a win; each offer is 3 distinct reward-pool cards and the
    deck grows by exactly the chosen card; a [Won] run ended on the boss.

    A second sweep enters the {i last} reachable node. Map lists the row-3
    fight before the elite, so the first-node bot never meets the elite; this
    sweep goes through it. Two more tests check that the sweeps reach every
    kind of node and that the same seed replays the same run, and one plays
    seeds 1 to 20 through [Game.step] with the same choices and checks that
    Game ends on exactly the run this simulation does. The win rate and
    average HP left are printed for the balance pass but not asserted.

    {1 MS3 test plan}

    [dune test] runs eight suites (309 tests on cs3110-2026fa, Yojson 3.0.0):

    {v
    Suite            Tests  Modules                    Approach
    content_test       58   Loader, Validate, data/    black-box; bad-input fixtures
    status_ai_test     46   Status, Enemy_ai, data/    black-box, values from the rules
    combat_test        52   Combat                     black-box, with fake Status/AI
    run_test           15   Map, Run, Rewards          black-box; hand-written bad maps
    save_test          13   Save                       black-box; one test per rejection
    ui_test            56   Ui                         black-box on parse and render
    game_test          63   Game (and all of the above) black-box, plus glass-box
                                                       tests added from coverage
    full_run_test       6   Run, Combat, Rewards, Map,  black-box simulation of whole
                            Status, Enemy_ai, Game      runs (this file)
    v}

    {b Black-box versus glass-box.} Every suite is written against the
    [.mli] specifications and the rules in the README, with expected values
    worked out by hand before the code ran. Combat's tests read only [view],
    [result] and [fight_cards], and use fake Status and AI modules to script
    each enemy round. Glass-box checks come on top. [bisect_ppx] coverage
    shows which lines no test runs: 93.0% of the project is covered, every
    module is above 80% (lowest: Save, 82.9%), and most of what is left in
    [game.ml] handles errors Game rules out earlier. Some tests aim at a
    particular branch found by reading the code, such as [game_test]'s empty
    reward pool, and the planted bugs below were chosen the same way.

    {b Bad input.} [test/fixtures/] holds one file per kind of bad content
    (bad JSON syntax, a missing, misspelled or wrongly typed field, an unknown
    effect, status or behavior, a duplicate ID, a negative cost, an empty
    cycle) plus one warning case; each must give an error that names the
    field and the bad value. [run_test] rejects a hand-written map for each
    map rule, and [save_test] has one test per way a save file can be wrong.
    [ui_test] checks that malformed input does not parse; [combat_test] and
    [game_test] check that illegal commands ([play 99], [choose 0], [end] on
    the map, a missing or extra target) are refused and change nothing.

    {b Planted bugs.} In MS2 we planted bugs in [combat.ml] one at a time
    (for example, discarding a card before its effects ran, or applying
    Vulnerable before Strength and Weak); the tests had to fail for each, and
    the one that slipped through led to a stronger test. For MS3, Grace
    planted 24 bugs in [game.ml] the same way. For this file, 17 bugs were
    planted in [run.ml], [map.ml], [rewards.ml] and [combat.ml]; 15 make it
    fail with a message naming the seed and step. The other 2 ([Map.available]
    ignoring visited nodes, or offering the whole next row) behave exactly
    like the correct code on every generated map, since edges only go forward
    and each row links to the whole next row; [run_test]'s hand-written maps
    are where those rules are checked.

    {b Manual play only.} Tests do not judge how the terminal output looks,
    how the game feels, or whether it is balanced. Those are checked by
    playing: each of us plays a full run after the 16:00 freeze, and Grace
    records a win and a loss for the report. This file's printed win rate is
    for Yuan's balance pass.

    {b Why this shows the game is correct.} Each module is checked against its
    own specification in isolation, including every bad input we could name.
    This file then checks that the modules work together: 400 complete runs on
    the real content keep every run invariant, and the same choices through
    [Game.step] give the same result, so the game loop adds no errors of its
    own. Planted bugs show that the tests fail when the code is wrong, and
    coverage shows that almost every line runs under test. What is left,
    layout and balance, is checked by playing. *)

open OUnit2
open Types
module Battle = Combat.Make (Status) (Enemy_ai)

(* ---------- Content and setup ---------- *)

let content =
  lazy
    (match Loader.load "../data" with
    | Error es -> failwith ("../data does not load: " ^ String.concat "; " es)
    | Ok c -> (
        match Validate.content c with
        | Ok () -> c
        | Error es -> failwith ("../data is invalid: " ^ String.concat "; " es)))

let seeds = List.init 200 (fun i -> i + 1)

(** Which reachable node the bot enters. The task's policy is [First]. Map
    lists the row-3 fight before the elite, so [First] never fights the elite;
    the [Last] sweep goes through it. *)
type route = First | Last

let route_name = function
  | First -> "first reachable node"
  | Last -> "last reachable node"

(** Raised by {!fail}: the seed, the node count and what broke. *)
let fail_at seed entered fmt =
  Printf.ksprintf
    (fun msg ->
      assert_failure
        (Printf.sprintf "seed %d, after %d node(s): %s" seed entered msg))
    fmt

let find_card c id = List.find_opt (fun d -> d.card_id = id) c.content_cards
let find_enemy c id = List.find_opt (fun e -> e.enemy_id = id) c.content_enemies
let find_node r id = List.find_opt (fun n -> n.node_id = id) r.run_map

let kind_name = function
  | Fight _ -> "fight"
  | Elite _ -> "elite"
  | Rest -> "rest"
  | Boss _ -> "boss"

(** Game's per-node streams (decision 4: three-element seeds), so this test
    plays the same fights and offers a player of [new <seed>] would see. Tag 0
    is the fight, tag 1 the reward offer. [r] is the run just after
    [Run.enter_node]. *)
let node_rng r tag = Random.State.make [| r.run_seed; r.run_next_encounter; tag |]

(** The same rule as Combat's: a card needs an enemy number exactly when one
    of its effects targets [Selected_enemy]. *)
let needs_target card =
  List.exists
    (function
      | Deal (Selected_enemy, _) | Apply_status (Selected_enemy, _, _) -> true
      | _ -> false)
    card.card_effects

(** The greedy move on a combat screen: [Some (hand number, target)] for the
    first affordable card, picking enemy 1 when it needs a target, or [None]
    to end the turn. *)
let greedy_move (v : combat_view) =
  List.find_opt (fun (_, card) -> card.card_cost <= v.cv_energy) v.cv_hand
  |> Option.map (fun (n, card) ->
         (n, if needs_target card then Some 1 else None))

(* ---------- One fight ---------- *)

(** Generous limits that no real fight comes near; they turn a stalled fight
    into a failure instead of a hang. *)
let max_turns = 200

let max_actions = 5_000

(** Every combat screen: HP in 0 to max HP, energy not negative, hand numbers
    1 to k, and the living enemies numbered 1 to k with HP in 1 to max HP. *)
let check_view seed entered (v : combat_view) =
  let fail fmt = fail_at seed entered fmt in
  if v.cv_player_hp < 0 || v.cv_player_hp > v.cv_player_max_hp then
    fail "player HP %d is outside 0 to %d" v.cv_player_hp v.cv_player_max_hp;
  if v.cv_energy < 0 then fail "energy is %d" v.cv_energy;
  List.iteri
    (fun i (n, _) -> if n <> i + 1 then fail "hand number %d at place %d" n (i + 1))
    v.cv_hand;
  List.iteri
    (fun i e ->
      if e.ce_number <> i + 1 then
        fail "enemy number %d at place %d" e.ce_number (i + 1);
      if e.ce_hp < 1 || e.ce_hp > e.ce_max_hp then
        fail "%s is listed with HP %d of %d" e.ce_name e.ce_hp e.ce_max_hp)
    v.cv_enemies

type fight_stats = { f_result : combat_result; f_turns : int }

(** Plays one fight with the greedy policy. Fails on a rejected play or end,
    a bad screen, or a fight that never ends. *)
let fight seed entered c r enemy =
  let fail fmt = fail_at seed entered fmt in
  let deck =
    List.map
      (fun id ->
        match find_card c id with
        | Some d -> d
        | None -> fail "the deck names unknown card %S" id)
      r.run_deck
  in
  match
    Battle.init (node_rng r 0) ~deck ~hp:r.run_hp ~max_hp:r.run_max_hp [ enemy ]
  with
  | Error e -> fail "Combat.init rejected the fight: %s" e
  | Ok b ->
      let v0 = Battle.view b in
      if List.length v0.cv_hand <> min 5 (List.length deck)
         || v0.cv_turn <> 1 || v0.cv_energy <> 3 || v0.cv_player_block <> 0
      then
        fail "the fight opened with %d card(s), turn %d, energy %d, block %d"
          (List.length v0.cv_hand) v0.cv_turn v0.cv_energy v0.cv_player_block;
      let rec loop b actions =
        let v = Battle.view b in
        if v.cv_player_max_hp <> r.run_max_hp then
          fail "fight max HP %d, run max HP %d" v.cv_player_max_hp r.run_max_hp;
        match Battle.result b with
        | Some res -> { f_result = res; f_turns = v.cv_turn }
        | None -> (
            check_view seed entered v;
            if v.cv_turn > max_turns then
              fail "the fight against %s is still going at turn %d"
                enemy.enemy_name v.cv_turn;
            if actions > max_actions then
              fail "the fight against %s took over %d actions" enemy.enemy_name
                max_actions;
            match greedy_move v with
            | Some (n, target) -> (
                let card = List.assoc n v.cv_hand in
                match Battle.play_card b ~hand_index:n ~target_index:target with
                | Ok b' ->
                    let v' = Battle.view b' in
                    (* The cost is paid; only Gain_energy can add some back. *)
                    let refund =
                      List.fold_left
                        (fun acc -> function Gain_energy k -> acc + k | _ -> acc)
                        0 card.card_effects
                    in
                    if Battle.result b' = None
                       && v'.cv_energy <> v.cv_energy - card.card_cost + refund
                    then
                      fail "playing %s (cost %d) took energy %d to %d"
                        card.card_name card.card_cost v.cv_energy v'.cv_energy;
                    (* The card leaves the hand; its Draws add cards from the
                       draw and discard piles, not counting itself. *)
                    let draws =
                      List.fold_left
                        (fun acc -> function Draw k -> acc + k | _ -> acc)
                        0 card.card_effects
                    in
                    let want =
                      List.length v.cv_hand - 1
                      + min draws (v.cv_draw_count + v.cv_discard_count)
                    in
                    if Battle.result b' = None && List.length v'.cv_hand <> want
                    then
                      fail "playing %s left %d card(s) in hand, not %d"
                        card.card_name (List.length v'.cv_hand) want;
                    loop b' (actions + 1)
                | Error e ->
                    fail "turn %d: play %d (%s, cost %d, energy %d) was \
                          rejected: %s"
                      v.cv_turn n card.card_name card.card_cost v.cv_energy e)
            | None -> (
                match Battle.end_turn b with
                | Ok b' ->
                    let v' = Battle.view b' in
                    if Battle.result b' = None && v'.cv_turn <> v.cv_turn + 1
                    then fail "end on turn %d led to turn %d" v.cv_turn v'.cv_turn;
                    if Battle.result b' = None
                       && List.length v'.cv_hand <> min 5 (List.length deck)
                    then
                      fail "turn %d starts with %d card(s), not %d" v'.cv_turn
                        (List.length v'.cv_hand) (min 5 (List.length deck));
                    loop b' (actions + 1)
                | Error e -> fail "turn %d: end was rejected: %s" v.cv_turn e))
      in
      let stats = loop b 0 in
      let res = stats.f_result in
      if res.res_hp_left < 0 || res.res_hp_left > r.run_max_hp then
        fail "the fight ended with HP %d of %d" res.res_hp_left r.run_max_hp;
      if res.res_won && res.res_hp_left = 0 then fail "a won fight left 0 HP";
      if (not res.res_won) && (res.res_hp_left, res.res_gold) <> (0, 0) then
        fail "a lost fight left HP %d and gold %d" res.res_hp_left res.res_gold;
      if res.res_won && res.res_gold <> enemy.enemy_gold then
        fail "beating %s gave %d gold, not %d" enemy.enemy_name res.res_gold
          enemy.enemy_gold;
      stats

(* ---------- One whole run ---------- *)

type summary = {
  s_seed : int;
  s_final : run_state;  (** The run when it ended: [Won] or [Lost]. *)
  s_path : node_kind list;  (** Kinds of the nodes entered, in order. *)
  s_turns : int;  (** Player turns over every fight. *)
  s_fought_boss : bool;  (** A boss fight finished. *)
}

(** Plays seed [seed] from [Run.new_run] to [Won] or [Lost], checking after
    every step that the run stays legal. *)
let simulate route c seed =
  let r0 = Run.new_run ~seed in
  (match Map.validate r0.run_map with
  | Ok () -> ()
  | Error es -> fail_at seed 0 "the map is invalid: %s" (String.concat "; " es));
  let pool = List.filter_map (find_card c) c.content_reward_pool in
  let rec go r path turns fought_boss =
    let entered = List.length path in
    let fail fmt = fail_at seed entered fmt in
    if r.run_hp < 0 || r.run_hp > r.run_max_hp then
      fail "run HP %d is outside 0 to %d" r.run_hp r.run_max_hp;
    if List.length r.run_visited <> entered || r.run_next_encounter <> entered
    then
      fail "visited %d node(s) and counter %d, but entered %d"
        (List.length r.run_visited) r.run_next_encounter entered;
    match r.run_phase with
    | Won ->
        if not fought_boss then fail "the run is Won but no boss fight ended";
        if r.run_hp < 1 then fail "the run is Won with HP %d" r.run_hp;
        { s_seed = seed; s_final = r; s_path = List.rev path; s_turns = turns;
          s_fought_boss = fought_boss }
    | Lost ->
        if r.run_hp <> 0 then fail "the run is Lost with HP %d" r.run_hp;
        { s_seed = seed; s_final = r; s_path = List.rev path; s_turns = turns;
          s_fought_boss = fought_boss }
    | Fighting _ | Reward_pending _ -> fail "the bot is on the map in phase %s"
          (match r.run_phase with Fighting _ -> "Fighting" | _ -> "Reward_pending")
    | On_map -> (
        if entered >= 5 then fail "the run is still going after 5 nodes";
        let choices = Run.available_nodes r in
        if choices = [] then fail "no node is reachable before the run ended";
        let node =
          match route with
          | First -> List.hd choices
          | Last -> List.nth choices (List.length choices - 1)
        in
        (* Reachability from the map itself, not from Run.available_nodes. *)
        (match r.run_current_node with
        | None ->
            if node.node_row <> 1 then
              fail "first node %d is in row %d" node.node_id node.node_row
        | Some prev -> (
            match find_node r prev with
            | None -> fail "current node %d is not on the map" prev
            | Some p ->
                if not (List.mem node.node_id p.node_next) then
                  fail "node %d is not an edge from node %d" node.node_id prev));
        if List.mem node.node_id r.run_visited then
          fail "node %d is entered twice" node.node_id;
        let r1 =
          match Run.enter_node r node.node_id with
          | Ok r1 -> r1
          | Error e -> fail "entering node %d was rejected: %s" node.node_id e
        in
        let path = node.node_kind :: path in
        let entered = entered + 1 in
        let fail fmt = fail_at seed entered fmt in
        if r1.run_current_node <> Some node.node_id
           || r1.run_visited <> r.run_visited @ [ node.node_id ]
        then fail "entering node %d did not record it" node.node_id;
        if r1.run_deck <> r.run_deck then fail "entering a node changed the deck";
        match node.node_kind with
        | Rest ->
            let heal = (r.run_max_hp * 30 + 99) / 100 in
            let want = min r.run_max_hp (r.run_hp + heal) in
            if r1.run_hp <> want || r1.run_phase <> On_map then
              fail "rest took HP %d to %d (want %d, back on the map)" r.run_hp
                r1.run_hp want;
            go r1 path turns fought_boss
        | Fight id | Elite id | Boss id -> (
            if r1.run_phase <> Fighting id then
              fail "entering a %s node did not start a fight against %s"
                (kind_name node.node_kind) id;
            let enemy =
              match find_enemy c id with
              | Some e -> e
              | None -> fail "the map names unknown enemy %S" id
            in
            let stats = fight seed entered c r1 enemy in
            let res = stats.f_result in
            let offer =
              if res.res_won then
                Rewards.generate (node_rng r1 1) pool
                |> List.map (fun d -> d.card_id)
              else []
            in
            let boss = match node.node_kind with Boss _ -> true | _ -> false in
            let r2 =
              match Run.after_combat r1 res ~reward_ids:offer with
              | Ok r2 -> r2
              | Error e -> fail "after_combat was rejected: %s" e
            in
            let turns = turns + stats.f_turns in
            let fought_boss = fought_boss || boss in
            if r2.run_deck <> r1.run_deck then fail "a fight changed the deck";
            if res.res_won && r2.run_gold <> r1.run_gold + res.res_gold then
              fail "gold went from %d to %d after winning %d" r1.run_gold
                r2.run_gold res.res_gold;
            match (res.res_won, boss, r2.run_phase) with
            | false, _, Lost | true, true, Won -> go r2 path turns fought_boss
            | true, false, Reward_pending ids -> (
                if ids <> offer then fail "the run stored a different offer";
                let pool_ids = List.map (fun d -> d.card_id) pool in
                if List.length ids <> min 3 (List.length pool) then
                  fail "the offer has %d cards" (List.length ids);
                if List.length (List.sort_uniq compare ids) <> List.length ids
                then fail "the offer repeats a card";
                List.iter
                  (fun id ->
                    if not (List.mem id pool_ids) then
                      fail "offered card %S is not in the reward pool" id)
                  ids;
                match Run.choose_reward r2 1 with
                | Error e -> fail "choose 1 was rejected: %s" e
                | Ok r3 ->
                    if r3.run_deck <> r2.run_deck @ [ List.hd ids ] then
                      fail "the reward did not add exactly %S to the deck"
                        (List.hd ids);
                    if r3.run_phase <> On_map then
                      fail "choosing a reward did not return to the map";
                    go r3 path turns fought_boss)
            | _ ->
                fail "a %s fight (won: %b) left the run in the wrong phase"
                  (kind_name node.node_kind) res.res_won))
  in
  go r0 [] 0 false

(* ---------- Sweeps over seeds 1 to 200 ---------- *)

let sweep route = lazy (List.map (simulate route (Lazy.force content)) seeds)

let first_sweep = sweep First
let last_sweep = sweep Last

let won s = s.s_final.run_phase = Won

(** Prints the balance numbers Yuan uses (Y4). Nothing here is asserted. *)
let report route summaries =
  let n = List.length summaries in
  let wins = List.filter won summaries in
  let reached =
    List.filter (fun s -> List.exists (function Boss _ -> true | _ -> false) s.s_path)
      summaries
  in
  let avg f l =
    match l with
    | [] -> 0.
    | _ -> float_of_int (List.fold_left (fun a s -> a + f s) 0 l)
           /. float_of_int (List.length l)
  in
  let lost_at kind =
    List.length
      (List.filter
         (fun s ->
           (not (won s))
           && (match List.rev s.s_path with
              | k :: _ -> kind_name k = kind
              | [] -> false))
         summaries)
  in
  let pct k = 100. *. float_of_int k /. float_of_int n in
  Printf.printf
    "\n\
     Full-run simulation, greedy bot, %s, seeds 1-%d:\n\
    \  reached the boss: %d (%.1f%%)\n\
    \  beat the boss (win rate): %d (%.1f%%)\n\
    \  average HP left: %.1f on wins, %.1f over all runs (max HP 80)\n\
    \  losses by node: fight %d, elite %d, boss %d\n\
    \  average player turns per run: %.1f\n\
     %!"
    (route_name route) n (List.length reached) (pct (List.length reached))
    (List.length wins) (pct (List.length wins))
    (avg (fun s -> s.s_final.run_hp) wins)
    (avg (fun s -> s.s_final.run_hp) summaries)
    (lost_at "fight") (lost_at "elite") (lost_at "boss")
    (avg (fun s -> s.s_turns) summaries)

let sweep_test route sweep =
  Printf.sprintf "seeds 1-200, %s: every run ends legally" (route_name route)
  >:: fun _ ->
  let summaries = Lazy.force sweep in
  assert_equal ~printer:string_of_int 200 (List.length summaries);
  report route summaries

(** Plays [new seed] through [Game.step] with the same choices the bot makes
    and returns the run Game ends on. *)
let play_game route c seed =
  let rec go st steps =
    if steps > 20_000 then
      assert_failure (Printf.sprintf "seed %d: Game did not end" seed);
    let next cmd = go (fst (Game.step c st cmd)) (steps + 1) in
    match Game.screen st with
    | Ui.Game_over -> Game.run st
    | Ui.Title -> next (New (Some seed))
    | Ui.Reward -> next (Choose 1)
    | Ui.Map -> (
        match Game.run st with
        | None -> assert_failure "the map screen has no run"
        | Some r ->
            let k = List.length (Run.available_nodes r) in
            next (Choose (match route with First -> 1 | Last -> k)))
    | Ui.Combat -> (
        match Game.fight st with
        | None -> assert_failure "the combat screen has no fight"
        | Some v -> (
            match greedy_move v with
            | Some (n, target) -> next (Play (n, target))
            | None -> next End_turn))
  in
  go Game.initial 0

let tests =
  "full run simulation"
  >::: [
         sweep_test First first_sweep;
         sweep_test Last last_sweep;
         ( "the two sweeps enter every kind of node" >:: fun _ ->
           let all = Lazy.force first_sweep @ Lazy.force last_sweep in
           List.iter
             (fun kind ->
               assert_bool
                 (Printf.sprintf "no run entered a %s node" kind)
                 (List.exists
                    (fun s -> List.exists (fun k -> kind_name k = kind) s.s_path)
                    all))
             [ "fight"; "elite"; "rest"; "boss" ] );
         ( "a run enters at most 5 nodes, and ends at the boss only by winning"
         >:: fun _ ->
           List.iter
             (fun s ->
               let n = List.length s.s_path in
               assert_bool
                 (Printf.sprintf "seed %d entered %d nodes" s.s_seed n)
                 (n >= 1 && n <= 5);
               if won s then
                 assert_bool
                   (Printf.sprintf "seed %d won without ending on the boss"
                      s.s_seed)
                   (s.s_fought_boss
                   && match List.rev s.s_path with Boss _ :: _ -> true | _ -> false))
             (Lazy.force first_sweep @ Lazy.force last_sweep) );
         ( "seeds 1-20: Game.step with the same choices ends on the same run"
         >:: fun _ ->
           let c = Lazy.force content in
           List.iter
             (fun route ->
               List.iter
                 (fun seed ->
                   let sim = (simulate route c seed).s_final in
                   match play_game route c seed with
                   | None -> assert_failure "Game ended with no run"
                   | Some r ->
                       assert_bool
                         (Printf.sprintf "seed %d, %s: Game and the simulation differ"
                            seed (route_name route))
                         (r = sim))
                 (List.init 20 (fun i -> i + 1)))
             [ First; Last ] );
         ( "the same seed plays the same run" >:: fun _ ->
           let c = Lazy.force content in
           List.iter
             (fun seed ->
               assert_equal (simulate First c seed) (simulate First c seed);
               assert_equal (simulate Last c seed) (simulate Last c seed))
             [ 1; 42; 200 ] );
       ]

let () = run_test_tt_main tests
