# Installation and first run

These instructions target macOS and Ubuntu/Debian Linux, using a Unix shell. The team's recorded test setup is OCaml 5.3.0 with Yojson 3.0.0 on the `cs3110-2026fa` OPAM switch. The project records the tested versions and switch, but not a specific OS release. Other OCaml 5.x versions may work, but 5.3.0 is the version to use when matching the recorded setup.

## 1. Install system tools

On macOS, install Apple's command-line tools if they are not already installed, then install OPAM and Git with Homebrew:

```sh
xcode-select --install
brew install opam git
```

On Ubuntu or Debian, install OPAM, Git and the compiler build tools:

```sh
sudo apt-get update
sudo apt-get install -y opam git build-essential m4 pkg-config
```

## 2. Download the project and create a fresh OPAM switch

Run these commands from the directory where you keep your projects. The commands create a separate switch named `slay-the-caml`:

```sh
git clone https://github.com/gracejinsotrue/cs3110-final-project.git
cd cs3110-final-project
opam init -y
opam switch create slay-the-caml ocaml-base-compiler.5.3.0 -y
eval "$(opam env --switch=slay-the-caml)"
```

If OPAM is already initialized, `opam init -y` can be skipped. Install the OCaml packages from the repository root:

```sh
opam install -y dune yojson.3.0.0 ounit2 bisect_ppx
```

## 3. Build and run the tests

From the repository root (`cs3110-final-project/`), build the game and run all tests:

```sh
dune build
dune test --force
```

The card and enemy JSON files are included in `data/`; no external assets or credentials are needed. The test command includes content validation, run and save tests, UI and game integration tests, combat/status tests, and full-run simulations.

## 4. Start a game

Still from the repository root, start the terminal game:

```sh
dune exec bin/main.exe
```

At the title screen, enter a seed and choose the first displayed map node:

```text
new 42
choose 1
```

The game enters a fight and displays the enemy's intent and a numbered hand. Use the number beside Strike (or another attack card) and the enemy number shown on screen. For example, if Strike is hand card 2 and the enemy is enemy 1, enter:

```text
play 2 1
end
```

`end` lets the enemy take the displayed action. Continue playing cards and ending turns until the fight is won. The game then shows a reward offer; enter `choose 1` to add the first offered card to your deck and return to the map. The same seed reproduces the same map and encounter progression. Type `help` at any screen for the commands available there, or `quit` to leave.
