# Games

One folder per game. Its `README.md` says how far the game gets, on which device, at which
settings, and what was measured. Its `game.env` is what the build scripts read: the game's
name, Steam id, program path, start options and default settings. To add a game, copy
[`_template/`](_template/) to `games/<id>/`, fill in `game.env`, and build with
`GAME=<id> bash aot/ios/game.sh`. Add yours with a pull request. See [CONTRIBUTING.md](../CONTRIBUTING.md) and
[docs/adding-a-game.md](../docs/adding-a-game.md).

| Game | Store | Graphics | Status | Device | Speed (conditions on the game's page) | Page |
|---|---|---|---|---|---|---|
| Palworld | Steam | Direct3D 11 | Playable in single player, from launch into the world | iPhone 16 Pro Max | About 30 real fps plus frame generation, Low | [palworld/](palworld/README.md) |

Status words, so the table stays comparable:

- **Starts**: a window or title screen appears.
- **Menu**: the main menu works.
- **World**: a level loads and the character can move.
- **Playable**: a session of several minutes runs without stopping.

A page for a game that only reaches "Starts" is welcome. Say what stopped it.

What a game's folder holds:

| File | What |
|---|---|
| `game.env` | The game's settings for every script. Each key is explained in [`_template/game.env`](_template/game.env) |
| `test.env` | Optional, for the test robot: the test world's name, where to tap on which screen |
| `screen.py` | Optional, for the test robot: tells the game's screens apart in a screenshot |
| `x64slots.json` | Fixed addresses of the game's own libraries. `aot/x64slots.py` writes it on the first build; keep it |
| `README.md` | The game's page: status, numbers with their conditions, what worked, what did not |

No game files, translated code, game art or private ids in these folders. Describe
pictures in words.
