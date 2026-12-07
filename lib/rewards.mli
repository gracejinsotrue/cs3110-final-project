(* Written with AI assistance (OpenAI Codex); reviewed and tested by Kiyam. See AUTHORS.md. *)

val generate : Random.State.t -> Types.card_def list -> Types.card_def list
(** Select up to three distinct cards; when fewer are available, return all. *)
