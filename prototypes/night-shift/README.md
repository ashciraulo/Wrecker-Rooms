# Wrecker Rooms / Night Shift

First-person industrial horror in Godot 4.7.2. The starting Workshop has the only Chute. Six doors lead to the Back Lot, Wash Bay, Undercroft, Records, Departures and Assembly. Each has a direct return. See [PLAY.txt](PLAY.txt) for controls and a quick tour.

This edition adapts the supplied five-area Wrecker-Rooms-main project. It retains its car models, worn materials, low-resolution renderer, audio, rules and narrative systems. The earlier Receiving build remains a separate Godot project in [prototypes/receiving](prototypes/receiving). Night Shift uses its own user data folder and does not migrate older saves.

## Build and test

Use the standard Godot 4.7.2 editor with matching Windows export templates. On Linux, install Git, zip and unzip. Run from the repository root.

```sh
godot --headless --import
godot --headless tests/run.tscn
godot -- --tour
GODOT=godot ./package.sh
```

The script imports, smoke-tests, runs the integration checks and creates build/WreckerRooms-Windows-x64.zip. The Windows executable needs its neighbouring PCK. To reproduce the review images with a display available, create build/ and run `godot --audio-driver Dummy tests/capture.tscn`.

## Campaign tuning

Each area has five quota sets in data/quotas. Catalogue access follows completed sets. One Workshop Chute handles physical sales and relay transfers. Each detached part records its source for regional credit. Clocking out saves the world, including loose cargo and partially turned bolts. Hold Tab to check accumulated on-shift time by location. Travel through the Workshop counts toward Workshop time.

Run `python3 tests/pacing.py` for a rough planning estimate. It combines part values, bolt counts, tool speeds and final quotas with assumed purchasing order, hauling, aim time and overlapping arm work. The second column of times adds 25% to manual and exploration time. It assumes complete salvage and excludes failed shifts, optional endings, extensive exploration and shopping detours. It does not model a full playthrough or prove a completion time. Compare real runs using the floor register, especially around the first Gofers and freight warp.

## Prototype limits

All rooms stay loaded so crews can work offscreen. Gofers follow fixed aisles without collision bodies and can clip obstacles. The two new rooms share the same vehicle families and counter system. The integration tests accelerate bot routes and supply funds and milestones to exercise unlocks. Native Windows performance and a full playthrough still need testing.
