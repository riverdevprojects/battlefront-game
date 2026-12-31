# Battlefront Game (working title)

A first-person tactical shooter against droids. Slow and sneaky beats running in.
Three maps: the flooded temple, "Night Shift" (a ramen bar) and Tehran Rooftops. Pick one from the start menu, or press M in a solo game.

## Play it
1. Get Godot 4.8 (the standard version, free): https://godotengine.org/download
2. Clone this repo.
3. In Godot: Import, pick `project.godot`, then press the Play button (top right).
4. Click the game window to start. A mouse helps a lot.

## Multiplayer (same Wi-Fi)
1. One player: Multiplayer, Host a game. The lobby shows the address to share. If Windows or macOS asks, allow network access.
2. Everyone else: Multiplayer, type that address, Join.
3. The host picks Team Deathmatch (respawns, first to 30) or Elimination (one life per round, first to 5) and the map, then Start.

Co-op vs droids is the third mode: everyone is one squad. If you go down you are back in 10 seconds while a teammate still stands. Team modes have no droids. Everyone needs the same version of the game.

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
| V | lighter graphics if it stutters |
| H, Esc, Enter | help, menu, restart after a round |

## How it plays
- Thin walls take bullet holes you can see and shoot through. Brick only gives way to explosives.
- Droids hear footsteps, gunfire and bullet impacts, so you can lure them.
- An explosion covers quieter noises for about two seconds.
- When one spots you, others try to flank while it holds the angle. Hurt droids take cover.
- Long guns can't be raised against a wall. The sidearm can.

## Still to come
Better models and animation, more temple detail and a bigger map, then more levels (canyons and caves,
skyscraper, drainage swimming), ships, mounts, loot and orbital strikes, multiplayer.

## Development
    godot --headless --path . --import
    godot --headless --path . --fixed-fps 60 -s tests/smoke.gd
    godot --path . -s tests/shots.gd -- /tmp/shots

Textures and models in `assets/` are CC0 from Poly Haven, see `assets/CREDITS.md`.
The temple now uses scanned castle walls, cliffs, mountains and a real storm sky.
