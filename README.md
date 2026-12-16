# Wrecker Rooms

First-person incremental horror. Strip cars for parts in a workshop that slowly stops being a workshop, while a friendly voice on the PA keeps moving the finish line.

**Status:** Gate 1 prototype of area 1, the Workshop, with its first art pass. Placeholder sounds, text-only Prop. The question this build answers: is pulling bolts off cars satisfying for 15 minutes?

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
| Switch tool | 1-3 or mouse wheel | D-pad left/right |
| Menu | Esc | Start |

## What's in the prototype

- **Wrecking:** look at a bolt and hold the button; progress is kept if you let go. Parts come off in order (bonnet before battery, bumper and bonnet before radiator, door before seat). Each car has 18 parts and 61 bolts.
- **Carrying:** two hands. A light part takes one hand, a wheel or door takes both. Engines need the engine hoist and slow you right down.
- **The Chute:** feed it from your hands or throw parts in. Hold E on a stripped shell to send it to the crusher, and a new car rises out of the floor.
- **Shop:** dual spanners ($120), engine hoist ($250), ratchet ($450), then the sack trolley (carry four), Gofers (up to three) and Gofer motors (+30% speed a level). Items appear as quotas unlock them; repeatable upgrades get pricier each level.
- **Gofers:** little robots that ferry loose parts (not engines) to the Chute along the aisle.
- **Prop and quotas:** five quota sets on the board, with Prop's text lines on the PA. Finishing them ends the Workshop.
- **Saving:** punch the time clock, or it autosaves every 2 minutes. *Esc → New game* wipes the save.
- **Look:** low-poly, after Mouthwashing. 854x480 render scaled up, 64-128 px nearest-filtered textures, PS1 vertex wobble (toggle in the Esc menu), warm fluorescent grade with greenish shadows, film grain, banding with ordered dither, and fog. Cars have glass, lights, plates, steel wheels and engine details; the room has block walls, roof trusses, roller doors, benches, posters and a flickering tube.

## Project layout

```
data/            Game content: cars, tools, upgrades (.tres), quotas and Prop's lines (.json)
scenes/main.tscn The Workshop
scripts/autoload GameState (cash, tools, quotas, saving), Prop (PA subtitles), Sfx (generated sounds)
scripts/world    Workshop, Car, Part, Bolt, Chute, props
scripts/player   First-person controller, unbolting and carrying
scripts/ui       HUD, shop, pause menu
scripts/visual   Art kit (materials, mesh helpers) and car/part looks
assets/textures  Generated textures (tools/make_textures.py)
shaders/         Surface shader (ps1_surface) and retro post-process
tests/           Headless test runner
tools/           Pacing simulator
```

Balancing lives in `data/`: part values and bolt positions in `data/cars/hatchback.tres`, tool speeds and prices in `data/tools/`, quota targets in `data/quotas/workshop.json`, and Prop's lines in `data/dialogue/prop_workshop.json`.

## Checks

```sh
godot --headless --import                       # first run only
godot --headless res://tests/run_tests.tscn     # 150 checks, exits 1 on failure
godot --headless -s res://tools/pacing_sim.gd   # time to each purchase and quota
python3 tools/make_textures.py                  # regenerate assets/textures (all made in code)
xvfb-run godot --rendering-driver opengl3 --audio-driver Dummy res://tools/capture_shots.tscn -- out=/tmp/shots   # art review screenshots
```

Texture imports keep `fix_alpha_border=false`: the alpha channel of tintable textures marks where the tint applies (alpha 0 = rust, chips, bare metal), and Godot's alpha-border fix would overwrite those colours.

Current pacing (simulated average player): dual spanners at 4 min, hoist at 10, ratchet at 19, trolley at 26, first Gofer at 36, all five quota sets done at about 66 min after 27 cars. The plan's target for the Workshop is 50 to 70 minutes.
