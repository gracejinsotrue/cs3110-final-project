(** Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

val to_json : Types.run_state -> Yojson.Safe.t
(** Encodes a run in the version 1 save format. *)

val of_json : Types.content -> Yojson.Safe.t -> (Types.run_state, string) result
(** Decodes and validates a save against loaded content. Only map and reward
    phases can be loaded. *)

val write : string -> Types.run_state -> (unit, string) result
(** Writes a save, refusing [Fighting], [Won], and [Lost] runs. *)

val read : Types.content -> string -> (Types.run_state, string) result
(** Reads and validates a save file. *)
