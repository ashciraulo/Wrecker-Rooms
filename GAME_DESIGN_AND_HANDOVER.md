# Wrecker Rooms — Game design and cloud handover

> **You can leave when the floor is clear.**

**Current task** — Build the first playable area, Receiving, in **Godot 4 and GDScript** in the Wrecker-Rooms-2 cloud checkout. Target Windows PC, single player, first-person 3D. Start implementing after reading this file. The full campaign is the design target for later milestones. This document contains ending spoilers.

**Working title** — Wrecker Rooms. The earlier design and browser experiment used *Time & Parts*. Both names refer to this project.

## Start here in the cloud

1. Check the current checkout, branch, repository instructions, existing files and uncommitted changes. Preserve work already present. At the original handover this repository contained no Godot project. If one now exists, extend it.
2. Check for Godot with `godot --version` or `godot4 --version`. If needed, install an official stable Godot 4 build and matching Windows export templates in the cloud environment. Record the exact version, binary path and reproducible setup in the README. Use the CLI directly. No Godot MCP server, running desktop editor or access to the owner's PC is required.
3. Create the actual Godot project, scenes, original procedural meshes, scripts, input map, sound cues, tests and export preset. Use the repository root for `project.godot` unless the existing structure dictates otherwise. Ignore `.godot/`, build outputs, credentials and local caches. Keep the source and export configuration reproducible.
4. Build the playable loop below. Work autonomously through implementation, tests and packaging. If engine downloads or graphics are unavailable, still write the Godot source and test harness, and report exactly what could not run. Do not substitute a web game.
5. Commit logical changes, preserve unrelated work and make the branch available through the connected repository. Report the branch, commit, build location, controls, checks run and limitations. Keep generated executables out of source history. No public release or asset purchases are requested.

### Receiving acceptance checklist

- [ ] A Windows player can start a shift, walk with WASD, look with the mouse, pause, resume and quit. The entry shutter locks and Relief explains the job through subtitles. Establish an ordinary working garage before introducing anything strange.
- [ ] Two accessible bays hold two successive lots of two hatchbacks. Each has 12 individually targetable parts, listed under **Assets** below. Support either bay first. Prevent interacting through the car or a wall. Highlight the target, action, progress and unmet dependency.
- [ ] Hold primary to work. Animate the spanner and synchronise the contact, release and impact sounds. Loose parts visibly separate and become physical pickups. E collects nearby parts or deposits the entire load at the yellow hopper. Start with three slots. Keep oversized parts manageable. Recover anything that falls out of bounds.
- [ ] Pay $10 per deposited part and a one-time $30 shell bonus when that car's final part is banked. Show the receipt, cash, cargo capacity, lot and remaining parts. Empty deposits and repeated interactions pay nothing. Four cars yield $600 gross.
- [ ] Make dual spanners available for $30 after the first three parts. Make a four-slot trolley available for $90. The roll-up door to Fleet Service costs $200 once all 48 parts have been banked. Both upgrades plus the door leave $280. Skipping upgrades leaves $400. Ending the prototype at the unlocked threshold is sufficient.
- [ ] After lot one, give Relief one scripted opportunity to accept more work in the player's name. Cue a fleeting, harmless silhouette near the exit. Preserve the signed second lot and stop after it. The later queue controls and ending are campaign work.
- [ ] Save and load the lot, stable car and part IDs, cargo, banked inventory, payouts, tool tier, trolley, unlocked door and one-shot events. Verify a mid-car reload and a reload during the change of lots. Include an explicit new-shift option.
- [ ] Run a clean import, a headless launch and automated gameplay tests. Capture actual rendered screenshots if possible. Export a Windows build and document how to play. Distinguish successful export from launching the executable on Windows.

### What the previous prototype established

A private browser experiment tested the idea with a simplified workshop, touch and keyboard controls, placeholder graphics, sound, a short Relief scene and two lots. No browser source or private links are needed here. Scripted simulations reached the door with and without upgrades. They did not validate Godot, physics, rendering, real controls, save reliability or enjoyment.

The experiment used 1.7 seconds per part, 0.85 with dual spanners, and a five-slot trolley. For this first Godot pass, try those short timings and the original design's four-slot trolley. Expose the values in data. Compare with the slower campaign model in section 04. Tune by feel before scaling. The six-to-eight-hour goal applies to the whole game.

### Suggested verification commands

Adapt the executable name, test script and preset to the actual project. Create the test runner and preset before relying on these commands.

```sh
godot --version
godot --headless --path . --import
godot --headless --path . --quit-after 120
godot --headless --path . --script res://tests/run.gd
mkdir -p build/windows
godot --headless --path . --export-release "Windows Desktop" build/windows/WreckerRooms.exe
```

Have the runner exit nonzero on failure. Cover prerequisites, tool timing, capacity overflow, duplicate deposits, shell bonuses, purchases with insufficient funds, both spending routes and save restoration. On a graphics-capable runner, check for unreachable parts, clipped models, poor sight lines, unreadable prompts and missing audio. Package the executable with any required PCK and runtime files.

## Creative direction

The player's brief is an original incremental horror game inspired by the satisfaction and unease of *Playrooms* and *Berry Bury Berry*. Start with a convincing workshop. Earn money by wrecking cars and hauling parts. Increase the number of cars, expand the tools and automate both kinds of labour as successive rooms become increasingly liminal. The rare monster sightings should frighten the player without routinely harming them.

The building locks around a worker who has just arrived for an ordinary shift. A friendly eldritch presence promises release after a finite list of tasks. Over time the player recognises the employer as the antagonist. The allegory concerns manipulative employers under late-stage capitalism. Let the player feel how a voluntary productivity improvement turns into tomorrow's minimum. The final act should reward understanding who has authority to accept work.

The six rooms, Relief's name and dialogue, exact prices, timings, endings, art counts and effort estimates below are design proposals. Preserve the core premise and use playtest evidence to refine them.

## 01 / Loop — Make the first wheel feel expensive

The ordinary workshop should be a place you would happily spend an hour. The horror begins when you realise someone has been studying which bits of your job you enjoy.

### The first ten minutes

Walk past your own faded red hatchback, hang up your keys and punch in. The roller door drops. A warm voice apologises for the lockdown and opens the tool cage remotely. A paper sign above the clock reads **Floor clear + intake closed = shift complete.**

Hold the mouse on a wheel. The spanner takes up slack, the tyre tips towards you and lands with a rubber bounce. Pick it up, pop off two more parts and empty your load into the yellow hopper. Three distinct impacts, three lines on the receipt. Your first $30 buys a second spanner. Try it on the opposite side immediately.

When you clear the first shell, the voice stops the press so you can retrieve a wedding ring from the footwell. It remembers the owner's name. Put the ring in lost property. This teaches the return chute that matters later.

**Controls.** WASD, mouse look, hold or toggle primary to strip, E to scoop nearby loose parts or interact, Q to drop, secondary to preview compatible parts, Tab for manifest and robot orders. A trolley follows invisibly with a visible load indicator. Deposit a whole load with one input. No balancing armfuls of physics objects.

**Work order.** Read the board, choose a bay, remove outer panels to expose valuable internals, bank parts, release the bare shell, then order another batch. A complete car pays a bonus. Keep the next batch behind a shutter until requested. Let players queue batches later and always give them a stop button.

**Variety.** Alternate standard lots with matched pairs, intact component orders and rush salvage where a bonus expires but base pay stays. Offer two out of three contracts. Reward smart routes, leave one always untimed. Every batch introduces a new decision, sound, story detail or shortcut. Cut batches that exist only to fill time.

## 02 / Shift — Six rooms inside one working day

The entity calls itself **Relief**. It can only keep the building open while somebody accepts work. Its body extends through the intercom, the punch clock and the dark space beyond the hopper. What looks like a supervisor on the floor is the small part of it that fits through a doorway.

### 01 · Receiving

**2 cars at once · 2 batches**

Sun through dusty skylights. Learn the wheel, boot, bonnet and hopper. Close intake to test the sign. Relief asks you to reopen for one stranded customer. The exit actually unlatches for a second.

> **Relief** — “I’ve sorted your clock-in. Take your time.”

### 02 · Fleet service

**4 × 3**

Four identical white fleet cars carry the same dent. Arrange a trolley route around two lifts. The break room window looks into itself. A signed receipt shows Relief accepted the next lot in your name.

> **Relief** — “I saw you were busy, so I said yes for us.”

### 03 · Returns

**6 × 3**

Rain falls against underground windows. Train a collection cart by placing two stops. Find the ring again, still warm, in another car. Send an old punch card up lost property and watch one name disappear from the active roster.

> **Relief** — “You’re the first person I’ve trusted with a key.”

### 04 · Productivity

**8 × 4**

Rows of lifts descend below an office carpet. Assign a stripping arm and listen as it repeats one of your earlier rhythms. The board quietly starts counting robot output as your minimum. A maintenance docket explains that orders carry the badge of whoever enabled the queue.

> **Relief** — “You managed that yesterday. Is something wrong today?”

### 05 · Staff parking

**10 × 4**

Your red hatchback appears in several stages of disassembly. Route carts around occupied spaces and use a robot to strip a car beyond the glass. Inside is a stack of badges with your photo. Relief has been renewing your shift for years. Recover the intake key from the last boot.

> **Relief** — “If you go, I’ll have to tell them you left me here.”

### 06 · Dispatch

**12 × 4**

Production lines converge beneath a ceiling of upside-down car parks. Build a route that clears both sides. Relief offers a promotion and starts another order whenever a shell leaves. The last lot has a finite manifest. Repeats are projections with no required quota. Use the intake key to revoke automatic acceptance.

> **Relief** — “I can’t be here on my own. Please clock in again.”

### The last job is switching things off

**Clock out.** Close intake, leave the robots running long enough to clear outstanding work, then return your badge through lost property. The building goes quiet one motor at a time. The clock stamps PAID IN FULL. Outside, your car is intact. The radio asks if you can cover Saturday. You can switch it off.

**Accept promotion.** Sign the permanent supervisor contract. The view cuts to a security monitor. A new worker arrives and your opening reassurance comes out of the speaker. Unlock endless mode with optional production targets. Both endings preserve a save before signing. A prompt confirms the choice.

All essential clues appear in mandatory interactions. If the player stalls, a returned docket highlights the three steps. Optional belongings reveal whose shifts they ended. No collectible gate.

## 03 / Economy — Let every upgrade change the job

| Tool | What changes | Target seconds per part¹ | Price |
| --- | --- | --- | --- |
| Spanner | One deliberate action with a strong release cue | 9 | Issued |
| Dual spanners | Alternate hands and chain across adjacent targets | 6 | $30 |
| Ratchet | Hold on a seam to follow a line of fasteners | 4 | $260 |
| Dual ratchets | Pair linked components on the same side | 3 | $950 |
| Rattle gun | Burst through a heavy assembly without stopping | 2 | $2,400 |
| Dual rattle guns | Sweep a cone across a complete exposed group | 1 | $5,500 |

¹ Effective tool time including transitions within a group. Prototype a much quicker first wheel. The model uses a representative loadout per room. Measure actual averages, especially after the early second spanner.

### Cash and access

Start with $10 per ordinary part and a $30 shell bonus. Four cars with 12 parts each yield $600. A second spanner, $90 trolley upgrade and $200 door release leave $280. A player who buys the ratchet too can still leave with $20. The first three parts always pay $30.

| Area | Base pay per part | Door to next area | Suggested equipment on sale |
| --- | --- | --- | --- |
| Receiving | $10 | $200 | Extra trolley slot $90 |
| Fleet service | $12 | $650 | Fifth slot $300, marked pickup zone $450 |
| Returns | $15 | $1,400 | Collector $900, sixth slot $500 |
| Productivity | $18 | $3,000 | Stripping arm $2,200, second cart $1,200 |
| Staff parking | $22 | $5,000 | Parallel arm $4,500, belt feed $3,000 |
| Dispatch | $25 | Exit free | Route synchroniser $4,000, optional finishes |

Pay to open each shutter after its manifest clears. Once the first batch pays out, reserve door money automatically from proceeds until funded. Show the reserve separately and let the player release it. Allow full resale at the terminal and optional single-car jobs if short. Story equipment is always loaned for its tutorial. Never take away a purchased upgrade or quietly increase a signed quota.

### Automation with a purpose

First expand capacity from three to six. A marked zone gathers loose items. A cart carries loads along selected stops. An arm strips eligible parts on a chosen lift. A belt handles the busiest route. Offer priorities such as nearest, high value or finish shell. Keep a manual fast lane for valuable orders. While machines work, the player can route, strip, investigate or head to the clock.

Show why a machine is idle and highlight its destination. Recover obstructed cargo to a marked tray. Make every job claim exclusive and pay once on deposit. If testing shows the player standing still for over 30 seconds waiting for machines, change the route, add a direct action or shorten the lot.

## 04 / Pacing — Can a shift last seven hours?

The original calculator uses the following baseline. Each row is an area average. Arm and cart coverage are the shares of work finished in parallel by machines.

| Area | Cars × lots | Parts per car | Tool seconds | Carry | Trip seconds | Arm | Cart | Other min | Total min |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Receiving | 2 × 2 | 12 | 9 | 3 | 26 | 0% | 0% | 10 | 26.5 |
| Fleet Service | 4 × 3 | 14 | 6 | 4 | 25 | 0% | 0% | 12 | 57.2 |
| Returns | 6 × 3 | 16 | 4 | 5 | 27 | 0% | 35% | 15 | 69.7 |
| Productivity | 8 × 4 | 18 | 3 | 6 | 30 | 20% | 60% | 16 | 81.3 |
| Staff Parking | 10 × 4 | 20 | 2 | 6 | 32 | 30% | 80% | 20 | 83.7 |
| Dispatch | 12 × 4 | 22 | 1 | 6 | 34 | 50% | 95% | 24 | 64.6 |

Across 154 cars, the model predicts **383 minutes (6 h 23 min)**. Halving tool times gives about 336 minutes. Removing all automation gives about 662 minutes. These are estimates, not playtest results. The biggest design risk is repetition. Use actual timings before committing to car counts.

```text
cars = simultaneous_cars * lots
strip_seconds = cars * parts * (tool_seconds + 3) * (1 - arm_fraction)
haul_seconds = cars * ceil(parts / capacity) * trip_seconds * (1 - cart_fraction)
area_minutes = (strip_seconds + haul_seconds) / 60 + other_minutes
```

Each part adds three seconds of positioning to tool time. Trips per car round up after dividing parts by capacity. Multiply both workloads by their remaining manual share and add other minutes once per room. This assumes concurrent robot work finishes on time. It excludes reloads and optional repeat lots.

**Validation.** Record active minutes, part counts, first purchase, travel, idle time, machine utilisation and exits per room in local test logs. Compare fast, exploratory and automation-heavy runs. Aim for a first-play median of 6–8 hours. If slow, remove repeated lots first. If short, add a distinct order or story interaction where players want more. A shorter strong game beats a padded shift.

## 05 / Horror — Make the player miss the noise

A cart’s reversing beep becomes familiar. One day it stops halfway along its route. Under the car opposite, two immaculate office shoes are facing you. When you stand up the aisle is empty. The cart resumes. No sting, no lost progress.

### Build a small library of rules

- **Ambient.** A clock ticks only when tools stop. An inspection mirror shows a lit office behind a blank wall. A third spanner answers the second. Start with 18 small variations, three per room.
- **Witnessed.** Author eight sightings and show roughly four to six per run. A figure bends under the door frame, a hand signs behind frosted glass, a row of overalls turns as one. Its limbs always disappear into the building. Never show a normal walking cycle.
- **Story.** One reliable set piece per room. In Staff Parking the player recognises their own keychain before the lights come on. In Dispatch the entire ceiling inhales when intake closes.
Trigger from progress and sight lines. Keep the first ten minutes ordinary. Start with a 20-minute minimum gap between optional sightings, vary eligibility and retire witnessed scenes. Skip an unseen scare gracefully. Suppress events during menus, tutorials and important speech. The presence never kills, erases earnings or jams a required route.

Give the break room a dependable safe interior. Include subtitles with speaker labels, directional cues for important sounds, separate voice and effects levels, reduced startles, flicker off by default, FOV, sensitivity, remapping, toggle interaction and camera shake off.

## 06 / Assets — Spend detail where the hands go

Use grounded, slightly stylised 3D. Oily surfaces, warm sodium lights, cream panels and safety yellow establish the real shop. Keep the yellow hopper readable as spaces stretch, window heights drift and the light turns clinical. Use Australian workshop language consistently. Keep all makes and badges fictional.

| Kit | First playable | Full target and sourcing |
| --- | --- | --- |
| Cars | One boxy hatch, 12 parts | Three original families including a ute and van. Two trims each, material swaps, 12–22 detachable groups. Build modularly in Blender. |
| Hands and tools | Glove rig, two spanners | Three tool meshes, mirrored pairs, shared poses, contact, release and idle clips. Prioritise close-up animation. |
| Building | One bay, shutter, hopper, desk | About 35 reusable wall, roof, floor, lift and tunnel pieces, 45 dressing props and six distinctive landmarks. Source generic clutter only after scale tests. |
| Machines | Trolley and shell press | Collector, stripping arm, belt, route markers and terminal. Give each a readable idle, working and blocked state. |
| Presence | Shoes and frosted silhouette | One partial rig with telescoping sleeves, eight staged poses, custom shadows and one ceiling effect. |
| Sound | Layered impacts, tools, door and PA | About 80 effects, six ambient beds, 45 short Relief lines and silence cues. Record original material or license commercial audio. Use captions and temporary voice first. |
| Interface | Receipt, bank, manifest | Diegetic time clock, upgrade catalogue, routing board, saves, settings, credits and ending cards. |

### The car is the main technical asset

The first hatch has four wheels, two doors, bonnet, tailgate, two bumpers, battery and engine assembly. Author sockets and pivots in metres. Hide the battery and engine behind the bonnet and require the battery before the engine. Model interior faces so exposed cavities look intentional. Use simple collision shapes and a reduced pickup proxy for large assemblies.

Keep source art outside the engine import tree. Export named GLB meshes, then attach behaviour in a separate Godot scene. Check every reimport for scale, pivots, missing sockets and dependency cycles. Prototype with boxes before buying anything. Avoid single-piece showroom cars unless a separation test succeeds.

Maintain a register of creator, source URL, receipt, licence text, permitted uses, required credit and modifications. Use owned or verified commercial-use material. Keep licensed source packs out of public repositories. Budget in AUD as proposed caps, with $0 for the prototype, up to $300 for selected props and sound after the slice, separate approval for acting, bespoke art or distribution. Labour is the main cost.

## 07 / Build — Cloud development and Windows validation

**Recommended stack.** Pin a stable Godot 4 release with matching Windows export templates, GDScript, Blender, Audacity and Git. Start with Forward+ and benchmark real hardware before committing to lighting. Use Blender to export [GLB via Godot’s recommended glTF workflow](https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html). Include [engine licence and attribution](https://godotengine.org/license/) in the release checklist.

**Cloud workflow.** Use the same pinned version for [headless checks and exports](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html). Keep builds tied to commits, cache imports and retain the last passing build. A hands-on playtest remains essential for sound, frame pacing, controls and scares. Cloud services are optional. No online runtime dependency.

### How the project fits together

| System | Responsibility and test |
| --- | --- |
| Car and part definitions | Stable IDs, prerequisites, value, work units and sockets. Validate each car can be dismantled completely. |
| Interaction and ledger | Attached → loose → claimed → carried → banked. One authoritative transaction pays each ID once. Race a robot and player for the same wheel. |
| Workshop director | Load one active room, store earlier rooms as compact state. Simulate unattended work by job progress. Test unloading mid-delivery. |
| Orders and story | Data files for manifests, unlocks, subtitles, flags and scare eligibility. Test skipped dialogue and both endings with no optional finds. |
| Save service | Versioned local slots, rotating backup, temporary write before replacement. Save at purchases, deposits, room changes and quit. Restore loose parts to trays and resume claims safely. |
| Performance | Sleep or pool settled parts, limit dynamic shadows and reflections, use predefined cart paths. Stress 12 cars, 264 parts and all machines. Target 60 fps at 1080p on the agreed test PC. |

Use local Git commits per feature and milestone tags. Keep bulky source art under versioned backup, using Git LFS if the chosen remote supports it. Test a clean checkout and a backup restore before expanding the asset library.

## 08 / Schedule — Earn the next milestone

Planning range for one experienced full-time generalist with AI assistance and selective asset reuse. These are person-weeks of effort. Actual calendar time depends on session availability, art quality and playtest turnaround. Re-estimate after the slice.

| Milestone | Weeks | Deliverable and decision |
| --- | --- | --- |
| 01 · Feel test | 1–2 | Windows build. One car, collection, second spanner, replacement car, basic save. Can a new player bank a part unaided and feel the difference? |
| 02 · Vertical slice | 3–5 | Polished 25–35 minutes. Four cars, one door, first impossible space, one sighting, cart preview. Test with five fresh players. Aim for four buying an upgrade without coaching and three wanting another lot. |
| 03 · Systems | 4–6 | All six tools, routing, robots, contracts, save recovery and balance logs. Simulate the final room early. Prove no duplicate pay, stranded parts or compulsory idle time. |
| 04 · Content | 8–12 | Finish the modular kit and six spaces, record temporary dialogue, stage sightings and both endings. Play through from a clean save every week once complete. |
| 05 · Balance | 3–5 | Run 8–12 blind full shifts across play styles. Compare time per area, fatigue, missed clues and whether people understand the final choice. Lock script before final voice work. |
| 06 · Release candidate | 3–5 | Optimisation, accessibility, mix, credits, controller pass if included, save migration, clean-machine tests and packaged build. Prepare store materials if releasing commercially. |

**Allow 22–35 person-weeks before contingency.** Allow roughly 27–42 with 20% reserve. Start with a 4–7 week commitment through the slice. Defer multiplayer, realistic mechanical simulation, procedural buildings, combat and offline earnings. If scope slips, cut cosmetic variants and optional orders before tool feel or the ending.

### First development session

1. Verify the local toolchain, check version control and export an empty Windows build.
1. Greybox a 12 × 18 metre workshop with two bays and one initial lift, a yellow hopper six metres away and a time clock beside the shutter.
1. Implement one wheel through every state, then duplicate the pattern across the hatchback. Add the first $30 purchase, repeatable orders and save recovery.
1. Compare a short release against a slower multi-beat action. Record the first ten minutes and measure time to first payout, missed targets and empty walking. Tune before adding the creature.
