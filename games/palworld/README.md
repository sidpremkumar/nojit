# Palworld

Status: **playable in single player**, from launch into the world, as signed code with no
JIT, VPN or debugger. Numbers are from [docs/how-we-did-it.md](../../docs/how-we-did-it.md)
(written 28 December 2026) and `docs/bench.tsv`.

| | |
|---|---|
| Store, app id | Steam, 1623730 |
| Graphics | Direct3D 11 through DXMT |
| Device measured | iPhone 16 Pro Max |
| Other devices | iPhone Duo: ran with JIT earlier (about 20 fps walking); not measured with this version |
| Usual settings | Low preset, 3D world at 60% size, 960 x 540 game picture, TAA, frame generation on |
| Memory in the world | 4.2 to 4.8 GB of the 6 GB iOS allows |

## Measured

Unless noted: iPhone 16 Pro Max, Low settings, real frames. "Rested" means the phone
cooled before the run. Single runs can differ by up to 15% with nothing changed.

| What | Result | Conditions |
|---|---|---|
| Main menu | 60 fps | After joining jumps before signing (28 before) |
| Launch to menu | 29 s, later 19 s | 77 s before |
| Quiet spot in the world | 42.7 real fps | Rested, normal Pals, one run. 17.6 at the start of the graphics work |
| Meadow, normal Pals | 41.5 real fps over 4 minutes | Fell to 35 in the last 30 seconds |
| What you see when playing | 30 real + 30 generated, about 60 | Held for 5 minutes on a hot phone |
| High settings | About 21 real fps | One spot |
| Crowd world | About 30 real fps (29.8 fps, 126 ms processor time per frame) | Test world with raised Pal counts, one run |
| Base of 770 pieces | 52.3 fps | Walls hide the scenery |
| Base of 1,991 pieces, street | 43.8 fps | Normal Pals |
| Same base, 6 times the Pals | 31.9 fps | |
| Bag open | 22 to 26 fps | Frame generation on, hot phone |
| All drawing switched off | 55 to 60 fps | Hot phone. Shows the translated game can nearly keep up |

## What worked

- Rewriting uneven memory accesses at build time: first frame 42 to 9 s (simulator).
- Joining jumps before signing: menu 28 to 60 fps, start 77 to 29 s.
- Madeira's own switches (fast thread sync, disk-backed memory, half-size textures): memory
  from over 6 GB to 4.8 GB in the world.
- Smaller picture and TAA instead of TSR: 17.6 to 21.8 fps, rested.
- Simpler copies of heavy shapes: 21.8 to 24.4 fps, rested.
- Graphics memory from a pool: 26.8 to 32.0 fps, rested.
- 3D world at 60% size: 32–35 to 43 fps in the quiet spot.
- Lighter effects: 36.9 to 41.3 fps, switched on and off 12 times in one run.
- Frame generation: 30 real plus 30 generated frames. Controls still respond like 30.
- The game's own "Pal animation every 3rd or 4th frame" switch (`pal.CustomURO`):
  +1.9 to +3.1 fps in the crowd, on/off inside one run. Off by default in the menu.
- Main game thread marked time-critical: stays on the fast cores. A few percent at most.

## What did not work

- Leaner translated code: 22% smaller busiest code, 28.3 fps against 31.1 in its first
  crowd test. A second pass gave 29.8 against 29.1, inside the noise. Open.
- Hand-written loops: faster on the Mac, but that build ran the crowd at 21.6 fps against
  31.1. Cause unknown. Not included in this repository.
- A faster game clock: saved 15% processor time in the capped calm world; unproven in the
  crowd. Not kept.
- Longer rest, telling iOS the app is a game, raising helper thread priorities, skipping
  or simplifying hidden shapes, thinning leaves, a 30 fps cap for heat, Unreal's general
  animation-rate switch: nothing measurable.
- Cloth and bouncy-part physics off, fancy lighting off: about +1 fps each alone, but all
  stacked gave only +0.6 to +1.1 fps over 7 on/off pairs.

The full tables are in the write-up, sections 4 and 6.

## Known problems

- **Crowds: about 30 real fps.** With many Pals the main game thread is the limit, not the
  graphics chip (a Metal recording showed the chip idle 61% of the time there).
- **First-visit stutters.** Short drops when entering new areas. The bag is slow to open.
- **Downloading the game inside the app is not built.** The game's files are copied to the
  phone from the Mac.
- 60 real frames in the open world is not reached. Graphics alone took about 22 to 26 ms
  in a normal scene.
- Code nobody has reached yet can still stop the game once. It is recorded for the next build.
- High settings: a distance-shadow effect is switched off so distant trees are not black.
  One spot checked.
- Online play shows a network error at start. Single player is unaffected.
- Steam Cloud: the comparison works (165 files found). Copying is not tested.
- Fights, long sessions, sound and Bluetooth controllers are not properly tested.
- A game update means translating and installing again.

## Game-specific notes

- Started with `-nocef`: the built-in browser holds more code than the game.
- The Discord SDK needs `avrt.dll` and `qwave.dll`, and ends the game after reaching its
  server. The app answers Discord's addresses as if offline.
- Developer commands (`SpawnMonster`, `BuildDebugBaseCamp`) are empty in the released game.
  Test worlds were made by changing a throwaway world's save with `aot/save/`.

## In this folder

- [`game.env`](game.env): what the build scripts read for this game (Steam id, program path,
  `-nocef`, the Windows libraries it needs by name, default settings). Palworld is the default:
  `bash aot/ios/game.sh` and `GAME=palworld bash aot/ios/game.sh` are the same.
- [`test.env`](test.env) and [`screen.py`](screen.py): the test world's name, and how the test
  robot tells the title screen, news, world list and world apart.
- `x64slots.json`: the fixed addresses of the game's own libraries, for one build of the game.

Still in shared code rather than here: the graphics choices in the app's menu
(`aot/menu/GameSettings.swift`), the touch controls (`aot/menu/Controls.swift`) and the
save tools (`aot/save/`).
