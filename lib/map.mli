(** Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

val enemy_ids : string list
(** Every enemy ID that [generate] may place: four ordinary enemies, the
    elite, and the boss. *)

val generate : Random.State.t -> Types.map_node list
(** [generate rng] builds a seeded five-row route with two row-1 fights, two or
    three row-2 fights, a row-3 fight and elite, one row-4 rest, and the row-5
    boss. *)

val validate : Types.map_node list -> (unit, string list) result
(** Checks the five-row shape, legal forward edges, reachability, elite
    placement, and that every path to the boss passes through the rest. *)

val available : Types.map_node list -> int list -> int option -> Types.map_node list
(** Returns unvisited row-1 nodes before the first entry, or unvisited outgoing
    nodes from the current node. *)
