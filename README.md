# Rewind Parasite — prototype

2D puzzle-action prototype in Godot 4.7.2. One room, two host types (Guard, Archer),
possession, rewind and paradox. Built as an Android APK by GitHub Actions on every push.

## Mechanics in this prototype
- **Possess** (POSSESS button / Space): leap into the nearest host within 110 px.
  Outside a host the parasite dies in 3 seconds.
- **Rewind** (hold REWIND / R): the possessed host retraces up to 5 s of its own
  position and health; the rest of the world keeps running. Rewind energy refills only
  when you switch to a new host.
- **Paradox**: if the rewinding host lands on another host or an arrow, both are destroyed.
- **Residue**: an abandoned host goes back to its AI and remembers where it last saw you.
- **Door**: only a possessed Guard can open it. Reach the green exit zone to clear the room.
- Arrows fired by the Archer keep flying while the Archer rewinds.

## Files
- `scripts/game.gd` — fixed 60 Hz simulation, per-host history buffers, drawing, touch UI
- `data/level_1.json` — data-driven room, door, exit and host definitions
- `scenes/Main.tscn` — main scene
- `.github/workflows/android.yml` — Godot 4.7.2 Android debug APK build

## Controls
Touch: drag anywhere to move, POSSESS / REWIND buttons, RESTART top-right.
Keyboard: WASD / arrows, Space = possess, R = rewind, Enter = restart.
