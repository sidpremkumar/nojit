# Contributing

This repo is meant to be built on. Palworld was the first game; make your own.

- **Make an app for your game.** One folder under `games/`, one settings file, then build.
- **Write your own skill.** The agent skills in `.claude/skills/` say how to add a game, what
  to measure and what to speed up. Add what you learn, or write a new one.
- **Send it back.** A new game, a fix, a skill, or a write-up of where you got stuck. All of
  it helps the next person. Getting stuck half way is worth sharing too.

## Add or propose a game

1. Read [docs/adding-a-game.md](docs/adding-a-game.md). It maps the method to the scripts.
2. Open an issue to say which game you are trying, or go straight to a pull request.
3. In the pull request, add the game's folder `games/<id>/` (copy [games/_template](games/_template/);
   [games/palworld](games/palworld/README.md) is a filled-in one) and a row in
   [games/README.md](games/README.md). The folder holds `game.env`, which the build reads, and
   `README.md`, the game's page.
4. Include the code changes the game needed, if any. Tool fixes that help every game are
   very welcome on their own.

A game page with "starts, then stops at the title screen" is a fine contribution.
Say how far it got and what the log showed.

If you use Claude Code, the skills in `.claude/skills/` walk through the same steps:
`add-a-game`, `measure-performance`, `optimize-a-game`, `safe-device-testing`.
When you measure something new, add it to `optimize-a-game` and to the game's page.
The skills are meant to grow.

## Hard rules

These are not negotiable. A pull request that breaks one will be closed.

- **No game files.** No executables, DLLs, paks, saves or config files copied from a game.
- **No translated code.** That means `*.rec`, `*.code`, `code.bin`, `blocks*.dylib`,
  `dyn.bin`, and anything else made from a game's code. `.gitignore` covers these; do not
  force-add them.
- **No game art.** No icons, logos, key art or screenshots of a game. Describe what you
  saw in words.
- **No private ids.** No Steam account names or ids, tokens, device ids (UDIDs), bundle
  ids tied to a person, save ids, or absolute paths from your machine. Check logs before
  you paste them.
- **Leave copy protection intact.** The method runs the game's own protection code and
  lets the store's client check ownership. Do not remove, patch or fake any of it, and do
  not describe how to.
- **Do not send changes upstream to FEX-Emu.** Their policy is not to accept AI-generated
  code, and the patches here were written with AI help. See [NOTICE](NOTICE).
- **Personal use, with your own copy.** Never share a built app, `build/`, `local/` or a
  recording.

## Licence of contributions

By contributing you agree that your contribution is accepted under the repository's
licence terms, and that the author may also use it commercially. The terms are in
[LICENSE](LICENSE) and [NOTICE](NOTICE). Changes to files that carry an upstream
licence (the patches, `aot/steam/`) stay under that licence.

## Reporting results honestly

Numbers here are only useful if the conditions come with them. For every speed number, give:

- **Device.** For example "iPhone 16 Pro Max".
- **Settings.** Preset, resolution scale, world rules, frame generation on or off.
  With frame generation on, say whether the number is real frames or shown frames.
- **Heat state.** The log prints `[heat] cool`, `warm` or `hot`. Say which, and whether
  the phone rested before the run.
- **Kind of test.** A single run, or one change switched on and off inside one run.

Two identical runs can differ by up to 15%. So:

- A difference of a few percent between two separate runs proves nothing. Say "no worse"
  or "unclear", not "faster".
- A claim of a gain should come from an on/off test inside one run, or from many runs.
- Say what was not tested. "Seen once" and "not re-tested" are honest and useful.
- Check the picture as well as the number. A stopped game leaves its last frame on
  screen, and a wrong shortcut can draw the wrong thing quickly.

If something failed or gave nothing, write that down too. The list of things that did
nothing saved more time than the list of wins.
