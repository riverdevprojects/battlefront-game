# Battlefront Game (working title)

A first-person tactical shooter against droids. Slow and sneaky beats running in.
Three maps: the flooded temple, "Night Shift" (a ramen bar) and Tehran Rooftops. Pick one from the start menu, or press M in a solo game.

## Play it
1. Get Godot 4.8 (the standard version, free): https://godotengine.org/download
2. Clone this repo.
3. In Godot: Import, pick `project.godot`, then press the Play button (top right).
4. Click the game window to start, or press A on a controller. A mouse or a controller helps a lot.

## Multiplayer (same Wi-Fi)
1. One player: Multiplayer, Host a game. If Windows or macOS asks, allow network access.
2. Everyone else: Multiplayer, then click the room in the list. (If it doesn't appear, the host's lobby shows an address you can type instead.)
3. Pick a side with Join BLUE / Join ORANGE. The host picks the mode and map, can kick players (lobby or Esc menu), and starts.

| Mode | How it goes |
|---|---|
| Team vs Team | respawns, first team to 30 |
| 1v1 Duel | two players, one life a round, first to 5 |
| Elimination rounds | teams, one life a round, first to 5 |
| Team vs Bots | all players against up to 8 droids that come back; first to 25 |
| Co-op clear-out | one squad clears the whole map |

Everyone needs the same version of the game.

## Controls
| Key | Does |
|---|---|
| WASD, Shift, Ctrl (or C), Space | move, sprint (loud), crouch on/off (quiet), jump |
| Ctrl while sprinting, or in the air | slide (on landing) |
| Q / E | lean |
| Left / right click, R | fire, aim, reload |
| 1 2 3 4 (or Tab) | carbine, heavy rifle, sniper, sidearm |
| G | grenade |
| F, F again | stick a breach charge on a wall, blow it |
| M | next map (solo) |
| V | lighter graphics on/off (on by default, remembered) |
| H, Esc, Enter | help, menu, restart after a round |

### Controller
Plug in an Xbox, PlayStation or Switch Pro controller (USB or Bluetooth) at any time. It works
alongside the keyboard and mouse, and the on-screen prompts switch to whichever you last touched.
Names are Xbox / PlayStation.

| Button | Does |
|---|---|
| Left stick, L3 | move (push gently to walk slowly), sprint (click; stays on while you push forward) |
| Right stick | look |
| RT / R2, LT / L2 | fire, aim |
| A / Cross, B / Circle | jump, crouch on/off (while sprinting: slide) |
| X / Square | reload |
| Y / Triangle | next weapon (carbine, heavy rifle, sniper, sidearm) |
| D-pad up | sidearm; again goes back to the long gun |
| D-pad left / right | lean |
| RB / R1 | grenade |
| LB / L1, LB again | stick a breach charge on a wall, blow it |
| Start / Options | menu. Next map and lighter graphics are in there |
| Back / Share | help card |

In menus: d-pad or left stick moves, A confirms, B goes back (in the pause menu, B again resumes).
Any button starts from the briefing. Typing a name or an address still needs a keyboard.
Look speed, aiming speed, invert and stick dead zone are under Sensitivity, Controller, and
are saved with your other settings. There is no aim assist. On a Switch Pro pad the list goes by
position: "A" is the bottom button (labelled B), "Y" the top one (labelled X).

## How it plays
- Thin walls take bullet holes you can see and shoot through. Brick only gives way to explosives.
- Aim at a wall up close: if it can be breached, the screen says so. F sticks a charge, F again blows it. In Tehran the courtyard and yard walls come down.
- Droids hear footsteps, gunfire and bullet impacts, so you can lure them.
- An explosion covers quieter noises for about two seconds.
- When one spots you, others try to flank while it holds the angle. Hurt droids take cover.
- In Tehran Rooftops, rooftop snipers share sightings with rushing light rifle droids. Heavy rifle droids hold back while their bomber partners lob grenades at your last seen spot. These pairs appear in solo, co-op, and Team vs Bots. The temple and ramen bar still use standard droids.
- You can tell the specialists apart by shape: the sniper is tall and thin with a long neck, the heavy is broad and armoured, the light rifle droid is a lean, bare frame, and the bomber is squat with canisters on its back and hips.
- Long guns can't be raised against a wall. The sidearm can.

## Still to come
Better models and animation, more temple detail and a bigger map, then more levels (canyons and caves,
skyscraper, drainage swimming), ships, mounts, loot and orbital strikes.

## Development
    godot --headless --path . --import
    godot --headless --path . --fixed-fps 60 -s tests/smoke.gd
    godot --headless --path . --fixed-fps 60 -s tests/droid_roles.gd
    godot --headless --path . --fixed-fps 60 -s tests/bug_hunt.gd
    godot --headless --path . --fixed-fps 60 -s tests/gamepad.gd
    godot --path . -s tests/pad_shots.gd -- /tmp/pad   # menu focus, sensitivity, briefing, pause with a pad
    godot --path . -s tests/shots.gd -- /tmp/shots
    godot --path . -s tests/role_lineup.gd -- /tmp/lineup.png   # specialist line-up: also -side, -back, -silhouette, -bare

Textures and models in `assets/` are CC0 from Poly Haven, see `assets/CREDITS.md`.
The temple now uses scanned castle walls, cliffs, mountains and a real storm sky.
