(* Written with AI assistance (Claude Code); reviewed and tested by Grace Jin.
   See AUTHORS.md. *)

(* The terminal front end: argument parsing, the read-parse-print loop and the
   startup error. Everything the game does lives in [Game], so tests can call
   [Game.step] directly. *)

let rec loop c state =
  print_string "\n> ";
  flush stdout;
  match In_channel.input_line stdin with
  | None -> print_endline "\nGoodbye."
  | Some line -> (
      match Ui.parse line with
      | Ok Types.Quit -> print_endline "Goodbye."
      | Error msg ->
          print_endline msg;
          loop c state
      | Ok cmd ->
          let state, text = Game.step ~save_file:Game.save_file c state cmd in
          print_endline text;
          loop c state)

let () =
  let dir = if Array.length Sys.argv > 1 then Sys.argv.(1) else "data" in
  match Game.load_content dir with
  | Error msgs ->
      prerr_endline
        (Printf.sprintf "Could not load the game content from %s:" dir);
      List.iter (fun m -> prerr_endline ("  " ^ m)) msgs;
      prerr_endline
        "Run the game from the repository root, or pass the data folder: dune \
         exec bin/main.exe -- <dir>";
      exit 1
  | Ok c ->
      print_endline Ui.title;
      loop c Game.initial
