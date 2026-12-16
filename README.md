# Wrecker Rooms

First-person incremental horror. Strip cars for parts in a workshop that slowly stops being a workshop, while a friendly voice on the PA keeps moving the finish line.

**Status:** Gate 1 prototype of area 1, the Workshop, with its first art pass, plus a first pass of area 2, the Back Lot. Sounds are free CC0 recordings (render_audio.py can still rebuild the all-synthetic set), text-only Prop with a murmur on the PA. The question this build answers: is pulling bolts off cars satisfying for 15 minutes?

![The Workshop prototype](docs/workshop-prototype.png)

## Play it

- **Windows build:** every push builds `WreckerRooms.exe` in GitHub Actions. Open the run under the *Actions* tab and download the `WreckerRooms-windows-…` artifact.
- **From the editor:** install [Godot 4.8](https://godotengine.org/download), open `project.godot`, press F5.

### Controls

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move / look | WASD / mouse | Left stick / right stick |
| Run | Shift | Left stick click |
| Unbolt (hold) | Left mouse | Right trigger |
| Pick up, use, feed the Chute | E | X |
| Drop / throw | Q / right mouse | B / right bumper |
| Switch tool | 1-4 or mouse wheel | D-pad left/right |
| Powerups | R / T | Y / left bumper |
| Fullscreen | F11 | |
| Menu | Esc | Start |

## What's in the prototype

- **Wrecking:** look at a bolt and hold the button; progress is kept if you let go. Parts come off in order (bonnet before battery, bumper and bonnet before radiator, door before seat). Each car has 18 parts and 59 bolts.
- **Carrying:** two hands. A light part takes one hand, a wheel or door takes both. Engines need the engine hoist and slow you right down.
- **The Chute:** feed it from your hands or throw parts in. Hold E on a stripped shell to send it to the crusher, and a new car rises out of the floor.
- **Shop:** dual spanners ($120), engine hoist ($250), ratchet ($450), then the sack trolley (carry four), Gofers (up to three) and Gofer motors (+30% speed a level). Items appear as quotas unlock them; repeatable upgrades get pricier each level.
- **Gofers:** little robots that ferry loose parts (not engines) to the Chute along the aisle.
- **Prop and quotas:** five quota sets on the board, with Prop's text lines on the PA. Finishing them puts the Back Lot key in the catalogue.
- **Shifts:** each day is one shift. Clock in at the time clock, work until the timer runs out, then get back and clock out. Shifts start at 4 minutes, and *Longer shifts* adds a minute a level. The catalogue is only open between shifts. The game saves at clock-in and clock-out, so quitting mid-shift loses that shift.
- **Powerups:** once per shift. Coffee (R) speeds up unbolting, and Gofer overdrive (T) speeds up Gofers. You can upgrade each one's duration and strength.
- **Failure hook:** `GameState.fail_shift(reason)` ends the shift and reloads the end-of-previous-shift save with one more day on the counter (see the Shifts section of `game_state.gd`).
- **Horror and failure:** failing a shift throws away everything since the last clock-out and costs a day. Two things fail a shift in the Workshop. One is staying past the bell: the lights die one by one, furthest from the time clock first, and after 30 seconds the Overtime walks in and comes for you. The other is the house rule, from day 2: *keep the radio on*. When it cuts out you have 30 seconds to switch it back on. A scare director also spaces out ten small scares that build up by day (radio skips, a horn from a car with no battery, footsteps behind you, someone at a high window...). Code in `scripts/horror/`, tests in `tests/run_horror_tests.tscn`, screenshots with `tools/capture_horror.tscn`.
- **Look:** low-poly, after Mouthwashing. 854x480 render scaled up, 64-128 px nearest-filtered textures, PS1 vertex wobble (toggle in the Esc menu), warm fluorescent grade with greenish shadows, film grain, banding with ordered dither, and fog. Cars have glass, lights, plates, steel wheels and engine details; the room has block walls, roof trusses, roller doors, benches, posters and a flickering tube.

## The Back Lot (area 2)

- **Getting there:** after the Workshop's fifth quota set, the *Back Lot key* ($1,200) appears in the catalogue. Buying it slides the parts shelf on the left wall aside to show a steel door. The door leads into the site office of an outdoor scrapyard; a door in the office leads back.
- **The yard:** flat white sky, no sun, fog that swallows everything past about 40 m, floodlights left on in daylight. Eight bays in two rows round a hub with the yard Chute, its own quota board and a tower crane. The office has a second catalogue terminal. The Workshop's time clock is still the only one, so clocking out means walking back through.
- **Cars:** saloons ($864) and utes ($1,210), built from parameters by `tools/make_cars.gd`. New parts: the catalytic converter (the most valuable small part, under the bonnet), the alternator, the ute's bull bar, tailgate and tray toolbox, and a rear seat. When a shell is crushed, the crane swings round and lowers a new car into the bay out of the fog.
- **The fence lane:** one container in the north wall is missing. The gap opens onto a lane between the containers and an outer fence. Walk along it far enough in either direction and you are back at the same gap (the lane repeats every 18 m and the player is moved 108 m when the gap is well out of sight). Prop notices.
- **Shop:** dual ratchets ($3,200), Yard Gofers (up to four, a separate crew that only works the yard), the flatbed cart (carry six) and crane priority (halves the wait for a new car, two levels).
- **Quotas:** five more sets, with moving goalposts: some targets jump the first time you reach them ("Stretch targets"), and Prop has a line ready each time.
- **The yard's rule: when the siren sounds, get under a roof.** Once or twice a shift (after you've been out in the yard for a bit, and never in the first minute) the siren on the office roof wails and the crane lowers an electromagnet. After 20 seconds (30 the first time) it sweeps a full circle, riding out to your distance from the mast. Anyone in the open when it passes over is lifted off their feet and the shift is lost. Safe spots: the site office, the lean-to on the west fence, the crane's generator shed, under the container canopy, or back in the Workshop. A yard-rules sign is by the office door. Code: `scripts/horror/siren_rule.gd` (an `AreaRule`), shelters in group `shelters`, `BackLot.is_sheltered(pos)`.
- **Horror in the yard:** `scripts/horror/back_lot_horror.gd` shares the Workshop's director, blackout and Overtime. If the shift runs out while you're in the yard, the Overtime comes out of the fog there, the floodlights die and the white sky goes dark; the walk back to the Workshop's clock is the whole point. Yard scares: the first Auditor glimpse between the far stacks (gone when you look at it or walk towards it), the crane turning by itself, a horn from a wreck past the fence, floodlights stuttering, footsteps keeping pace on the other side of the containers in the fence lane. The Workshop's own scares and its radio rule wait while you're out here.

## Project layout

```
data/            Game content: cars, tools, upgrades (.tres), quotas and Prop's lines (.json)
scenes/main.tscn The Workshop (it builds the Back Lot as a child, far off at x = -300)
scripts/autoload GameState (cash, tools, quotas, saving), Prop (PA subtitles), Sfx (audio buses, sound lookup, volumes)
scripts/audio    Workshop ambience, the bench radio, Prop's PA voice
assets/audio     Rendered sounds (sfx, amb, music, voice) and manifest.json
tools/audio      render_audio.py: makes every sound in assets/audio from code; source_audio.py: swaps in free recordings
scripts/world    Workshop, Back Lot, Car, Part, Bolt, Chute, props
scripts/player   First-person controller, unbolting and carrying
scripts/ui       HUD, shop, pause menu
scripts/visual   Art kit (materials, mesh helpers) and car/part looks
assets/textures  Generated textures (tools/make_textures.py, tools/make_yard_textures.py)
shaders/         Surface shader (ps1_surface) and retro post-process
tests/           Headless test runner
tools/           Pacing simulator, car body generator (make_cars.gd)
```

Balancing lives in `data/`: part values and bolt positions in `data/cars/hatchback.tres` (and in `tools/make_cars.gd` for the saloon and ute; re-run it after changing them), tool speeds and prices in `data/tools/`, quota targets in `data/quotas/workshop.json` and `back_lot.json`, and Prop's lines in `data/dialogue/prop_workshop.json` and `prop_back_lot.json`.

## Checks

```sh
godot --headless --import                       # first run only
godot --headless res://tests/run_tests.tscn     # 216 checks, exits 1 on failure
godot --headless res://tests/run_back_lot_tests.tscn  # Back Lot: cars, every bolt reachable, unlock, crane, loop, Gofers, saves
godot --headless -s res://tools/pacing_sim.gd   # time to each purchase and quota
godot --headless -s res://tools/make_cars.gd    # rebuild data/cars/saloon.tres and ute.tres
python3 tools/make_textures.py                  # regenerate assets/textures (all made in code)
xvfb-run godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_shots.tscn -- out=/tmp/shots   # art review screenshots (add area=back_lot for the yard)
```

Texture imports keep `fix_alpha_border=false`: the alpha channel of tintable textures marks where the tint applies (alpha 0 = rust, chips, bare metal), and Godot's alpha-border fix would overwrite those colours.

Current pacing (simulated average player, 4-minute shifts): dual spanners at 4 min, hoist at 13, ratchet at 22, trolley at 35, first Gofer at 44, all five quota sets done at about 66 min, on day 16 after 24 cars. The plan's target for the Workshop is 50 to 70 minutes. The Back Lot follows: key bought about 9 minutes after the Workshop's last set, then its five sets take about 80 more minutes (about 89 min for the area, 40 yard cars), against the plan's 70 to 90. Its last set is the slowest stretch, about 20 minutes with no new purchase.

## Audio

Every sound is generated by `tools/audio/render_audio.py` (needs `numpy`, `scipy` and `ffmpeg`) and saved to `assets/audio/`. Run `python3 tools/audio/render_audio.py crush` to re-render only sounds whose names contain "crush". `assets/audio/manifest.json` lists each sound's variants; the game picks one at random and never repeats the last. To use a recording instead, overwrite the file with the same name.

**Sourced build:** `python3 tools/audio/source_audio.py` (run after `render_audio.py`) downloads CC0 recordings from Freesound and OpenGameArt, trims or slices them, levels each one to the loudness of the rendered sound it replaces, and rewrites the manifest and the sourced-sounds list in `CREDITS.md`. Its `SPEC` table says which recording, and which part of it, each sound uses. Downloads are cached in `tools/audio/.source_cache/`. Prop's PA murmur stays rendered.

- **Buses:** SFX (room reverb), Ambience, Music (the radio's cheap speaker), Voice (Prop's PA horn), UI. Music and Ambience duck while Prop talks. Volumes are in the pause menu and saved to `user://audio.cfg`.
- **The Workshop:** room tone, a buzz at every ceiling light, wind on the roller doors, distant knocks and creaks every 16 to 42 seconds, and a radio playing hold music with the odd skip.
- **Prop:** each subtitle line gets a murmur over the PA until real lines are recorded. Recorded lines load automatically from `assets/audio/voice/lines/<event>_<n>.ogg`, where `<event>` is the key in `data/dialogue/*.json` and `<n>` counts from 1 (so `intro_1.ogg` is the first intro line).
- **Hooks for scares:** `Sfx.tension` (0 to 1) fades in a low drone, and the radio's `warp` (0 to 1) slows and detunes it.
