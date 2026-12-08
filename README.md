# Caml Slayers

**Project:** Slay the Caml, a terminal-based deck-building game written in OCaml. A run crosses a five-row map of fights, an elite, a rest stop and a boss, the Camel King. You choose your route, fight with cards while seeing what each enemy will do next, and add a card to your deck after each win. Beat the Camel King to win the run.

## Team members

- Nicholas Lennon (ncl46)
- Carter Chamberlain (cjc423)
- Grace Jin (gsj33)
- Kiyam Merali (km942)
- Yuan Gao (yg626)

## Team agreement

Our communication, review, and contribution rules are in [TeamContract.md](TeamContract.md).

## Install, build and test

You need OCaml 5 and opam (the CS 3110 switch works). Install the libraries once:

```bash
opam install dune yojson ounit2
```

Then, from the repository root:

```bash
dune build
```

```bash
dune test
```

To play, run this from the repository root (the game reads `data/`):

```bash
dune exec bin/main.exe
```

To load content from another folder, pass it after `--`: `dune exec bin/main.exe -- path/to/folder`. The folder needs `cards.json` and `enemies.json`, and they must include the starter cards (`strike`, `defend`, `bash`) and all six enemies the map can place (`training_slime`, `sand_viper`, `dune_guard`, `mirage_wisp`, `oasis_warden`, `camel_king`).

## Controls

Every number you type is the one shown on screen, counting from 1.

| Command | Where | Meaning |
| --- | --- | --- |
| `new [seed]` | title, game over | Start a run, optionally with a fixed seed |
| `load <file>` | title, game over | Continue a saved run, e.g. `load slay_save.json` |
| `choose <n>` | map, reward | Pick map node `n` or reward card `n` |
| `play <card> [enemy]` | fight | Play hand card `card`; give `enemy` if the card hits one enemy |
| `end` | fight | End your turn; enemies do what their intent said |
| `deck` | map, fight, reward | Show your run deck (map, reward) or this fight's cards (fight) |
| `help` | anywhere | List the commands valid on this screen |
| `quit` | anywhere | Leave the game |

## Rules

### The run

- **Start:** 80/80 HP, 0 gold. Deck: 5 Strike, 4 Defend, 1 Bash.
- **The map** has five rows and is built from the run's seed, so the same seed always gives the same map:

  | Row | Nodes |
  | --- | --- |
  | 1 | 2 fights |
  | 2 | 2 or 3 fights |
  | 3 | 1 fight and the elite, the Oasis Warden |
  | 4 | 1 rest stop |
  | 5 | The boss, the Camel King |

  You start at either row-1 fight, then move down one row at a time. Every row-1 fight leads to every row-2 fight, and every row-2 fight leads to both row-3 nodes, so your choices are which fights to take and whether to face the elite. Each fight is against one enemy; ordinary fights draw from the Training Slime, Sand Viper, Dune Guard and Mirage Wisp.
- **Elite:** the Oasis Warden is the hardest fight before the boss (75 HP) but pays 25 gold, against 5 to 10 for an ordinary fight. Winning it gives a card reward like any other fight.
- **Rest:** heal 30% of max HP, rounded up, without going over your max.
- **Winning and losing:** beating the Camel King wins the run, and reaching 0 HP in any fight loses it. Neither gives a card reward. Your HP carries over from fight to fight; only the rest stop heals you.
- **Gold:** every won fight adds the enemy's gold. There is no shop yet, so gold is your score.

### Fights

- **Your turn:** your old block is removed, energy is set to 3, and you draw up to 5 cards. A card costs its energy and its effects happen in the order listed.
- **Piles:** played cards and the rest of your hand go to the discard pile. When you must draw from an empty draw pile, the discard pile is shuffled into a new draw pile.
- **Damage:** base damage, then the attacker's Strength is added, then Weak multiplies by 0.75, then the defender's Vulnerable multiplies by 1.5 (rounding down each time). Block absorbs what is left, and the remainder comes off HP. Poison ignores block.
- **Statuses:** Strength is a stack that lasts the fight. Weak and Vulnerable last a number of turns and drop by 1 at the end of the affected actor's turn. Poison: after the actor acts, it loses HP equal to its Poison, then Poison drops by 1.
- **Enemy turn:** each living enemy, in order, loses its old block and does its shown intent. The next intents are shown after all enemies have acted.
- **End of a fight:** you win when every enemy is at 0 HP (you keep your HP and get the enemy's gold), and you lose at 0 HP. After winning any fight except the boss, you pick 1 of up to 3 cards to add to your deck.

## Decisions the team agreed on

These choices were settled during MS2. The code follows them, and changing one needs agreement from all five owners.

- **Numbering is 1-based.** Every hand, enemy, map and reward number the player types or sees starts at 1. Internal lists may count from 0, but the conversion happens once, where the UI meets Combat.
- **A card with no enemy target rejects an enemy number.** `play 2 1` on Defend is an error ("Defend does not take an enemy number. Type: play 2"), not a silent ignore. A card with any single-enemy effect must be given a living enemy number.
- **The target is checked before energy.** `play_card` checks, in order: the fight is not over, the hand number exists, the target is right, and the card is affordable. A play with a wrong target never spends energy and reports the target problem first. (Combat change in PR #11.)
- **Leftover hits on a dead target are wasted.** If the chosen enemy dies partway through a card (for example, the second hit of Twin Jab), the rest of that card's effects on it do nothing. They never move to another enemy.
- **A rejected command changes nothing.** Bad input or an illegal move leaves the game exactly as it was and prints why.

## Content format

Cards and enemies live in `data/cards.json` and `data/enemies.json`. The game loads them with `Loader.load "data"` and checks them with `Validate.content` before playing.

`cards.json` may include a top-level `reward_pool` array of card IDs. Every ID must name a loaded card; the run offers up to three distinct cards from this pool.

**IDs** are lowercase letters, digits and `_`, start with a letter, and never change once used. Saves and the starter deck refer to cards by ID. Display names can change freely.

### Cards

```json
{
  "reward_pool": ["twin_jab", "venom_dart", "war_cry"],
  "cards": [
    {
      "id": "bash",
      "name": "Bash",
      "cost": 2,
      "description": "Deal 8; apply 2 Vulnerable to one enemy",
      "effects": [
        { "type": "deal", "target": "selected_enemy", "amount": 8 },
        { "type": "apply_status", "target": "selected_enemy", "status": "vulnerable", "amount": 2 }
      ]
    }
  ]
}
```

| Effect `type` | Other fields | Meaning |
| --- | --- | --- |
| `deal` | `target`, `amount` | Attack for `amount` base damage. Target cannot be `self`. |
| `gain_block` | `amount` | You gain block. |
| `apply_status` | `target`, `status`, `amount` | Add stacks/turns of a status (`amount` ≥ 1). |
| `draw` | `amount` | Draw cards. |
| `gain_energy` | `amount` | Gain energy this turn. |

- **Targets:** `self`, `selected_enemy` (the player types an enemy number), `all_enemies`
- **Statuses:** `strength`, `weak`, `vulnerable`, `poison`

### Enemies

```json
{
  "enemies": [
    {
      "id": "training_slime",
      "name": "Training Slime",
      "max_hp": 30,
      "gold": 5,
      "behavior": {
        "type": "cycle",
        "intents": [
          { "label": "Attack 5", "actions": [{ "type": "attack", "amount": 5 }] },
          { "label": "Defend 3", "actions": [{ "type": "defend", "amount": 3 }] }
        ]
      }
    }
  ]
}
```

An **intent** is a player-facing `label` plus a list of `actions`, which run in order:

| Action `type` | Other fields | Meaning |
| --- | --- | --- |
| `attack` | `amount` | Hit the player. |
| `defend` | `amount` | The enemy gains block. |
| `inflict` | `status`, `amount` | Give the player a status. |
| `buff` | `status`, `amount` | Give this enemy a status. |

| Behavior `type` | Other fields | Meaning |
| --- | --- | --- |
| `cycle` | `intents` | Repeat the intents in order. |
| `defend_below` | `pct`, `defend`, `normal` | Use the `defend` intent while HP is below `pct`% of max; otherwise cycle `normal`. |
| `phase_at` | `pct`, `high`, `low` | Cycle `high` while HP ≥ `pct`%, then `low` once HP drops below. |
| `random_choice` | `intents` | Pick one at random (seeded) each turn. |

### Card list

Every run starts with the three starter cards. The other twelve are in `reward_pool`, so a won fight can offer them.

| Card | ID | Cost | Effect | Source |
| --- | --- | --- | --- | --- |
| Strike | `strike` | 1 | Deal 6 to one enemy | Starter (5 copies) |
| Defend | `defend` | 1 | Gain 5 block | Starter (4 copies) |
| Bash | `bash` | 2 | Deal 8; apply 2 Vulnerable to one enemy | Starter (1 copy) |
| Twin Jab | `twin_jab` | 1 | Deal 4 to one enemy twice | Reward |
| Wide Swing | `wide_swing` | 1 | Deal 5 to all enemies | Reward |
| Venom Dart | `venom_dart` | 1 | Deal 3; apply 4 Poison to one enemy | Reward |
| Dull Blade | `dull_blade` | 1 | Deal 5; apply 2 Weak to one enemy | Reward |
| War Cry | `war_cry` | 1 | Gain 2 Strength | Reward |
| Rally | `rally` | 1 | Draw 2 cards; gain 1 energy | Reward |
| Hump Slam | `hump_slam` | 2 | Deal 14 to one enemy | Reward |
| Iron Wall | `iron_wall` | 2 | Gain 12 block | Reward |
| Catch Breath | `catch_breath` | 1 | Gain 5 block; draw 1 card | Reward |
| Toxic Cloud | `toxic_cloud` | 1 | Apply 3 Poison to all enemies | Reward |
| Expose | `expose` | 1 | Apply 2 Vulnerable to one enemy; draw 1 card | Reward |
| Cactus Juice | `cactus_juice` | 0 | Gain 1 energy; draw 1 card | Reward |

### Enemy behaviors

The map places the first four enemies in ordinary fights, the Oasis Warden as the elite in row 3 and the Camel King as the boss in row 5.

| Enemy | Pattern | Counterplay |
| --- | --- | --- |
| `training_slime` | Attack 5, Defend 3, repeat | Block on attack turns, and hit hard on defend turns |
| `sand_viper` | Each turn, one at random: Attack 7; Attack 3 + 3 Poison; Defend 6 | Its intent is shown before you act, so block on Bite turns. Kill it fast: Poison keeps hurting after the fight goes on |
| `dune_guard` | Attack 8, Defend 5 + Attack 5, repeat. Below 40% HP: Defend 12 every turn | Get it from about 45% to 0 in one turn with your biggest hits, or it turtles behind 12 block |
| `mirage_wisp` | 2 Weak, Attack 10, Defend 8, repeat | Low HP (28): try to kill it before its Attack 10 turn. Weak lowers your damage for two turns, so block then |
| `oasis_warden` (elite) | At 50% HP or more: +2 Strength + Defend 8, Attack 10, repeat. Below 50%: Attack 6 twice, Attack 14 + 2 Vulnerable, repeat | Its Strength stacks every other turn, so a long fight gets dangerous. Once it's below half, block heavily on Crushing Blow turns |
| `camel_king` (boss) | At 50% HP or more: +2 Strength, Attack 8, Defend 10 + Attack 5, repeat. Below 50%: Attack 16, Attack 6 + 3 Poison, 2 Weak + 2 Vulnerable, repeat | Its Strength stacks, so it hits harder the longer the fight lasts. Pace your damage so you aren't low on HP when it drops below half and starts hitting hard |

### Adding a card or enemy

1. Add an object to `data/cards.json` or `data/enemies.json` using the format above, with a new unique ID. Add a new non-starter card's ID to `reward_pool` too; a test fails if a card can never be offered. A new enemy appears in runs only once its ID is added to `ordinary_ids` and `enemy_ids` in `lib/map.ml`. Then add a row to the card list or enemy behavior table above.
2. Run `dune test`. One test loads the real `data/` files and fails with a message naming the file, entry and field if anything is malformed or invalid. A second test fails and lists any balance warnings, such as a 0-cost card dealing more than 6 damage, a card costing more than 3 energy, or an enemy that never attacks. A third fails and lists content a run never uses or a reward pool that makes rewards a poor choice: a card in neither the starter deck nor `reward_pool`, an enemy missing from `enemy_ids` in `lib/map.ml`, or a `reward_pool` with fewer than 3 cards or with a starter card in it.
3. A misspelled field (e.g. `"cots"`), an unknown tag (e.g. status `"stun"`), a duplicate ID or a negative cost all produce errors such as:

   ```
   data/cards.json: cards[2] ("bash").effects[1].status: unknown status "stun" (expected one of: strength, weak, vulnerable, poison)
   card "cheap": cost is -1; must be 0 or more
   ```

### Save file

**Autosave.** Each time you reach the map or a reward screen, the game writes your run to `slay_save.json` in the folder you started it from. Starting a new run replaces that file, and winning or losing deletes it. To pick up where you left off, start the game and type `load slay_save.json` (any path works) on the title or game-over screen. You return to the map or reward choice the run was saved at, and the run keeps autosaving from there. `load` is not available on the map, in a fight or on a reward screen. If the save cannot be written or deleted, the game prints a line starting with `Warning:` and play goes on. `slay_save.json` is listed in `.gitignore`.

**Format.** A save is one JSON object, which the game writes on a single line. `Save.to_json` and `Save.of_json` convert between a run and this format, and `Save.write` and `Save.read` do the same through a file. This is seed 7 right after its first fight, waiting for a reward pick, spread over several lines for reading:

```json
{
  "version": 1,
  "seed": 7,
  "map": [
    { "id": 1, "row": 1, "kind": { "type": "fight", "enemy": "mirage_wisp" }, "next": [3, 4, 5] },
    { "id": 2, "row": 1, "kind": { "type": "fight", "enemy": "training_slime" }, "next": [3, 4, 5] },
    { "id": 3, "row": 2, "kind": { "type": "fight", "enemy": "mirage_wisp" }, "next": [6, 7] },
    { "id": 4, "row": 2, "kind": { "type": "fight", "enemy": "sand_viper" }, "next": [6, 7] },
    { "id": 5, "row": 2, "kind": { "type": "fight", "enemy": "training_slime" }, "next": [6, 7] },
    { "id": 6, "row": 3, "kind": { "type": "fight", "enemy": "sand_viper" }, "next": [8] },
    { "id": 7, "row": 3, "kind": { "type": "elite", "enemy": "oasis_warden" }, "next": [8] },
    { "id": 8, "row": 4, "kind": { "type": "rest" }, "next": [9] },
    { "id": 9, "row": 5, "kind": { "type": "boss", "enemy": "camel_king" }, "next": [] }
  ],
  "current_node": 2,
  "visited": [2],
  "deck": ["strike", "strike", "strike", "strike", "strike", "defend", "defend", "defend", "defend", "bash"],
  "hp": 80,
  "max_hp": 80,
  "gold": 5,
  "next_encounter": 1,
  "phase": { "type": "reward_pending", "offer": ["rally", "expose", "wide_swing"] }
}
```

| Field | Meaning |
| --- | --- |
| `version` | Always `1`. A save with any other version is rejected. |
| `seed` | The run's seed. |
| `map` | Every node: its `id`, its `row`, its `kind` (`fight`, `elite` or `boss` with an `enemy` ID, or `rest`) and `next`, the IDs of the nodes it leads to. |
| `current_node` | The node you entered last, or `null` before the first. |
| `visited` | The nodes you have entered, in order. |
| `deck` | The card IDs in your run deck. |
| `hp`, `max_hp`, `gold` | As shown on the map screen. |
| `next_encounter` | How many nodes you have entered. With `seed`, it fixes the next fight's shuffle and reward offer, so a loaded run plays out the same as the original. |
| `phase` | `{ "type": "on_map" }`, or `{ "type": "reward_pending", "offer": [...] }` with the card IDs on offer. |

Loading checks the save against the loaded cards and enemies and rejects it with a message naming the field when a field is missing, the version is not 1, a card or enemy ID is unknown, the map breaks the map rules, `visited` does not follow the map's edges, HP is outside 1 to `max_hp`, or the run is mid-fight, won or lost. Saving a run that is mid-fight, won or lost is refused too. A rejected or missing file leaves you on the same screen, for example:

```text
> load slay_save.json
Could not load slay_save.json: hp: must be between 1 and max_hp (80).

> load old_run.json
Could not load old_run.json: file not found.
```

### Fixtures for tests

`test/fixtures/tiny/` holds the smallest valid content (one card, `strike`, and one enemy, `training_slime`). Other modules' tests can use it, or build `Types.content` values by hand.
