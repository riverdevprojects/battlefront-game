# Battlefront Game (working title)

A first-person tactical shooter against droids. Slow and sneaky beats running in.
This is the first playable slice: one level, "Night Shift", a ramen bar held by six droids.

## Play it
1. Get Godot 4.8 (the standard version, free): https://godotengine.org/download
2. Clone this repo.
3. In Godot: Import, pick `project.godot`, then press the Play button (top right).
4. Click the game window to start. A mouse helps a lot.

## Controls
| Key | Does |
|---|---|
| WASD, Shift, Ctrl (or C), Space | move, sprint (loud), crouch (quiet), jump |
| Ctrl while sprinting, or in the air | slide (on landing) |
| Q / E | lean |
| Left / right click, R | fire, aim, reload |
| 1 2 3 4 (or Tab) | carbine, heavy rifle, sniper, sidearm |
| G | grenade |
| F, F again | stick a breach charge on a wall, blow it |
| V | lighter graphics if it stutters |
| H, Esc, Enter | help, pause, restart after a round |

## In this slice
- Thin walls take bullet holes you can see and shoot through. Brick only gives way to explosives.
- Droids hear footsteps, gunfire and bullet impacts, so you can lure them.
- An explosion covers quieter noises for about two seconds.
- When one spots you, others try to flank while it holds the angle. Hurt droids take cover.
- Long guns can't be raised against a wall. The sidearm can.

## Still to come
Better models and animation, more levels (flooding temple, canyons and caves, skyscraper,
drainage swimming), ships, mounts, loot and orbital strikes, multiplayer.

## Development
    godot --headless --path . --import
    godot --headless --path . --fixed-fps 60 -s tests/smoke.gd
    godot --path . -s tests/shots.gd -- /tmp/shots
