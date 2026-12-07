(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

(** The game's logic: which screen the player is on and what each command
    does there.

    [Game] connects Loader, Validate, Map, Run, Combat, Rewards and Ui. The
    executable in [bin/main.ml] only reads a line, parses it with [Ui.parse],
    passes the command to {!step} and prints the text that comes back, so
    tests can play a whole run by calling {!step} directly. *)

type state
(** Where the player is (the title screen, the map, a fight, a reward choice
    or the end of a run) together with the run and fight data that screen
    needs. Values never change; {!step} returns a new one. *)

val initial : state
(** The title screen, before any run has started. *)

val screen : state -> Ui.screen
(** [screen s] is the screen that [s] shows. It decides the help text and
    which commands are legal. *)

val step : Types.content -> state -> Types.command -> state * string
(** [step c s cmd] carries out [cmd] on the screen [s] shows, using the cards
    and enemies in [c], and returns the next state with the text to print.

    A command that is not legal on this screen, or that fails (for example
    [play 99] or [choose 0]), returns [s] unchanged with a message saying
    what to type instead. [step] does not handle [Quit]: the caller stops
    instead of calling it. *)

val load_content : string -> (Types.content, string list) result
(** [load_content dir] loads [dir/cards.json] and [dir/enemies.json] and
    checks them with [Validate.content]. It also checks that the starter deck
    names only loaded cards and that every enemy in [Map.enemy_ids] (every
    enemy a generated map can place) is loaded. [Error msgs] lists the
    problems found. *)
