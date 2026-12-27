# Eldritch Engine Co.

A standalone single-room branch for Godot 4.7.2. Open project.godot and press F5. The save profile is separate from the eight-area campaign on main.

The three lifts draw from eight batches of vehicles. A new lot changes incoming cars and leaves occupied bays intact. The shell counter is cumulative. Late special orders count deliveries from the start of their lot. Finish lot 17 to open the middle mouth. Walk into it to end the run. The credits return to the title. Older Workshop saves retain their progress and any Warp gofers become couriers with a free refit.

## Models and build

The five original GLB models in assets/takeover are ready to import. Run `blender -b --python art_src/sculpt.py` from the project root to rebuild them in Blender 4.3.2. The anatomical meshes are grouped by wave and material. The game applies wet tissue, contraction, surface wear and tool finishes in scripts/visual.

The original title and ending tracks are in `assets/score`. Rebuild with `python3 art_src/score.py` using NumPy, SciPy and FFmpeg.

Run `./package.sh` with Godot 4.7.2 Windows templates, zip and unzip installed. Set GODOT to the engine executable if needed. This branch runs the core, single-room progression, workshop horror and audio suites. The other area-specific scenes and tests belong to the original campaign and are inactive in this version. Run tests/workshop_review.tscn in a graphical session to capture four workshop stages in build/.

### Controls

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move / look | WASD / mouse | Left stick / right stick |
| Run | Shift | Left stick click |
| Unbolt (hold) | Left mouse | Right trigger |
| Pick up, use, feed the Chute | E | X |
| Drop / throw | Q / right mouse | B / right bumper |
| Switch tool | 1-6 or mouse wheel | D-pad left/right |
| Powerups | R / T | Y / left bumper |
| Fullscreen | F11 | |
| Menu | Esc | Start |
| Field report / save report | F9 | |
| Export playtest ZIP | F10 | |

## Local playtests

F9 freezes the current frame before displaying the report panel. Attach a screenshot, a note or both. F9 or Ctrl+Enter saves and returns to play. Esc discards the draft. F10 saves an open report and reveals the current ZIP. The game refreshes the same ZIP on normal exit. Attach that ZIP directly for review. No network service is involved.

Each launch with gameplay or reports creates a dated session under `user://playtests`. On Windows the location is `%APPDATA%\Godot\app_userdata\Wrecker Rooms - The Workshop\playtests`. After a crash, share the matching raw folder if the ZIP is missing or stale.

- `reports.md` links each saved note to its optional PNG. Report IDs also appear in the event stream with player position, aim, remaining parts, goals and gofer states.
- `earnings.csv` records cumulative shift income and gross per minute at 30-second intervals, export and shift end. Failed shifts retain gross figures for analysis. Balance reflects spending. Parts and shells are running totals.
- `events.jsonl` tracks shift boundaries, income, purchases, refits, equipment, deliveries, detached parts, crushed shells, milestones, scares and reports. Sum only income events for revenue. Deposit and crush events describe the source of the same money. Times are unpaused workshop seconds and cumulative seconds on shift.

Rebuild the Gullet alone with `blender -b --python-exit-code 1 --python art_src/sculpt.py -- --gullet-only`. The finishing pass in `art_src/gullet.py` remeshes the skin, paints bone weights and stores bind-space positions in both UV sets. Run `tests/gullet_review.tscn` graphically for four views. Run `tests/playtest_review.tscn` with a disposable user directory to exercise the report UI and archive using simulated earnings. Both review scenes write screenshots to `build/`.
