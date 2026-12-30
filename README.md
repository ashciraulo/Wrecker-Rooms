# Eldritch Engine Co.

A standalone single-room branch for Godot 4.7.2. Open project.godot and press F5. The save profile is separate from the eight-area campaign on main.

The three lifts draw from eight batches of vehicles. A new lot changes incoming cars and leaves occupied bays intact. The shell counter is cumulative. Late special orders count deliveries from the start of their lot. Finish lot 17 to open the middle mouth. Walk into it and follow the tunnel. It leads back out of the same mouth into a clean workshop on day 1, with nothing carried over but `flags.loop`, a count of the times round. The credits and `BeyondTheTeeth` play over the walk. Once the player is clear, the mouth closes to a point and the middle lift brings up a car.

The tunnel (`scripts/world/throat.gd`) runs 54 m to a turn. There the player is rotated half a turn about the vertical, so they walk back up the way they came. Everything within 16 m of the turn is point-symmetric about it, so the picture doesn't change, and the workshop behind them is replaced in that same frame. Before the turn they can still walk back out. Older Workshop saves retain their progress and any Warp gofers become couriers with a free refit.

## Models and build

The game's art is made by scripts, so everything in assets/takeover can be rebuilt from the project root:

- `python3 art_src/growth.py`: the room's growths (`anatomy.glb`), about three minutes. `FITTINGS` in it lists what the player still has to reach, and the growths close in round each one. `GROWTH_CACHE` saves the volumes, so delete that file after changing a shape. One fused skin per takeover stage, cut into blocks. Tissue is a smooth-blended distance field (`art_src/flesh.py`), so bone, muscle and membrane flare into each other wherever they meet.
- `godot --headless res://tools/dump_cars.tscn -- out=/tmp/cars.json`, then `python3 art_src/car_growth.py /tmp/cars.json`: growths on every vehicle, in three thicknesses, cut by the part they grow on.
- `python3 art_src/throat.py`: the tunnel and the mouth that stands alone on the way out (`throat.glb`), and the path between them (`data/throat.json`). `python3 art_src/throat.py sight` checks how far past the turn a player can see.
- `python3 art_src/gullet.py`: the tall employee and their change into the Gullet, one model for each takeover stage (pass stage numbers to rebuild only those). They start charging at `OvertimeFigure.CHARGE_STAGE`.
- `python3 art_src/surfaces.py`: the tissue and grime textures.
- `blender -b --python art_src/sculpt.py` (Blender 4.3.2): hand tools and gloves.

The Python scripts need NumPy, SciPy, Pillow and meshoptimizer. The look ages with the takeover: `scripts/world/takeover.gd` sets one global shader value, `takeover`, from 0 (clean and simple) to 1 (filthy, detailed, gory), and the surface, glass, tool, flesh and screen shaders all read it. `tests/growth_review.tscn -- out=DIR stages=0,4,8 views=front,left,car` renders any stage from set views.

The original title and ending tracks are in `assets/score`. Rebuild with `python3 art_src/score.py` using NumPy, SciPy and FFmpeg.

Run `./package.sh` with Godot 4.7.2 Windows templates, zip and unzip installed. Set GODOT to the engine executable if needed. This branch runs the core, single-room progression, workshop horror and audio suites. The other area-specific scenes and tests belong to the original campaign and are inactive in this version. Run tests/workshop_review.tscn in a graphical session to capture four workshop stages in build/.

## Sound and the takeover

The radio's music plays at one level everywhere in the workshop, because it covers the noise of the growths. `scripts/audio/growth_sounds.gd` holds two loudness tables, one with music and one without, for takeover stages 0 to 8. Early growths are only heard when the music stops. From stage 5 they start to come through it. `scripts/world/growth_map.gd` reads the visible growth meshes to find which floor is covered, and `Sfx.footstep` mixes concrete with tacky or fleshy steps to match. In the tunnel the radio fades out and everything counts as flesh.

The songs change too. `tools/audio/age_music.py` renders four older versions of each hold song (worn, minor key, sticking, mostly humming), and `scripts/audio/radio.gd` picks one from the takeover stage. Run it again after changing a song.

To check the mix, run `godot --headless --audio-driver Dummy res://tests/growth_mix.tscn -- only=LAYER` for `growths`, `music`, `room` and `steps` (about 90 seconds each, and they can run together), then `python3 tools/audio/check_growth_mix.py`.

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

Run `tests/gullet_review.tscn -- stage=8` graphically for five views of the Gullet at a stage. Run `tests/playtest_review.tscn` with a disposable user directory to exercise the report UI and archive using simulated earnings. Run `tests/throat_review.tscn -- out=DIR` with `--fixed-fps 60` for the walk through the mouth, including the frame either side of the turn. The first two scenes write screenshots to `build/`.
