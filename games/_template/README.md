# <Game name>

Status: **<Starts | Menu | World | Playable>** (the words are explained in
[games/README.md](../README.md)). One or two lines: how far it gets, and what stops it.

| | |
|---|---|
| Store, app id | Steam, <id> |
| Graphics | <Direct3D 11 through DXMT> |
| Device measured | <for example iPhone 16 Pro Max> |
| Other devices | <tried, or "none"> |
| Usual settings | <preset, picture size, 3D scale, frame generation on or off> |
| Memory in the world | <GB, of the 6 GB iOS allows> |

## Measured

Give device, settings, heat state and kind of test for every number. Single runs can differ
by up to 15% with nothing changed. With frame generation on, say whether a number is real
frames or shown frames.

| What | Result | Conditions |
|---|---|---|
| Launch to menu | <s> | |
| Main menu | <fps> | |
| <a spot in the world> | <fps> | <rested or hot, one run or on/off test> |

## What worked

- <change>: <before> to <after>, <how it was measured>.

## What did not work

- <change>: <what was seen>. Things that gave nothing are as useful as the wins.

## Known problems

- <what stops or looks wrong, and where>.
- <what was not tested>.

## Game-specific notes

- <start options, libraries left out, anything in `game.env` that needs a reason>.

No game files, translated code, game art, screenshots or private ids here. Describe pictures
in words.
