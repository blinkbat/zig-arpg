# Build and verify

Run the Windows commands from the checkout root.

## Rules

- Keep `.\watch.cmd` running in a separate terminal while editing. It type-checks the game and tests on save. Restart it after adding, moving or removing maps. If the watcher reports a missing method that `.\check.cmd` accepts, restart the watcher to clear stale incremental results.
- After the last code or map edit, check, test and install to the default `zig-out`, so `run.cmd` starts without compiling. If the open game locks the install, tell David. The compiled build stays cached.

  ```powershell
  .\check.cmd
  .\build.cmd verify -Doptimize=ReleaseFast --summary all
  ```

- **On David's active desktop, run [CPU-only checks](../AGENTS.md#build-and-verify).** Wait for an explicit GPU request before `shot.cmd`, `bench.cmd` or hidden raylib modes. Even hidden windows can activate the NVIDIA overlay. Leave interactive play to the owner.
- Keep [test maps](MAP_EDITOR.md#saving-and-loading) in `worlds/test/` with a `test_` prefix.
- Create an `Editor` or editor `Session` through its `init`. Debug builds store a copy of a large struct's defaults for every literal, and the Windows loader refuses a test binary over 2 GB.
- `Game` owns state changes. [Targeting](../src/targeting.zig) and [Interaction](../src/interaction.zig) read borrowed data and return results for the game tick to apply.
- Seed new simulation randomness in `replay.seedGame` so all replays use it.
- If a type outgrows its storage budget, look for duplicate buffers and copies before raising the limit.
- Keep each commit to one independently testable change, with broad formatting separate from behavior.
- CI runs `zig fmt --check build.zig build.zig.zon src` with Zig 0.14.1. Locally, use `..\.zigtoolchain\zig-x86_64-windows-0.14.1\zig.exe`.

The standalone `check` command runs semantic analysis without emitting binaries. `verify` compiles the game and test runner in parallel, runs the tests and installs the game. Adding `check` to the same invocation would repeat semantic analysis for both targets.

For a focused Debug test, quote the entire filter.

```powershell
.\test.cmd "-Dtest-filter=Toad tracks a crossing hero" --summary all
```

When `run.cmd` exits with an error, it prints the game's output and keeps the launch log in the Windows temp folder. After a clean exit it installs a fresh build in the background at low priority, so maps, Looks and code saved during play are compiled before the next launch. Only this checkout script does so, never the game itself. [Build targets](../build.zig) · [Windows CI](../.github/workflows/check.yml)

### Local cache

Run `python -B tools/build_cache.py` to measure old Windows builds in `.zig-cache/o`. When builds and tests are idle, append `--prune` to remove only hashed directories containing Windows game or test binaries, objects and symbols older than 48 hours. It skips links, mixed contents, watcher caches and installed builds. Pruning also clears the build records for the game and tests, so the next build recompiles them. Run the tooling tests with `python -B -m unittest discover -s tools`.

### Rendering dependencies

Gameplay and rendering share [placement transforms](../src/placing.zig), [camera and lamp culling](../src/scene_view.zig) and [surface tags](../src/surface_tags.zig). [Wardrobe](../src/wardrobe.zig) defines Looks. [Material textures](../src/material_texture.zig) pack them for the shader. [Plant motion](../src/foliage.zig) supplies the wind and bend equations, while [footprints](../src/foliage_tracks.zig) gather visible actors. [Effect layers](../src/effect_layer.zig) and [swipe trails](../src/swipe_trail.zig) feed the [effects pass](../src/effects_art.zig).

## Game captures and timing

- Use one mode per run. Pass game arguments after `--` with `run.cmd` or `build.cmd run`. `shot.cmd` and `bench.cmd` supply their own. `--map` works in normal play and with `--bench` only. [Argument handling](../src/main.zig)
- Use `play_view.cameraFor` and stage the hero for scale, as in [`captureMotherLantern`](../src/shot_bosses.zig). [Fixtures](../src/shot.zig)
- [`shot_scene.capture`](../src/shot_scene.zig) starts each screenshot with settled HUD indicators and computes sight from the selected trunk recipes. To check a fade, draw consecutive frames of the same scene.
- **Software captures.** Put [Mesa's](https://github.com/pal1000/mesa-dist-win/) `opengl32.dll` and `libgallium_wgl.dll` beside a temporary executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for that process. Use a separate Windows desktop without switching to it. Verify `llvmpipe` in the renderer log. Wait for `--shot` to exit, since it also checks fixture setup beyond unit coverage.
- Software timings measure rasterization. Benchmark on the GPU.

| Command | Coverage |
| --- | --- |
| `.\shot.cmd` | Game, model and editor captures in `shots/`. |
| `.\run.cmd -- --shot-wide` | Captures the middle, far out, the return, the rim and the editor in `shots/wide/`. Uses the start map at its original size, then each [probe size](../src/large_worlds.zig) larger than both dimensions. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --check-render` | [Rendered pixel checks](#render-checks-in-ci) without the full suite. |
| `.\run.cmd -- --shot-ui` | Boss bars, combat effects, equipment, menus, crystal, warp, tip, dialogue and map editor fixtures. Use this mode for the `sounds-*.png` captures, the Portraits tabs and the figure, mood and filter sheets. |
| `.\run.cmd -- --film` | [Fungal Warden stills](#clips), or one clip with `--clip`. |
| `.\run.cmd -- --ground-examples` | Terrain, relief, cliff rim and brush scenes. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --probe` | CPU-only timings and memory for the simulation, scenery and editor at the same sizes as `--shot-wide`. Opens no window. |
| `.\bench.cmd` | Performance on the fixture and bundled start map, plus editor dragging and sculpting, and a sprint across a 1024 m floor filled with copies of the start map. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --bench --map worlds/test/test_terrain.world` | Gameplay on one map, without the editor and default sequence. |

| Captures | What to check |
| --- | --- |
| `amphis-hud.png`, `ljosa-hud.png` | Boss names |
| `sounds-sound.png`, `sounds-layers.png`, `sounds-silent.png` | One layer without side buttons, four with them, and the choices an empty sound offers |
| `sounds-layers.png`, `sounds-layer.png`, `sounds-master.png` | Gold, blue and lilac panels. The banner names what is being edited and the timeline lights the blocks it changes |
| `sounds-effects.png`, `sounds-presets.png`, `sounds-picker.png`, `sounds-more.png` | **Reverb** open below the collapsed effects, every preset and effect name fitting its button, and menus inside the frame |
| `amphis-impact.png`, `ljosa-last-spit.png` | Effects at play zoom |
| `dodge-launch.png`, `dodge-tumble.png`, `dodge-landing.png` | Dust trailing the roll at play zoom, with older puffs fading first |
| `warrior-walk.png`, `warrior-walk-play.png` | One stride of patrol and pursuit: dragged foot, hanging skull, limp at play zoom |
| `warrior-slam.png` | Crouch, leap, chop and landing at play zoom and from the side: dust ring, chips and the dent under the axe |
| `mimic-play.png`, `mimic-close.png` | Disguise, reveal, slap and bite from left to right, and where tentacles meet the chest |
| `scavenger-play.png`, `scavenger-close.png`, `scavenger-head.png` | Quayside Scavenger from four sides at play zoom, then body and head close up |
| `scavenger-moves.png` | Glances, peck, sweep, missed grab, live swallow, walk, flight and fall. Check [every tick](#frame-by-frame-grab-review) for contact and release. |
| `nikol-fissure.png`, `nikol-earthpiercer.png` and their `-night` versions | Thin branching cracks with a bright core, dirt and dust in the air, embers, and a mild glow on the ground |
| `regal-slime-teleport.png`, `regal-slime-teleport-close.png` | Twist, drain, crystal motes and crown-first return behind the hero, at play zoom and close up |
| `tall-front.png`, `tall-turn.png`, `tall-back.png`, `tall-stride.png` | [Tall enemies](CREATURES.md#tall-enemies-at-play-zoom) and comparison foes from the play camera. Check faces, chest, hands and feet in guard and mid-step. |
| `tall-bosses.png`, `tall-bosses-side.png` | Warden, Mother Lantern and Toad at the same zoom. Check eyes, necks and arms against the body. |
| `shambler-play.png`, `shambler-night.png`, `shambler-close.png`, `shambler-turn.png` | Fungal Shambler at play zoom, by day and night, and from every side |
| `shambler-walk.png`, `shambler-flail.png`, `shambler-aim.png`, `shambler-volley.png` | Its gait, swings, trumpet tell and pods in flight and landing |
| `shambler-curled.png`, `shambler-curled-night.png`, `shambler-demise.png` | Curl, spreading glow and blast |
| `corruptor-play.png`, `corruptor-pulse.png`, `corruptor-ring.png`, `corruptor-spent.png`, `corruptor-night.png` | Tell, moving hazard, defeated pose and glow |
| `split-morel-play.png`, `split-morel-night.png`, `split-morel-turns.png`, `split-morel-close.png` | Puffball pore, three eyes and curled tentacles at play zoom, in darkness and from all sides |
| `split-morel-seeds.png`, `split-morel-seeds-night.png` | Dandelion seeds in the air at play zoom, by day and night |
| `split-morel-seeds-turning.png` | One seed every fifth of a second. Check that the tuft keeps its depth as it turns. |
| `split-morel-inhale.png`, `split-morel-screech.png`, `split-morel-screech-close.png`, `split-morel-shrooms.png`, `split-morel-dead.png` | Crouch, open jaw, moving ring, mushroom size and defeated pose |
| `fungal-devourer-play.png`, `fungal-devourer-night.png`, `fungal-devourer-turns.png`, `fungal-devourer-close.png` | Horns, three sockets, claws and back crystals at play zoom, in darkness and from all sides |
| `fungal-devourer-headbutt.png`, `fungal-devourer-charge.png`, `fungal-devourer-sweep.png`, `fungal-devourer-rake.png` | Raised muzzle before the headbutt, lowered horns during the run and the cutting edge on each swipe |
| `split-morel-stride.png`, `fungal-devourer-stride.png` | Eight views through a stride with the camera fixed. Check foot contact, weight transfer and the outline of each limb. |
| `drawbridge-play.png`, `drawbridge-raised.png`, `drawbridge-chain-parting.png`, `drawbridge-one-chain.png`, `drawbridge-falling.png`, `drawbridge-lowered.png`, `drawbridge-far-bank.png`, `drawbridge-editor.png` | Both ringed posts and chains at play zoom, links fading as a chain parts, the lean on one chain, the fall and the crossing |
| `minecart-pieces.png`, `minecart-start.png`, `minecart-ambush.png`, `minecart-switch.png`, `minecart-trestle.png`, `minecart-narrows.png`, `minecart-station.png` | Every cart, switch and hazard together, then the ride at play zoom. Check lit switch plates, hazards readable well ahead and rails unbroken except at gaps |
| `graves.png`, `graves-night.png` and their two close-ups | Every tombstone outline, the crumbled builds and three small snags at play zoom and in darkness |
| `ritual.png`, `ritual-night.png` and their four close-ups | Ritual stands, candelabras and candles. Check that each flame sits on its wick and lights the ground at night. |
| `broken-wagons.png`, `broken-wagons-night.png` and their two close-ups | Lost wheel, canopy and loads, with no part below the ground |
| `swamp-clear.png`, `swamp-sunbeams.png`, `swamp-murk.png`, `swamp-murk-night.png` | Bed visible through the shallows. Beams, green fog and the dimmer night murk |
| `fog-light.png`, `fog-normal.png`, `fog-heavy.png`, `fog-heavy-night.png` | Separate smoke tufts with ground between them, filling in with strength. Ground still shows through the heaviest. The hero stays clear and no tuft ends in a flat edge at the ground. |
| `editor-weather-day.png`, `editor-weather-night.png` | **Weather settings** with a full custom cycle, and the preview of each time of day |
| `lava-cave.png`, `lava-cave-close.png` | Crust, shallows and spill against [cave formations](MAP_EDITOR.md#cave-formations) |
| `ambience-dragonflies.png`, `ambience-dragonfly-close.png` | Dragonflies at play zoom and perched on a seed head |
| `wildlife.png`, `wildlife-night.png` | Jellyfish in a pond beside squirrels, crabs and rats at play zoom, by day and night |
| `jellyfish-open.png`, `jellyfish-squeezed.png` | The bell wide, then narrow and tall, with the tentacles trailing |
| `squirrel-sitting.png`, `squirrel-running.png`, `crab-resting.png`, `crab-fleeing.png` | Each pose close up. Check feet on the ground, the tail's curl and raised claws |
| `ambience-spores-day.png`, `ambience-spores-night.png` | Sun shafts beside the caps by day only, spores at both hours |
| `ambience-glints-left.png`, `ambience-glints-right.png` | Crystal glints shift with the lantern while motes stay put |
| `formations.png` and its two close-ups | Basalt meets without gaps. Crystals differ in size, layout and color. |
| `rock-shapes.png` | [Both shapes](../src/shot_world.zig) for boulders, rocks and small rocks |

[Creature review](CREATURES.md#review-a-change) · [HUD checks](LANTERN_HUD_PLAN.md) · [Toad motion](TOAD_MOTION.md#checking-a-change)

### Creature shots

Use the linked studies as references for [animation coverage](CREATURES.md#animation-coverage). They preserve earlier takes. For a change, compare the same seed, Look, camera, light and action before and after. Read play views at native size with the hero for scale. Use the matching detail view to find the cause of a problem.

The filenames below are relative to `shots/` after [the full capture run](#game-captures-and-timing). On David's desktop keep to CPU tests and existing captures unless he requests GPU use.

| Reference and fixture | What to open and compare |
| --- | --- |
| [Scale beside the hero](../concept-art/tall-bosses.png) · [Foe lineup](../src/shot_foes.zig) | Start with `tall-bosses.png` and `tall-bosses-side.png`. Use `foe-idles.png` for four samples per placeable kind. Its framing varies by foe and some rows include waking or revealing. |
| [Amphis](CREATURES.md#toad-studies) · [Toad poses](../src/shot_bosses.zig) | In `great-twinned-toad/`, compare `hop-motion.png` with `slam-motion.png`, then `slam-profile.png` for the catch. Follow the eyes in `lash-tell.png`, the reach in `lash-motion.png` and an interruption in `flies-cut.png`. These poses are staged. Use the [live tests](../src/toad_test.zig) for timing. |
| [Neruj](CREATURES.md#neruj-in-stride) · [Warden staging](../src/shot_fungal.zig) | Compare `fungal-warden-play.png` with `fungal-0-stomp.png`, `fungal-1-stomp.png` and `fungal-14-stomp.png` for lift, landing and recovery. Compare the coil and sweep in `fungal-2-whip.png` and `fungal-3-whip.png`. Follow the whole chain in the [slaps clip](../concept-art/neruj-slaps.mp4). |
| [Twinned Centipede](CREATURES.md#bite-or-charge) · [Live attacks](../src/shot_foes.zig) | Compare the two rows of `twinned-centipede-attacks.png` with the same columns in `twinned-centipede-attacks-detail.png`. Use `twinned-centipede.png` for emergence, burrowing and the split. |
| [Death and visibility](FOES.md#death-and-visibility) | Compare [`toad-death.png`](../concept-art/toad-death.png) with `toad-death-close.png`. Check the final twitch and the half fade separately. `foe-deaths.png` samples the Pib and Mud Golem only. |

For a new sequence, capture rest, anticipation, commitment, contact, follow-through and return. Include the last tick before a state change and the first tick after it. Add frames at each hit or change of support. For speed and continuity use consecutive ticks from one run, as in the [grab review](#frame-by-frame-grab-review).

### Idle motion

Keep each `REVERIE_*_FRAMES` variable set only for the test that needs it. The [preview code](../src/mesh_study.zig) checks for its presence, so even `0` makes later test runs draw and save the sheets. Use `finally` to remove it even if the test fails.

```powershell
$env:REVERIE_IDLE_FRAMES = '1'
try {
    .\test.cmd "-Dtest-filter=every foe has motion at rest" --summary all
} finally {
    Remove-Item Env:REVERIE_IDLE_FRAMES
}
```

Read the static CPU previews in `shots/idles/play-*.png`, then compare the matching side views. Each row follows one stationary foe in [Kind order](../src/foe_kind.zig). The samples include pauses and gestures, with the camera fixed on the first pose. The Slime membranes appear opaque in these previews.

The [test](../src/art.zig) checks the silhouette at play scale, including both sizes of split Slime. It checks two foes without writing rows. The Centipede stays buried and Amphis carries motion data for the shader. Check his blinks and gulps in a lit game capture.

### Light stagger

Run the [roster tests](../src/art.zig) to check motion and bounds at every tick. Enable CPU previews to see one row per [foe kind](../src/foe_kind.zig), including both slime descendants.

```powershell
$env:REVERIE_RECOIL_FRAMES = '1'
$env:REVERIE_RECOVERY_FRAMES = '1'
$env:REVERIE_STUN_FRAMES = '1'
$env:REVERIE_FIDGET_FRAMES = '1'
$env:REVERIE_SIDE_HIT_FRAMES = '1'
$env:REVERIE_RESTING_FRAMES = '1'
try {
    .\test.cmd "-Dtest-filter=every foe" "-Dtest-filter=fungal fidgets" "-Dtest-filter=resting gestures" --summary all
} finally {
    Remove-Item Env:REVERIE_RECOIL_FRAMES, Env:REVERIE_RECOVERY_FRAMES, Env:REVERIE_STUN_FRAMES, Env:REVERIE_FIDGET_FRAMES
    Remove-Item Env:REVERIE_SIDE_HIT_FRAMES, Env:REVERIE_RESTING_FRAMES
}
```

Read `shots/recoil/play-*.png` first, then `side-*.png`. Each column advances three ticks. The fixture holds position, lighting and idle time steady and advances only the stagger timer. Compare the first and last columns for settling.

In `shots/side-hits/` the blow travels to screen right. Each column advances three ticks. The test compares opposing hits every tick, including the meshes of both Slime descendants. It isolates the pose from world knockback. The Bloat uses a simulated stagger here since a weapon hit bursts it in play. Check Mother Lantern's claws on the first frame and the direction of the Pib's lean. The two tall bosses continue blending after the last frame.

In `shots/resting/` each column advances a fifth of a second. Read down from the Pib to the Bloat, Spitter, Larva, Fire Imp and Scavenger. These static CPU previews omit the Imp's flame effect.

In `shots/recovery-hit/` the blow lands early in one attack recovery per kind. The Bloat bursts without recovering, so skip its row when comparing sheets. The test compares each frame to the same instant of the uninterrupted finish. The two poses should match at the start and end, with a visible difference in between. Follow the Scavenger's bill and the Warrior's skull. Check the full transition from a moving attack separately in play.

In `shots/stun/`, compare the first frame, ticks 8 and 24, the midpoint, 16 ticks before release and the end of the stun timer. Look for the body rising before the hands. Mother Lantern and Neruj blend out beyond the last column. The Warrior can raise his shield again when he resumes pursuit.

In `shots/fidgets/`, read down from the Sporeling to the Creeping Puffball, Devourer, Oaf and Ravager. Each column advances a fifth of a second. The test compares each pose to the same instant with the gesture suppressed.

### Attack finishes

Set `REVERIE_FINISH_FRAMES` for the [roster tests](../src/art.zig) to see six poses per kind in `shots/finishes/`.

```powershell
$env:REVERIE_FINISH_FRAMES = '1'
try {
    .\test.cmd "-Dtest-filter=every foe finishes" "-Dtest-filter=both severed" --summary all
} finally {
    Remove-Item Env:REVERIE_FINISH_FRAMES
}
```

Start with `play-*.png` at native size, then check `side-*.png`. Columns sample 0%, 15%, 30%, 47%, 68% and 100% of recovery. The Bloat uses its burst windup. The Scavenger misses its swallow. The fixture holds position and idle time fixed, checks the mesh against its bounds and measures silhouette travel at 720p. Check moving transitions, particles, weapon trails and overlap with other foes in play.

The [Twinned Centipede test](../src/twinned_centipede.zig) also writes `shots/severed/`. The front leads in the first row and the back leads in the second. Check that the two jaws twitch in turn and both settle before the halves roll.

### Fungal motion

Set `REVERIE_FUNGAL_FRAMES=1` and run `.\test.cmd "-Dtest-filter=fungal motion stays" "-Dtest-filter=fungal miniboss" "-Dtest-filter=puffball" "-Dtest-filter=spore puffs"`. Use the [idle motion cleanup pattern](#idle-motion) for each fungal preview, including the separate recordings below. [The fixture](../src/fungal_motion_test.zig) records CPU meshes in `shots/fungal-motion/` every four simulation ticks. Read the play sheets before the matching side sheets. Each full sheet spans one second at 30 fps.

Each creature turns once, walks in place, then shows its attacks in move order. Follow the Shambler's head past the raised trumpet, the Creeping Puffball's eyes narrowing before its pore snaps open and the Devourer's skull and claws through each strike. The pose study omits travel, the hero, materials and effects. The combat tests run the game tick separately for move selection, staggered growth, interruptions, claw trails, hits and misses.

Set `REVERIE_PUFFBALL_FRAMES=1` and use the filter `fungal motion stays` to record the Creeping Puffball separately. In `shots/puffball-moves/` follow the sweep of the golden trumpet through the turn and compare its width as the puffball draws tight, launches spores and settles.

Set `REVERIE_DEVOURER_FRAMES=1` and use the filters `fungal motion stays` and `devourer charge plants` to record the Devourer separately. In `shots/devourer-moves/` compare the raised muzzle with the low charge. In `shots/devourer-charge/` follow each tick as a wall stops the run, then as a stun interrupts it.

### Bandit motion

Use the [idle motion cleanup pattern](#idle-motion) for both bandit previews. Set `REVERIE_BANDIT_FRAMES=1` and use the filter `poses can be filmed` to record [Nikol and his bandits](../src/bandit_test.zig) in `shots/bandits/`. The run prints the frame each clip starts on. Read `play-*.png` before the matching `side-*.png`. `.\shot.cmd` adds [staged fights](../src/shot_bandits.zig), portraits and the robbery line.

Set `REVERIE_NIKOL_FRAMES=1` and use the filter `Nikol sword` to record each greatsword attack from guard through recovery in `shots/nikol/`. The last sheet pairs the play view with a wider view of all three Earthpiercer rings. These CPU previews show the posed meshes without particles or scene lighting.

### Frame-by-frame grab review

Run the [Scavenger test](../src/quayside_scavenger_test.zig) with frame output enabled. This uses the CPU and opens no window.

```powershell
$env:REVERIE_SWALLOW_FRAMES = '1'
try {
    .\test.cmd "-Dtest-filter=scavenger swallow frame by frame" --summary all
} finally {
    Remove-Item Env:REVERIE_SWALLOW_FRAMES
}
```

In `shots/swallow/`, start with `play-*.png` at the play camera’s elevation and 720p scale. Then compare the matching `side-*.png` in profile. Each filename gives the first and last simulation ticks, starting at windup tick zero. Read six frames across, then down. Each frame advances one tick at 120 Hz. These are static previews of the posed triangles with depth testing and simple shading. They omit scene lighting, effects and the HUD.

Watch the lower bill pass under the boots. The upper bill must clear the hero before the toss. Follow the hat down between the jaws, check the pouch for exposed gear through all three gulps, then follow the feet out. Compare the last held tick with the first free one. Keep the camera fixed so it cannot hide a jump.

For example, the original lower bill tip jumped 1.15 world units from tick 514 to 515. At that boundary `Game.endAction` cleared `landed` and `Pose.acted` changed paths. The [test](../src/quayside_scavenger_test.zig) reports the failing tick and checks every vertex more tightly on the first free frame. Use the state transition to find that frame if the timing changes.

For another move, use [the same review procedure](CREATURES.md#when-two-bodies-move-together). Choose the folder and frame width with [`Study`](../src/mesh_study.zig). Pass both dressed meshes to `Study.add` once per tick to record both views. Keep geometry assertions active with frame output off.

### Clips

For the [weapon studies](../src/shot_weapons.zig) use `--film --clip weapons-play`, `weapons-close` or `weapons-reverse` in the software capture workflow. Each writes `shots/weapons-<view>-<take>-0000.qoi` onward at 30 fps. Takes 0 through 9 are held wand, staff, spear, mace, poleaxe, sword, buckler, hookshot, bow and successive wand casts. Review at 1× before stepping through contact.

Use `--film --clip weapons-shield` for one hookshot against a guarding Skeleton Warrior. The play, close and reverse cameras record the same ticks in `shots/weapons-shield-<view>-*.qoi`. Watch the chain straighten, the shield leave the hand and the hook come back empty. Compare the intact rim with the shards in the normal shield break test. Run `.\test.cmd "-Dtest-filter=hook" "-Dtest-filter=skeleton warrior"` for both outcomes.

In the CPU capture, the chain catches at frame 18. The reverse view shows the shield clear of the hand at 24 and the hook pulling away at 25. At play zoom the raised shield starts nearly edge-on. Follow the crest as it turns toward the camera, then the empty arm as the Warrior takes the axe in both hands. The local replay is `shots/hookshot-shield.mp4`.

The play camera shows a Pib across the clearing for the hook and spells, and at close range for melee. Close repeats the stationary v2 exercise. Reverse changes the sight line and replaces the spear, mace and poleaxe heavy finishes with a second light attack. The caster and archer can move while charging. Play and reverse include movement out of recovery, a full turn at bow anchor and two staged incoming hits for the buckler. Keep the ruin's depth test intact during the wall impacts. The scene uses the normal game update and draws without the HUD. Four game ticks elapse per frame.

In reverse, check the launcher and the raised staff against the clearing, away from the wall. Watch the string side through the charged release and the following quick shot in take 8. In take 9 the left hand casts twice. Check the first bright frame against the wand end in both hands. The recorded baseline spans 778 play, 588 close and 790 reverse frames. For a new run, check [`takes` and `shoot`](../src/shot_weapons.zig) for the base lengths and extra movement frames. Compare the two close sequences by input frame at half speed, keeping differences in startup and recovery intact. Use the play and reverse takes at 30 fps to judge the pace.

The local sixth reel, `shots/weapon-motion-v6.mp4`, opens each chapter at play zoom, compares a fresh recording of the preceding build against the revision, then shows the reverse take. The shorter `shots/weapon-motion-v2-v6.mp4` pairs the original v2 frames with the same new close takes. Both use silent CPU captures. The Pib gets inside the spear point in the play take. Check a hit at full reach separately with the spear tests. The shot of the buckler uses timed incoming damage, so it shows the guard reaction without showing an attacking weapon.

Use `--film --clip weapons-travel` in the same software workflow for the dry roll and the terrain fixture's ladder. Check `weapons-roll-*.qoi` for the push, tuck and landing. Check `weapons-ladder-<view>-*.qoi` in play, close and reverse for pauses, direction changes, the step over the lip and the descent. The fourth and fifth reels compare the close views at half speed. For the revised staff, compare take 1 across all three views. Check the free hand in idle, both grips during the lift and the upright shaft as the bolt leaves the raised crown. The separate staff clip repeats the close take beside the fourth reel. The weapon baselines come from the v2 frame sequences. Travel uses separate captures made before the ladder and roll changes.

`--film` saves the [Fungal Warden](FUNGAL_WARDEN.md) stills. Add `--clip <name>` to save one staged move as numbered 30 fps frames in `shots/`, named `clip-<name>-0000.qoi`. [Clip names and staging](../src/shot_fungal.zig)

Use `--film --clip minecart` for a whole staged [minecart ride](SYSTEMS.md#minecart-ride), or add `-ambush`, `-trap`, `-trestle`, `-narrows` or `-station` for one stretch. `minecart-stills` writes only the stills. [Staging](../src/shot_minecart.zig)

Use `strides` for weight transfer, `stomp` for commitment, `whip` for the arm and trail, and `slaps` for the accelerating chain and two-arm finish. Check releases in `shrooms` and `spores`, arrival in `summon`, the transition between phases in `fight` and the cap's separate landing in `death`. Each recorded frame spans four simulation ticks. Test fast contacts at tick resolution.

```
ffmpeg -framerate 30 -i shots/clip-whip-%04d.qoi -c:v libx264 -crf 18 -pix_fmt yuv420p shots/whip.mp4
```

### Reading the benchmark

- Keep the default run for comparisons. Add mean simulation and draw times after warmup. Draw includes graphics completion and excludes buffer swap. The [benchmark](../src/bench.zig) checks scenario means against budget and reports the worst frame and final editor drag bake separately.
- The sprint across the filled floor fails when any frame passes the budget or any chunk is drawn late. It also reports the bytes uploaded.
- Verify simulation advances after the event. First-time tips pause play, so benchmarks mark them seen. Close encounters need always-active spawns. Crowd skips maps where no Pib spots the hero, and pursuit skips maps without active foes.
- Benchmark commands stream timings. `run.cmd` prints only on failure.

### Frame watch

**Debug → Frame watch** logs slow frames, uneven ticks and F8 marks to `frame-watch-*.log` in checkout `shots/` or Reverie app data. GPU intervals can include idle time. The log omits zero event counts. [Toad mesh check](CREATURES.md#spend-detail-where-it-moves) · [Code](../src/frame_watch.zig)

## Editor UI

- **Fields.** Inspect pencils, chevrons, switches, focus, selection and errors at map and Script scale. Aim for [3 to 1 control boundary contrast](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html). In Script, filter, navigate, cancel, reopen, confirm and undo. In a text field, click, drag, double-click and triple-click, then type over the selection, paste past the limit and undo. Clicking another control while typing must apply both the text and the click. [Combobox guidance](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/#keyboardinteraction)
- **Readability.** Use the color pairs in [editor_ui.zig](../src/editor_ui.zig), tested at the [W3C small-text threshold](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) of 4.5 to 1. Check neutral, selected, warning, muted and hover states in both sidebars, Script and dialogs, and translucent hints over bright sand, water and shadow. Use a backing that follows the text and fades with it. [Xbox contrast](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/102)
- **Layout.** Share rectangles between drawing and hit testing. Check the most crowded palette with one object and with **Group transform**, at reference size and widescreen. Fit long UTF-8 names before adding the unsaved marker. Keep complete key chords on one line. Check mouse and controller glyphs.
- **Input.** Only the control that accepted the press acts. Try a right drag from a sidebar into the map, a small movement before a context click, and a slider dragged across another track and released outside. Cancel nested prompts one level at a time and verify the draft survives.
- **Lists.** Test empty, one-page and overflowing lists, with a choice on the last page. Check arrow repeat, both ends, typing, wheel and scrollbar. Focus stays visible and moving it leaves the stored value alone. Verify confirmation, cancellation and undo separately. [Listbox guidance](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/#keyboardinteraction)

Behavior fixtures: [editor_panel_test.zig](../src/editor_panel_test.zig) · [editor_tool.zig](../src/editor_tool.zig) · [editor_look.zig](../src/editor_look.zig). Captures: map, group, water, Favorites, loot dialog tips, Look and Script in [shot_ui.zig](../src/shot_ui.zig), and figure, mood, filter and Portraits in [shot_portraits.zig](../src/shot_portraits.zig).

## Equipment and command rows

Follow the [review routine](UI_REVIEW.md#review-routine) with [`runUI`](../src/shot.zig). Check hand gaps, heading clearance, Ring I–IV, stable details and controller glyphs in the picker. Only the active layer shows bindings. Check passive confirmation over its parent, the play HUD, filters, dialogue and editor.

Compare `progression-equipment` and its `-bow`, `-picker`, `-armor`, `-armor-picker`, `-armor-missing`, `-rings` and `-ring-<name>` versions, then `items`, `items-menu`, `items-amount`, `items-empty`, `equipment-grid`, `items-spent-fading` and `equipment-grid-crossing`.

## Panel previews

Panel PNGs come from `zig-roguelike-scratch/assets/ui/`. Use that project's `raster.frame` in `src/gfx/raster.zig` for cuts and compare copies with `Get-FileHash`. Reverie's `hud-border-small.png` intentionally omits dark pixels beside gold corners. Check pixel snapping, native corners, cropped final rail repeats and visible center backing against the original slices at compact, large and scaled sizes. Label CPU results as static previews. [Panel renderer](../src/hud_art.zig)

## Simulation refactors

- The [replay tests](../src/replay.zig) run identical generated inputs twice on standard, Centipede and Mother Lantern fixtures and stop at the first differing tick fingerprint. Compare old and new traces tick by tick. Grouping fields preserves fingerprints if field order holds. Discard traces afterward because tuning changes them.
- Seven fixed duels cover the Skeleton Warrior, Fire Imp and Sporeling. The imp duels together must exercise every imp move. The Sporeling duels expect a headbutt, trip or successful landing.
- One Regal Slime replay checks that it interrupts its cast to retreat, then heals its ally. Another covers its teleport. Two Caustic Bloat replays cover a direct approach and a climb then descent. Both must reach windup, award Fragments and leave a poison cloud. The Toad has [his own tests](../src/toad_test.zig).

## Memory and stack

- The [fixed storage test](../src/main.zig) checks inline sizes for the app, editor session, simulation, arena, renderer and checkpoint. The app contains the session and game, so sizes overlap. Heap and graphics resources are separate. Run `.\test.cmd "-Dtest-filter=fixed storage" -Doptimize=ReleaseFast`.
- The stack setting in [build.zig](../build.zig) reserves address space. The Linux render check caps the process stack at 128 MiB. Keep large capture fixtures in separate calls through [step](../src/shot_scene.zig) and measure the affected path before increasing the cap.

## Shader checks

- GLSL compiles at renderer startup. The shader reads lights and wading wakes from `mapData` rows to stay within NVIDIA OpenGL 3.3 fragment uniform limits. [`MapRow` layout](../src/lighting_map.zig) · [Shader assembly](../src/lighting_shaders.zig)
- Report the probe below as a software check of the adapted shader. Use a game capture for desktop OpenGL output or a benchmark for frame cost.

For a windowless Windows check, use an ANGLE EGL pbuffer with SwiftShader Vulkan. Rider's bundled JCEF supplies `libEGL.dll`, `libGLESv2.dll` and `vk_swiftshader_icd.json`.

1. Set `VK_ICD_FILENAMES` to the SwiftShader manifest for the probe. Request ANGLE Vulkan and the SwiftShader device. Confirm `GL_RENDERER` reports SwiftShader.
2. Compile and link the assembled pair. For water, extract null-terminated GLSL beginning at `#version 330` from the installed executable. Adapt the probe copy to GLSL ES 3.10 with precision declarations and desktop uniform defaults.
3. Draw known color and depth samples above and below water offscreen. Compare a waterline reference to its mirrored world position across pond elevations and camera angles, including overhead and grazing views. [Water rendering](WATER.md#rendering)

### Pixel shimmer

- The window requests 4× multisampling. Filtered views use a separate 4× scene buffer. Resolve color and depth into film textures before presentation so paused scenes can enable depth blur. Draw directly into film for Hard Pixel or if the buffer is unavailable. Pixel grid, HUD and menus sample independently. [Scene buffers](../src/render_target.zig) · [Lens and edge check](../src/shot_check.zig)
- To measure, freeze grove time, weather and poses. Move camera and target together along camera right in eight equal steps over one scene pixel (orthographic height divided by raster height at window aspect). Compare matching resolutions before and after for Original, Default and Pixel, counting large brightness jumps. Inspect branches, grass, weapon edges and patterns. Distant ink should converge to its own average. [Material sampling](../src/hero_material.glsl)
- On Windows llvmpipe with Original, resolve the window into a texture as in `Screen.retainDirect`. A direct read of a half-covered white edge returned black, the resolved texture 128.

### Shadow specks

- Check caster meshes and sampling separately. In the [raised-caster fixture](../src/shot_ground.zig), inspect exposed undersides and trailing shadows in morning, afternoon and lantern-lit night captures, and thin-branch shadows for upright and leaning snags from early morning through noon.
- Each edge of a closed rock mesh has two faces with opposite winding, including recessed fracture walls. Check both damage stages in `boulder-fractures.png`, then `boulder-fractures-close.png` against `boulder-fractures-hit.png`. [Fracture fixture](../src/shot_world.zig) · [Rock mesh tests](../src/scenery.zig)
- Probe a lit face at grazing angles with and without a lantern blocker. Each tap needs receiver-plane depth at its own texel, since a shared center depth causes self-shadow specks. [Sampling](../src/surface.frag)
- During fades, verify proportional depth coverage at partial visibility and no depth writes at zero. [Fade depth check](../src/lighting_checks.zig)

## Render checks in CI

After Windows tests, CI extracts the Linux playtest archive outside the checkout and runs `--check-render` under Xvfb, on pull requests and branch pushes too. The job requires Mesa llvmpipe, successful exit and the completion message. Both `--shot` and `--check-render` run the [same checks](../src/shot.zig) for water depth, reflections, lava render targets, liquid Looks, fog beside a crystal, explored ground, sight beside a fire, tall scenery at the edge of sight, cover, ledge shading and lens effects. These checks leave no screenshots.

To reproduce on Ubuntu, install `libgl1-mesa-dri libglx-mesa0 xvfb xauth` and run this in the extracted folder. On Windows use the [software capture precautions](#game-captures-and-timing).

```sh
(
  ulimit -s 131072
  LIBGL_ALWAYS_SOFTWARE=true GALLIUM_DRIVER=llvmpipe xvfb-run -a -s '-screen 0 1280x720x24' ./reverie --check-render
)
```

## Playtest builds

After Windows checks and tests pass, pushes to `main` and manual runs publish [playtest archives](../.github/workflows/check.yml) for all three platforms. For a one-off, select a branch in **Actions → Check → Run workflow**. Pull requests and pushes to other branches build only the Linux archive for render checks and skip uploads. Download from **Artifacts** in the run summary within 14 days. Testers extract outside the checkout to use embedded maps and per-user data. They need OpenGL 3.3 and no build tools.

| Archive suffix | How to play |
| --- | --- |
| `windows-x86_64.zip` | Open the extracted `.exe` on 64-bit Windows. |
| `macos-universal.zip` | Open the `.app` on Apple Silicon or Intel, macOS 11 or newer. CI signs the bundle ad hoc. It is not notarized. |
| `linux-x86_64.tar.gz` | Extract with `tar -xzf` and run `./reverie` in the extracted folder. Requires glibc 2.31 or newer and X11 or XWayland. |

`Reverie-v0.1.0-build42.1-3aaa5f871e-windows-x86_64.zip` encodes the `build.zig.zon` version, workflow run 42, attempt 1 and ten commit characters. Local builds use UTC timestamps and append `-dirty` for working changes. Quote the build name from `Play.txt` in bug reports.

### Local packaging

Needs Git, Python 3.9+ and Zig 0.14.1. Check archive layout and naming with `python -B tools/test_playtest.py`, then run `.\playtest.cmd` on Windows or `python3 tools/playtest.py` elsewhere. Append `windows`, `macos` or `linux` for one platform. Archives go in `zig-out/playtest/`. Only a Mac host runs `codesign` and verifies the bundle. Windows packages are unsigned.

For Linux builds on Ubuntu x86-64, install the development packages from the workflow.

```sh
sudo apt-get install libgl-dev libglx-dev libx11-dev libxcursor-dev libxext-dev \
  libxfixes-dev libxi-dev libxinerama-dev libxrandr-dev libxrender-dev
```

Cross-building Linux uses the x86-64 headers under `../.zigtoolchain/linux-x86_64/include` and shared libraries under its `lib` directory, or another location with `--linux-prefix PATH`.
