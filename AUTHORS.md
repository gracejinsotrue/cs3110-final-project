# Authors

**Slay the Caml** · Team 20 Caml Slayers · CS 3110

Each member fills in their own entry: what they built, any AI assistance and
how they reviewed and checked it, and any other sources used. The MS2 report
draws on these entries, so keep them factual and point to files and PRs.

## Nicholas (Nick) Lennon (ncl46)

**Area:** Combat engine (primary owner); backup owner for Status rules and
enemy AI.

**Files:** `lib/combat.ml`, `lib/combat.mli`, `test/combat_test.ml`, and the
`combat_test` stanza in `test/dune` (PRs #9 and #11); the shared contract
`lib/types.ml` and `lib/sigs.ml` (PR #5, frozen on 2026-11-23 with all five
owners' approval); `TEAM_PLAN.md`.

**AI assistance:** Claude Code (Anthropic) wrote the first versions of the
files above from the team plan:
- the `Combat.Make (Status) (Enemy_ai)` interface and implementation;
- the black-box test suite and its fake Status and AI modules.

It also wrote throwaway scripts that played seeded fights through Loader, Run,
Rewards and Grace's game (not committed). It drafted the descriptions for PRs
#9 and #11 and the acknowledgement comments at the top of each Combat file.
It also converted the team plan into `TEAM_PLAN.md` and added the type-sketch
changes and the contract freeze to it.

Claude Code also helped draft `lib/types.ml` and `lib/sigs.ml`. Most of their
design came from the team's own discussion, and all five owners reviewed the
draft before approving the freeze.

**Review and checks:**
- **Code review:** I reviewed every line of the Combat code and tests. As
  backup owner, I also reviewed Yuan's `lib/status.ml` and `lib/enemy_ai.ml`.
- **Decisions after review** (made in PR #11):
  - the target is checked before the energy cost;
  - errors when there is only one choice read "the only enemy is 1";
  - setup errors are returned as values;
  - a leftover hit on a dead target is never moved to another enemy;
  - all of a fight's randomness comes from the seed Main passes in.
- **`dune test`:** all 52 Combat tests pass (my 51, plus Yuan's Vulnerable
  timing test). The expected values come from the rules in `README.md`, worked
  out before the code was run, not copied from its output.
- **Planted bugs (run by Claude Code):** deliberate bugs went into `combat.ml`
  (for example, discarding a card before its effects, or applying Vulnerable
  before Strength and Weak). The tests had to catch each one. One bug was
  missed at first, so that test was strengthened.
- **Integration (Claude Code's scripts):** seeded runs on the real `data/`
  files went through Loader, Validate, Run, Combat, Rewards and back to the
  map, ending in both wins and losses. A scripted playthrough of `bin/main.ml`
  also worked.

**Other sources:** none.

**MS3:**
- **Area:** the full-run simulation test, the test plan, coverage, and the
  report and submission; backup owner for Status and enemy AI (Yuan).
- **Files:** the new `test/full_run_test.ml` and its stanza in `test/dune`
  (N1), with the team's test plan in the comment at its top (N3), PR #35;
  the `bisect_ppx` instrumentation line in `lib/dune` and the coverage files
  in `.gitignore` (N2), PR #36; the AI acknowledgement comments at the top of
  `lib/types.ml` and `lib/sigs.ml` (N4) and this entry, PR #37; the
  TeamContract wording in PR #22.
- **AI assistance:** Claude Code (Anthropic) wrote the simulation test, the
  test plan, the coverage setup, the acknowledgement comments and this entry
  from the team's MS3 plan. It also wrote a throwaway script that plants bugs
  one at a time (not committed).
- **Review and checks:**
  - **Code review:** I read `full_run_test.ml` and its test plan and changed
    nothing.
  - **`dune build` and `dune test --force`:** on OCaml 5.3.0 with Yojson
    3.0.0, the build shows no warnings and all 309 tests pass, 6 of them in
    `full_run_test`. I reran both on my own cs3110-2026fa switch after the
    merge (master at 9a5926b), with the same result and the same printed win
    rates.
  - **What the simulation checks:** seeds 1 to 200, twice: once entering the
    first reachable node (the task's policy) and once the last, because the
    map lists the row-3 fight before the elite and the first-node bot never
    meets the elite. After every step it checks that each play is accepted,
    HP stays in range, energy and hand size follow Combat's rules, each node
    is an edge from the last, rest heals ceil(30%), gold and the deck change
    by the right amounts, and a won run ended on the boss. One test plays
    seeds 1 to 20 through `Game.step` with the same choices and gets exactly
    the same final run, so the printed numbers describe the real game.
  - **Planted bugs (run by Claude Code):** 17 bugs, one at a time, in
    `run.ml`, `map.ml`, `rewards.ml` and `combat.ml`. Against the first
    version, a card's Draw being ignored got through, and drawing no cards at
    the start of a turn was caught only because no run got past its first
    fight. Hand-size checks were added for both. Now 15 of 17 make the suite
    fail with a message naming the seed and step. The other 2 (`Map.available` ignoring visited nodes, or offering the
    whole next row) act exactly like the correct code on generated maps;
    `run_test` checks those rules on hand-written maps.
  - **Results for the balance pass** (printed, not asserted): first-node
    route, 200 of 200 runs reach the boss and 152 win (76.0%), with 26.0 HP
    left on average on a win. Last-node route through the elite, 139 reach the
    boss and 41 win (20.5%); 61 runs die to the elite.
  - **Coverage (`bisect_ppx`):** 93.0% of the project with every suite.
    Every module is above 80%: Combat 97.4%, Enemy_ai 100%, Game 93.2%,
    Loader 93.1%, Map 89.1%, Rewards 100%, Run 95.7%, Save 82.9%, Status
    100%, Ui 96.3%, Validate 97.4%. The full-run suite alone covers 55.3%.
  - **Backup review of Yuan's PR #23 (enemies):** Carter merged it before I
    reviewed, so I reviewed it on `master`. Each enemy matches the plan's
    design (IDs, HP, gold, behavior type and intents). The one change,
    Crushing Blow inflicting Vulnerable 2 instead of 1, is right: the
    player's statuses tick at the end of the player's turn, so Vulnerable 1
    would expire before any enemy attacked. Every Y2 check has a test
    (turns 0 to 3 for each enemy, `dune_guard` at 18/46 and 19/46 HP,
    `oasis_warden` at 37/75 and 38/75, and `sand_viper`'s 20 repeatable
    intents and all 3 within 100 turns), and the real data passes `Validate`
    with no warnings. I found no problems.
  - **Backup learning:** the review above, and the simulation fights every
    behavior type (cycle, defend-below, phase-at and random choice) through
    real Combat with the real `Status` and `Enemy_ai`.
  - **Manual run:** after the freeze I played seed 3110 to a loss. I beat a
    Training Slime (75/80 HP, 5 gold, took Iron Wall), then ended every turn
    against the Sand Viper without playing a card. HP, block, Poison ticks and
    the draw and discard piles matched the rules each turn; a Strike with no
    target and a card with no energy left were refused with clear messages;
    and the run ended at 0 HP on the game-over screen. One small issue: the
    game-over line says "Type new to start another run, or quit." without
    `load <file>`, though `help` there lists it.
- **Other sources:** the team's MS3 decisions and task messages; no external
  sources.

## Carter Chamberlain (cjc423)

**Area:** Content, loading and validation (primary owner), and the README.
Backup owner for UI and Main (Grace) and for checking reward IDs (Kiyam).

**Files:** `lib/loader.ml`, `lib/loader.mli`, `lib/validate.ml`,
`lib/validate.mli`, `data/cards.json`, `data/enemies.json`,
`test/content_test.ml`, `test/fixtures/`, the first `dune-project`,
`lib/dune` and `test/dune`, and the README's build, rules, content-format and
agreed-decisions sections (PRs #6 and #13).

**AI assistance:** Claude Code (Anthropic) debugged the first versions of the
files above from the team plan:
- the JSON format and the MS2 card and enemy set;
- the Loader, with error messages that name the file and field;
- Validate's errors, balance warnings and ID checks;
- the content tests and the bad-input fixtures.

In PR #13 I wrote:
- the Yojson 3 build fix in `lib/loader.ml`;
- the reward-offer tests;
- the README decisions section.

It drafted my MS2 report section.

**Review and checks:**
- **Code review:** I reviewed the code, focusing on the types used in the JSON
  format and the data passed between modules (`Types.content`, the reward pool,
  and the IDs Main checks at startup).
- **`dune test`:** all 55 content tests pass. These include one fixture per
  kind of bad input, each of which must give an error naming the field and the
  bad value.
- **Build fix:** `master` failed to compile on the course's Yojson 3.0.0. A
  fresh clone with the fix applied builds and passes every suite.
- **Backup checks (run by Claude Code):**
  - **For Kiyam:** reward offers over 500 seeds contain only known cards from
    the reward pool.
  - **For Grace:** PR #10 was built with the fix and played through a seeded
    game to victory and a reward pick, with invalid commands rejected.

**MS3:**
- **Files:**
  - PR #26: six new reward cards in `data/cards.json` (Hump Slam, Iron Wall,
    Catch Breath, Toxic Cloud, Expose, Cactus Juice); three new tests in
    `test/content_test.ml`; the README's card list, install line and
    adding-a-card steps; and the AI acknowledgement comments at the top of
    `lib/loader.ml`, `lib/loader.mli`, `lib/validate.ml`, `lib/validate.mli`
    and `test/content_test.ml`.
  - PRs #28 and #34: the README for the full game. That covers the intro, the
    run rules (the five-row map, the elite, rest, the boss and gold), which
    enemies are ordinary, elite and boss, adding an enemy to the map, the
    `load` command, and the "Save file" section with autosave, the JSON format
    and the reasons a save is rejected.
  - PR #40: the fight screen explains every active status under the player
    or enemy that has it (what it does and when it drops), and each new turn
    opens with a full-width `TURN n` banner, so turns are easy to tell apart.
    Files: `lib/ui.ml`, `lib/ui.mli`, `lib/game.ml`, `test/ui_test.ml` and
    `test/game_test.ml`.
  - PR #43: the demo video, `demo/final_project_demo.mp4` (8:23), and a
    `.gitattributes` rule that keeps `demo/` out of `source.zip`.
  - PR #44: `Validate.usage_warnings` in `lib/validate.ml(i)`, the last
    content checks the team plan listed: a card in neither the starter deck
    nor the reward pool, an enemy the map never places, and a reward pool with
    fewer than 3 distinct cards or a starter card in it. Seven new tests in
    `test/content_test.ml`, a README line in "Adding a card or enemy", and
    this entry.
- **AI assistance:** Claude Code (Anthropic) wrote the JSON for the cards, the tests, and README
  changes from the team's MS3 plan. It also wrote the code and tests in PRs
  #40 and #44, rendered the demo video in #43 from my FilmCraft edit (with
  ffmpeg, from the cut list in the project file), and drafted the #40, #43
  and #44 parts of this entry from the checks below.
- **Review and checks:** I reviewed my code for correctness (especially the types and the inter-module communication). I also reviewed and edited the drafts for my README.md section.
  - **Code review:** I reviewed all of Kiyam's PRs, checking for conflicts with the repo. His structure looked good and his logic did as well.
  - **PR #26:**
    - `dune build` shows no warnings, and `dune test` passes all five suites,
      with 58 content tests.
    - The new tests check each new card's cost and effects, that every
      non-starter card is in the reward pool, and that every enemy on the run
      map for seeds 0 to 199 exists in `data/`.
    - A planted bug (a map node naming an enemy that is not in `data/`) made
      the map test fail with `seed 0: unknown enemy ID "dragon"`.
    - A scripted fight played each new card. Every card did what its text
      says; for example, Hump Slam on a Vulnerable Training Slime took it from
      30 to 9 HP (14 × 1.5 = 21).
  - **Backup review of Kiyam's #27:** it covers each
    point the plan asked me to check. `Map.validate` rejects a map with no
    boss, an elite before row 3, and a route that skips the rest node; a test
    validates the maps for seeds 1 to 1,000; there is one test per kind of bad
    save; `Save`'s errors name the field; and it builds on Yojson 3.0.0. I
    merged it.
  - **Merging:** I merged #22 to #25 and #27 to #33; Grace merged my #26.
    After #26 and #27, a fresh clone of `master` built with no warnings on
    cs3110-2026fa, `dune build @doc` worked, and all 239 tests passed. After
    #33, `master` builds with no warnings and all 303 tests pass; after #40,
    314; with #44, 321.
  - **PR #40 (fight screen):** each status line was checked against the
    rules in `lib/status.ml` and `lib/combat.ml`. Five new tests: four in
    `test/ui_test.ml` (a status's text appears under the actor that has it;
    each status's text for the player and for an enemy; no text when nothing
    is active; the banner against the one-line redraw header) and one in
    `test/game_test.ml` (a new turn opens with the banner; playing a card
    does not). In real seeded games all eight lines appeared
    (four statuses, on the player and on an enemy), and the runs ended exactly
    as they did before the change.
  - **PR #44 (usage warnings):** the real `data/` files give no usage
    warnings. Three planted bugs each made tests fail: counting a card
    listed twice in `reward_pool` as two cards, calling starter cards unused,
    and skipping the unused-enemy check.
  - **Full runs:** after #27, the 200-run script finished
    every run without an error. Every run reached the Camel King and 152 beat
    it, and all six new cards were offered and played. After #33, the real
    game played seeds 1 to 5 and 7 to the end: five wins and one loss (seed 5,
    to the Camel King). `slay_save.json` existed after every step on the map
    or a reward screen and was gone after the win and the loss.
  - **README checked against the game:** the example
    save is the one the game writes for seed 7 after its first fight, and
    `Save.of_json` reads it and writes it back unchanged. `load` of that file
    shows the same Rally, Expose and Wide Swing offer. The two error messages
    shown are the game's own output. `load` is refused on the map, in a fight
    and on a reward screen, and a new run replaces the save.
  - **Manual run:** on 2026-12-07 I played seed 2770 by hand (`new 2770`),
    recorded for the demo video. I beat the Camel King with 60/80 HP, 71 gold
    and a 13-card deck. Nothing was confusing. If we kept going,
    the next steps I would want are a shop, so gold buys something, and more
    maps.
  - **Fresh clone and `source.zip`:** for 53881e7 (after #40) a fresh clone of
    `master` built with no warnings on cs3110-2026fa, all 314 tests passed,
    `dune build @doc` worked, a scripted run autosaved and
    `load slay_save.json` restored it, and `git archive` made a `source.zip`
    with no `_build`, `.git` or save file. The unzipped copy built and
    passed all 314 tests. For 9d70127 (#44, the last code change), a fresh
    clone of the PR branch passed the same check with all 321 tests, and the
    zip left out `demo/`. The commit after it only adds these two sentences.
- **Backup learning:** As Kiyam's reviewer I read `lib/map.ml`, `lib/run.ml`
  and `lib/save.ml` closely enough to document them: the README's map table,
  rest healing (30% of max HP, rounded up) and the save format come from that
  code, and the example save was checked against it. As Grace's backup, the
  README's `load` and autosave text describes what `lib/game.ml` does, checked
  by playing the real game.

**Other sources:** Yojson and OUnit2 documentation. The game's genre and the
starter card names Strike, Defend and Bash come from *Slay the Spire* (Mega
Crit). All other card and enemy names, values and text are our own.

## Grace Jin (gsj33)

**Area:** UI, input and integration (primary owner); the dune build and merging.
Backup owner for content, loading and validation (Carter).

**Files:** `lib/ui.ml`, `lib/ui.mli`, `bin/main.ml`, `bin/dune`,
`test/ui_test.ml`, the `ui_test` stanza in `test/dune`, and the run
instructions in `README.md` (PR #10).

**AI assistance:** Claude Code (Anthropic) wrote the first versions of the
files above from the team plan, plus the PR #10 description and the
acknowledgement comment at the top of each file.

**Review and checks:**
- **Code review:** I reviewed the Ui and Main code and the 55 UI tests.
- **`dune test`:** all tests pass.
- **Playthroughs (run by Claude Code):** seeded games of `bin/main.exe` on the
  real `data/`: a win through the reward pick, a loss, invalid commands, and a
  missing data folder.

**Other sources:** none.

**MS3:**
- **Area:** the game loop, autosave and `load` (primary owner); backup owner
  for content, loading and validation (Carter); merging PRs.
- **Files:** the new `lib/game.ml`, `lib/game.mli` and `test/game_test.ml`
  (with its stanza in `test/dune`); `bin/main.ml`, `lib/ui.ml`, `lib/ui.mli`
  and `test/ui_test.ml`; the AI acknowledgement comments at the top of all
  seven files. PRs: #30 (G1) moves the game logic from `bin/main.ml` into
  `Game`, #32 (G2) checks every enemy in `Map.enemy_ids` at startup, #33 (G3)
  adds autosave and `load <file>`, #31 (G4) adds the smoke tests, and #29
  (G6) is this entry. The two recorded runs are in `runs/grace_ms3_runs.txt`.
- **AI assistance:** Claude Code (Anthropic) wrote the code and tests above
  from the team's MS3 plan. It also wrote the PR descriptions, this entry and
  drafts of my report sections. It wrote two throwaway scripts that are not
  committed. One replays recorded games on two builds and compares the
  output. The other plants bugs in `lib/game.ml` one at a time. Several Claude
  Code agents reviewed the changes, which led to more tests and clearer `load`
  messages.
- **Review and checks:**
  - **Code review:** I read `game.ml`, `game.mli` and `game_test.ml` in PRs
    #30 to #33 before they merged, and changed nothing.
  - **`dune build` and `dune test --force`:** on cs3110-2026fa (Yojson
    3.0.0), the build shows no warnings and all 303 tests pass. That includes
    63 in `game_test` and 56 in `ui_test`.
  - **G1 changed no behavior (run by Claude Code):** Claude Code recorded 24
    seeded games, including `new 7` to a win and to a loss. They print the
    same text on master and after the move, byte for byte, and so does the
    missing-data-folder error. After G3, the same games differ only in the
    title's autosave line, the `load` help line and the `load` reply. None
    leaves a save file behind.
  - **Planted bugs (run by Claude Code):**
    - With the old seed-0 enemy check put back, 2 of the 6 enemy tests fail.
      `dune_guard` and `sand_viper` are not on the seed-0 map.
    - Claude Code planted 24 bugs in `lib/game.ml`, one at a time, and each
      made at least one test fail. Examples: never deleting the save, saving
      the run from before the step, accepting `load` mid-fight, and giving
      every fight the same random stream.
    - Eight bugs got past the tests when first planted. Four came from the
      first review: three new tests and one extended test catch them now.
      Four came from a second review before the PRs (a failed delete warning
      twice, a loaded run not being autosaved, and two ways of garbling the
      `load` error): three extended tests catch them now.
  - **Coverage (bisect_ppx):** 93.2% of `lib/game.ml` (204 of 219 points),
    and 93.0% of the whole project. Of the 15 points no test reaches, 13
    handle errors that `Game` rules out earlier, such as `Run.enter_node`
    rejecting a node that `Run.available_nodes` listed. The other 2 need a
    hand-edited save that ends on the boss.
  - **Recorded runs (run by Claude Code, after the freeze):** at my request,
    Claude Code typed commands into `bin/main.exe` built from master at
    55c246b and recorded two runs in `runs/grace_ms3_runs.txt`. Seed 7 won:
    it quit after the first reward and continued with `load slay_save.json`,
    and ended with the same fights, rewards and 19 HP as seed 7 played in one
    session. Seed 3 lost by ending every turn against the Sand Viper; each
    turn's HP loss was the Poison tick plus the attack. The save was there
    after the quit and gone after the win and the loss, and invalid commands
    were refused with their usual messages. Nothing looked wrong.
  - **Backup learning:** G2 changed how `Game` calls Carter's `Validate`. Its
    tests rebuild `data/` without one enemy and check `Validate`'s exact
    message. Before merging Carter's PR #26, I read its six reward cards and
    the new checks in `test/content_test.ml`, and ran `dune build` and
    `dune test` on cs3110-2026fa. To add a card if Carter were away, I would
    add it to `cards` in `data/cards.json` using existing effect types, and
    its ID to `reward_pool`; `Validate.content` and `content_test` then check
    it. A new enemy goes in `data/enemies.json`. To appear on a map, it also
    needs a place in Kiyam's `lib/map.ml`, its ID in `Map.enemy_ids`, and its
    ID in the six that `game_test` writes out.
  - **Merging:** Carter merged #22 to #25, #27 and #28 while my branches were
    in progress, and then my own PRs #29 to #33. I merged #26, and then #34
    to #40: Nick's full-run test (#35), coverage stanza (#36) and AUTHORS
    updates (#37, #38), Carter's README and AUTHORS section (#34) and fight
    screen (#40), and Yuan's AUTHORS update (#39). Claude Code checked each
    of my merge commits afterwards on cs3110-2026fa: each builds with no
    warnings and passes every test (303 after #34 and #37, 309 after #35,
    #36, #38 and #39, and 314 after #40).
- **Other sources:** the team's MS3 decisions; no external sources.

## Kiyam Merali (km942)

**Area:** Map, rewards, and run progression; backup for UI/integration and
content/loading.

**Files:** `lib/map.ml(i)`, `lib/rewards.ml(i)`, `lib/run.ml(i)`,
`lib/types.ml`, reward-pool loading and validation in `lib/loader.ml(i)` and
`lib/validate.ml(i)`, `test/run_test.ml`, and related content tests (PR #7 and
this follow-up branch).

**AI assistance:** OpenAI Codex assisted with the map, rewards, and run
implementation, reward-pool changes, and follow-up tests. It drafted the fixed
route, seeded reward selection, run transitions, loader/validation changes,
and rejection/phase-transition tests.

**Review and checks:** I personally reviewed the implementation and tests. The
follow-up adds tests for unreachable nodes, invalid reward choices,
`after_combat` outside a fight, and the map → fight → reward → map transition.
All tests passed.

As Carter's backup, I read the Loader and Validate interfaces/tests and
coordinated the reward-pool field so reward IDs are checked against loaded card
definitions. As Grace's backup, I reviewed the local UI/Main changes for PR #10
and ran their test suite.

**Other sources:** Team plan, README, shared type contract, and MS1Report.pdf;
no external sources.

**MS3:**
- **Area:** generated maps, seeded map progression, and save/load support.
- **Files:** PR #27 added generated five-row routes and map validation in
  `lib/map.ml(i)`, seeded map creation in `lib/run.ml`, JSON save/load in
  `lib/save.ml(i)`, `test/run_test.ml`, `test/save_test.ml`, their stanzas in
  `test/dune`, and `slay_save.json` in `.gitignore`.
- **AI assistance:** OpenAI Codex assisted with the map generator and
  validator, save format and parser, tests, acknowledgement comments and this
  section.
- **Review and checks:**
  - **Code review:** I personally reviewed the map, run and save code and
    tests. I also reviewed Grace's integrated game loop in `lib/game.ml` and
    its tests; everything checked out.
  - **Map and run behavior:** maps use a seeded five-row layout with ordinary
    fights, a row-three elite, a rest node and a row-five boss. Validation
    checks the route shape, legal forward edges, reachability, elite placement
    and that every boss path passes through the rest. `Run.new_run` uses the
    same seed to create a reproducible map.
  - **Save behavior:** version 1 JSON preserves run progression. Loading checks
    card and enemy IDs, map validity, HP and phase; saving is refused during a
    fight and after a run ends.
  - **Tests:** `test/run_test.ml` has 15 tests for deterministic and varying
    seeds, 1,000 generated maps, invalid layouts, known enemy IDs, reaching
    the boss through the rest, healing, run transitions and reward choices.
    `test/save_test.ml` has 13 tests for fresh, mid-run and reward round trips,
    malformed or unknown data, invalid phases and maps, and file read/write.
  - **Build and test on PR #27:** `dune build` and `dune test --force` passed
    all 236 tests on the Yojson 3.0.0 switch at that point.
  - **Manual test:** I manually tested the terminal game.
  - **Save/Main integration:** Grace completed app-level autosave and load in
    `lib/game.ml`, using the Save API alongside `Map.enemy_ids`. I reviewed
    the integration and its tests, and they checked out.
  - **Backup learning:** The MS2 entry describes how I learned Carter's
    Loader/Validate area. For MS3, I reviewed how Grace's game loop uses
    `Save.mli` and `Map.enemy_ids` to connect saving and map content.
- **Other sources:** MS3 team decisions pasted in the project thread; no
  external sources.

## Yuan Gao (yg626)

**Area:** Status rules and enemy AI (primary owner); backup owner for the
Combat engine.

**Files:** `lib/status.ml`, `lib/status.mli`, `lib/enemy_ai.ml`,
`lib/enemy_ai.mli`, `test/status_ai_test.ml`, the `status_ai_test` stanza in
`test/dune`, and the `camel_king` boss in `data/enemies.json` (PR #8). Also
the `camel_king` row in the README's behavior table, and the test "Vulnerable
2 on an enemy boosts hits for two player turns" in `test/combat_test.ml`.

**AI assistance:** Claude Code (Anthropic) wrote the first versions of the
files above from `types.ml`, `sigs.ml` and the team plan. That covers the
Status and Enemy_ai implementations, the 35 tests, the boss design, the extra
Combat test and the PR #8 description.

**Review and checks:**
- **Code review:** I reviewed `status.ml` and `enemy_ai.ml` against the
  contracts in `sigs.ml`. Each `.mli` is `include Sigs.STATUS` or
  `include Sigs.ENEMY_AI`, so the build fails if either module stops matching.
- **`dune test`:** all 35 Status and Enemy AI tests pass. The expected values
  come from the rules in `README.md` and `sigs.ml`. For example, Vulnerable
  turns 10 into 15, and Strength 4 then Weak turns 6 into 7 (8 if Weak were
  applied first). One test checked the wrong thing at first: it couldn't tell
  whether Strength or Weak came first. It was replaced with a case where the
  order changes the result.
- **Boss:** `camel_king` passes `Validate` with no warnings. A test checks that
  it switches to its low-HP pattern below 50% HP.
- **Combat backup:** I reviewed when `lib/combat.ml` calls Status (outgoing,
  then incoming, then block; the player ticks at the end of their turn; each
  enemy ticks right after its own action; poison ignores block). It matches
  `sigs.ml`. I added one end-of-turn test for the case no test covered: how
  long a Vulnerable that the player puts on an enemy lasts.

**Other sources:** none.

**MS3:**
- **Files:** four new enemies in `data/enemies.json` (`sand_viper`,
  `dune_guard`, `mirage_wisp` and the elite `oasis_warden`), so every behavior
  type now appears in real content; 11 new tests in `test/status_ai_test.ml`
  (46 in all); one row per new enemy in the README's behavior table (PR #23).
  AI acknowledgement comments at the top of my five files (PR #24).
- **AI assistance:** Claude Code wrote the enemy JSON from the team's starting
  design, the 11 tests, the README rows, the acknowledgement comments and the
  PR text.
- **Review and checks:**
  - I checked each enemy against the design in the MS3 plan. One change: the
    elite's Crushing Blow inflicts Vulnerable 2, not 1. The player's statuses
    tick at the end of their turn, so Vulnerable 1 from an enemy would expire
    before any enemy attacked and do nothing.
  - The expected test values come from the design and the `Enemy_ai` rules,
    not from running the code: for example 18/46 HP is 39.1% (defends) and
    19/46 is 41.3% (does not); 37/75 HP is below 50% and 38/75 is not.
  - `dune test`: all suites pass, and a test checks that the real `data/`
    passes `Validate` with no warnings.
  - **Balance pass:** numbers from Nick's full-run simulation
    (`test/full_run_test.ml`, greedy bot, seeds 1 to 200), run by Claude Code
    on the final master. Entering the first reachable node (never the elite):
    100% reach the boss and 76.0% beat it, with 26.0 HP left on average after
    a win. Entering the last reachable node (through the elite): 69.5% reach
    the boss and 20.5% beat it; the elite ends 61 runs and the boss 98. The
    bot plays the first card it can afford, so a person should do better. The
    boss is beatable and not trivial, and the elite is a real risk, which is
    what an optional harder fight should be. I changed no numbers: the
    results did not call for it, and the 16:00 code freeze had passed. My
    two manual runs: not done.
  - **Backup review of Nick's simulation (PR #35):** done after it merged,
    with Claude Code. It drives the real `Combat.Make (Status) (Enemy_ai)`,
    so the turn order is Combat's, which `test/combat_test.ml` checks against
    `sigs.ml`. The bot only plays cards it can afford, gives enemy 1 only to
    cards that need a target, and the test fails on any rejected play or
    `end`, so every command it plays is legal. It also checks energy and hand
    size after each play. I found no problems.
- **Other sources:** none.
