(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

(** The game's logic: which screen the player is on and what each command
    does there.

    [Game] connects Loader, Validate, Map, Run, Combat, Rewards, Save and Ui.
    The executable in [bin/main.ml] only reads a line, parses it with
    [Ui.parse], passes the command to {!step} and prints the text that comes
    back, so tests can play a whole run by calling {!step} directly. *)

type state
(** Where the player is (the title screen, the map, a fight, a reward choice
    or the end of a run) together with the run and fight data that screen
    needs. Values never change; {!step} returns a new one. *)

val initial : state
(** The title screen, before any run has started. *)

val save_file : string
(** ["slay_save.json"]: the autosave file [bin/main.ml] passes to {!step}, in
    the folder the game runs from. *)

val screen : state -> Ui.screen
(** [screen s] is the screen that [s] shows. It decides the help text and
    which commands are legal. *)

val run : state -> Types.run_state option
(** [run s] is the run on screen: [None] on the title screen. During a fight
    it is the run as the fight began (phase [Fighting]); after the run ends it
    is the final run: [Won] or [Lost], or as it stood when an error stopped it
    or the map had no node left. *)

val fight : state -> Types.combat_view option
(** [fight s] is what the combat screen shows (the hand, energy and living
    enemies), or [None] when [s] is not a fight. *)

val step :
  ?save_file:string -> Types.content -> state -> Types.command -> state * string
(** [step ?save_file c s cmd] carries out [cmd] on the screen [s] shows, using
    the cards and enemies in [c], and returns the next state with the text to
    print. Requires: [c] came from {!load_content}, and [cmd] is not [Quit]
    (the caller stops instead of calling [step]).

    A command that is not legal on this screen, or that fails (for example
    [play 99] or [choose 0]), returns [s] unchanged with a message saying
    what to type instead.

    {b Autosave.} Given [~save_file], [step] writes the run to that file with
    [Save.write] each time a step reaches the map or a reward screen, and
    deletes the file when a step ends the run with a win or a loss. A step
    that leaves the state as it was ([help], [deck], an invalid command) does
    not touch the file. If writing or deleting fails, the text ends with one
    line starting ["Warning: "] and play goes on. Without [~save_file],
    [step] never writes or deletes a file.

    {b Loading.} [load <file>] works on the title and game-over screens. It
    reads [file] with [Save.read] and shows the map or the reward choice the
    run was saved at; from then on the run is autosaved like any other. If
    [file] cannot be loaded, the text says why and the state stays as it
    was. *)

val load_content : string -> (Types.content, string list) result
(** [load_content dir] loads [dir/cards.json] and [dir/enemies.json] and
    checks them with [Validate.content]. It also checks that the starter deck
    names only loaded cards and that every enemy in [Map.enemy_ids] (every
    enemy a generated map can place) is loaded. [Error msgs] lists the
    problems found. *)
