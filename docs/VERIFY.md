# Build and verify

Run the Windows commands from the checkout root. Keep `.\watch.cmd` running in a separate terminal while editing. It type-checks the game and tests on save. Restart it after adding, moving or removing maps because the build collects filenames at startup. Keep [test maps](MAP_EDITOR.md#saving-and-loading) in `worlds/test/` with a `test_` filename prefix.

Use a second terminal to confirm the check, run the tests and install a development build. These steps run without opening the game.

```powershell
.\check.cmd
.\build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev --summary all
```

This preserves the normal install. [Windows CI](../.github/workflows/check.yml) uses pinned Zig and ReleaseSafe. [Build targets](../build.zig)

Create an `Editor` or editor `Session` through its `init`. Debug builds store a separate copy of a large struct's defaults for every literal, and the Windows loader refuses a test binary over 2 GB.

CI runs `zig fmt --check build.zig build.zig.zon src` with Zig 0.14.1. If you use the sibling toolchain, invoke `..\.zigtoolchain\zig-x86_64-windows-0.14.1\zig.exe fmt --check build.zig build.zig.zon src` from PowerShell.

Keep each commit focused on one independently testable change. Separate broad formatting passes from behavior changes so reviewers can see what changed and revert either one independently.

For focused Debug tests, quote the entire filter. This [Toad test](../src/toad_test.zig) checks tracking, commitment and recoil.

```powershell
.\test.cmd "-Dtest-filter=Toad tracks a crossing hero" --summary all
```

When `run.cmd` exits with an error, it prints the game’s output and retains the launch log in the Windows temp folder.

## Playtest builds

Each push to `main` (including merges) builds [playtest archives](../.github/workflows/check.yml) after Windows checks and tests pass. For a one-off build, select a branch in **Actions → Check → Run workflow**. Pull requests alone skip uploads.

Download the matching archive under **Artifacts** from the run summary within 14 days. Have testers extract outside the checkout to use embedded maps and per-user data. They need OpenGL 3.3 and no build tools.

| Archive suffix | How to play |
| --- | --- |
| `windows-x86_64.zip` | Open the extracted `.exe` on 64-bit Windows. |
| `macos-universal.zip` | Open the `.app` on Apple Silicon or Intel, macOS 11 or newer. CI signs the bundle ad hoc. It is not notarized. |
| `linux-x86_64.tar.gz` | Extract with `tar -xzf` and run `./wanderer` in the extracted folder. Requires glibc 2.31 or newer and X11 or XWayland. |

`Wanderer-v0.1.0-build42.1-3aaa5f871e-windows-x86_64.zip` encodes the `build.zig.zon` version, workflow run 42, attempt 1 and ten commit characters. Quote the build name from `Play.txt` in bug reports. Local builds use UTC timestamps and append `-dirty` for working changes.

### Local packaging

Use Git, Python 3.9+ and Zig 0.14.1. Run `python -B tools/test_playtest.py` to check archive layout and naming with fixtures before building the actual packages. Run `.\playtest.cmd` on Windows or `python3 tools/playtest.py` elsewhere. Append `windows`, `macos` or `linux` for one platform. Archives go in `zig-out/playtest/`. Only a Mac host runs `codesign` and verifies the bundle. Windows packages are unsigned.

For Linux builds on Ubuntu x86-64, install the development packages from the workflow.

```sh
sudo apt-get install libgl-dev libglx-dev libx11-dev libxcursor-dev libxext-dev \
  libxfixes-dev libxi-dev libxinerama-dev libxrandr-dev libxrender-dev
```

Cross-building Linux uses the x86-64 Linux headers under `../.zigtoolchain/linux-x86_64/include` and shared libraries under its `lib` directory. Supply another location with `--linux-prefix PATH`. The Windows and Mac targets need no Linux files.

## Simulation refactors

`Game` owns state changes. [Targeting](../src/targeting.zig) reads a view and returns a selection or lock. [Interaction](../src/interaction.zig) reads nearby objects and returns an action. [Arc](../src/arc.zig) reads the caster and returns strikes and bolts. Pass borrowed data into these queries and apply results in the game tick.

The [replay tests](../src/replay.zig) run identical generated inputs twice on standard, Centipede and Mother Lantern fixtures and stop at the first differing tick fingerprint. Seed new simulation randomness in `replay.seedGame` so all replays use it.

Seven fixed duels cover the Skeleton Warrior, Fire Imp and Sporeling. The three imp duels together must exercise every imp move. The three Sporeling duels check that the first attack ends in a headbutt, trip or successful landing as expected.

The Regal Slime replay checks that it interrupts its cast to retreat and heals its ally once the hero backs away. Two Caustic Bloat replays cover a direct approach and a climb followed by descent. Both must reach windup, award Fragments and leave a poison cloud. Use [Toad tests](../src/toad_test.zig) for his encounter.

Compare old and new traces tick by tick. Grouping fields preserves fingerprints if field order holds. Discard traces after comparison because tuning changes them.

## Memory and stack

The [fixed storage test](../src/main.zig) checks inline sizes for the app, editor session, simulation, arena, renderer and checkpoint. Run it with `.\test.cmd "-Dtest-filter=fixed storage" -Doptimize=ReleaseFast`. The app contains the session and game, so their sizes overlap. Heap allocations and graphics resources are separate. If a type outgrows its budget, check for duplicate buffers and copies before raising the limit.

The stack setting in [build.zig](../build.zig) reserves address space. The Linux render check caps the process stack at 128 MiB. Keep large capture fixtures in separate calls through [step](../src/shot_scene.zig) and measure the affected path before increasing the cap.

## Render checks in CI

After Windows tests, CI extracts the Linux playtest archive outside the checkout and runs `--check-render` under Xvfb. This also runs on pull requests and branch pushes without uploading a build. The job requires Mesa llvmpipe, successful process exit and the completion message. The [checks](../src/shot_check.zig) compare water depth, reflected color, explored ground, sight beside a fire, cover and lens effects within one run. They leave no screenshots behind.

To reproduce on Ubuntu with the extracted archive, install `libgl1-mesa-dri libglx-mesa0 xvfb xauth` and run this in the extracted folder.

```sh
(
  ulimit -s 131072
  LIBGL_ALWAYS_SOFTWARE=true GALLIUM_DRIVER=llvmpipe xvfb-run -a -s '-screen 0 1280x720x24' ./wanderer --check-render
)
```

On Windows use the [separate desktop precautions](#game-captures-and-timing) for this mode too.

## Shader checks

GLSL compiles at renderer startup. For a windowless Windows check, use an ANGLE EGL pbuffer with SwiftShader Vulkan. Rider's bundled JCEF supplies `libEGL.dll`, `libGLESv2.dll` and `vk_swiftshader_icd.json`.

The shader reads pickup, crystal, firefly, foe and location lights plus wading wakes from `mapData` rows to stay within NVIDIA OpenGL 3.3 fragment uniform limits. [`MapRow` layout](../src/lighting_map.zig) · [Surface shader](../src/surface.frag)

1. Set `VK_ICD_FILENAMES` to the SwiftShader manifest for the probe. Request ANGLE Vulkan and the SwiftShader device. Confirm `GL_RENDERER` reports SwiftShader.
2. Compile and link the assembled pair. For water, extract null-terminated GLSL beginning at `#version 330` from the installed executable. Adapt the probe copy to GLSL ES 3.10 with precision declarations and desktop uniform defaults.
3. Draw known color and depth samples above and below water offscreen. Compare a waterline reference to its mirrored world position across pond elevations and camera angles, including overhead and grazing views.

Report the probe as a software check of the adapted shader. Use a game capture for desktop OpenGL output or a benchmark for frame cost. [Shader assembly](../src/lighting_shaders.zig) · [Water rendering](WATER.md#rendering)

### Pixel shimmer

The window requests 4× multisampling. Filtered views use a separate 4× scene buffer. Resolve color and depth into film textures before presentation so paused scenes can enable depth blur. Draw directly into film for Hard Pixel or if the buffer is unavailable. Pixel grid, HUD and menus sample independently. [Scene buffers](../src/render_target.zig) · [Lens and edge check](../src/shot_check.zig)

Freeze grove time, weather and poses. Move the play camera and target together along camera right in eight equal steps over one scene pixel (orthographic height divided by raster height at window aspect). Compare matching resolutions before and after for Original, Default and Pixel. Count large brightness jumps between frames. Inspect branches, grass, weapon edges and patterns. Distant ink should converge to its own average. [Material sampling](../src/hero_material.glsl)

On Windows llvmpipe with Original, resolve the window into a texture as in `Screen.retainDirect`. A direct read of a half-covered white edge with four samples returned black. The resolved texture returned 128. Filtered scenes already resolve.

### Shadow specks

Check caster meshes and sampling separately. In the [raised-caster fixture](../src/shot_ground.zig), inspect exposed undersides and trailing shadows in morning, afternoon and lantern-lit night captures. Each edge of a closed rock mesh has two faces with opposite winding along that edge, including the recessed walls of a fracture. Check both damage stages in `boulder-fractures.png`, then compare `boulder-fractures-close.png` with `boulder-fractures-hit.png` after the strike. [Fracture fixture](../src/shot_world.zig) · [Rock mesh tests](../src/scenery.zig)

Use the snag fixture to check continuous thin-branch shadows for upright and leaning snags from early morning through noon. [Snag capture](../src/shot_ground.zig) · [Sun shadow filter](../src/surface.frag)

Probe a lit face at grazing angles with and without a lantern blocker. Each tap needs receiver-plane depth at its own texel, since a shared center depth causes self-shadow specks. During fades, verify proportional depth coverage at partial visibility and no depth writes at zero. [Lantern sampling](../src/surface.frag) · [Fade depth check](../src/lighting_checks.zig)

## Panel previews

Panel PNGs come from `zig-roguelike-scratch/assets/ui/`. Use that project’s `raster.frame` in `src/gfx/raster.zig` for cuts. Compare copies with `Get-FileHash`. Wanderer’s `hud-border-small.png` intentionally omits dark pixels beside gold corners. Check pixel snapping, native corners, cropped final rail repeats and visible center backing against the original slices at compact, large and scaled sizes. Label CPU results as static previews. [Panel renderer](../src/hud_art.zig)

## Equipment and command rows

Follow the [review routine](UI_REVIEW.md#review-routine) with [`runUI`](../src/shot.zig). Compare `progression-equipment`, `progression-equipment-bow`, `progression-equipment-picker`, `progression-equipment-armor`, `progression-equipment-armor-picker` and `progression-equipment-armor-missing`. Compare `items`, `items-menu`, `items-amount`, `items-empty` and `equipment-grid`, then the fades in `items-spent-fading` and `equipment-grid-crossing`. Inspect hand gaps, heading clearance, Ring I–IV, stable details and controller glyphs in the picker. Only the active layer shows bindings. Check passive confirmation over its parent, the play HUD, filters, dialogue and editor.

## Editor UI

- **Fields.** Inspect pencils, chevrons, switches, focus, selection and errors at map and Script scale. Aim for [3 to 1 control boundary contrast](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html). In Script, filter, navigate, cancel, reopen, confirm and undo. Check the save footer. In a text field, click, drag, double-click and triple-click, then type over the selection, paste past the limit and undo. Click another control while typing and confirm that both the text and the click take effect. [Combobox guidance](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/#keyboardinteraction)
- **Readability.** Use the color pairs in [editor_ui.zig](../src/editor_ui.zig). Check neutral, selected, warning, muted and hover states in both sidebars, Script and dialogs. The editor tests use the [W3C small-text contrast threshold](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) of 4.5 to 1 for representative solid pairs. Check translucent hints over bright sand, water and shadow as well. Use a backing that follows the text and fades with it. [Xbox guidance on contrast](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/102)
- **Layout.** Share rectangles between drawing and hit testing. Check the most crowded palette with one object and with **Group transform** visible at the reference size and widescreen. Fit long UTF-8 names before adding the unsaved marker. Keep complete key chords on one line. Check both mouse and controller glyphs where supported.
- **Input.** Start a right drag in a sidebar and cross into the map. Try a small movement before a context click. Drag a dimension slider across the other track and release outside. Only the control that accepted the press should act. Cancel nested prompts one level at a time and verify the draft survives.
- **Lists.** Test empty, one-page and overflowing lists, including an existing choice on the last page. Check arrow repeat, both ends, typing, the wheel and scrollbar clicks. Focus must stay visible. Moving focus must leave the stored value alone. Verify confirmation, cancellation and undo separately. [W3C listbox keyboard guidance](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/#keyboardinteraction)

Use the fixtures in [editor_panel_test.zig](../src/editor_panel_test.zig), [editor_tool.zig](../src/editor_tool.zig) and [editor_look.zig](../src/editor_look.zig) for behavior. For visual changes, compare the map, group, water, Favorites, Look and Script captures in [shot_ui.zig](../src/shot_ui.zig). For portraits, compare the figure, mood, filter and Portraits captures in [shot_portraits.zig](../src/shot_portraits.zig).

## Game captures and timing

Use `play_view.cameraFor` and stage the hero for scale as in `captureMotherLantern`. `captureRockShapes` covers both shapes for each rock. [Creature review](CREATURES.md#review-a-change) · [HUD checks](LANTERN_HUD_PLAN.md) · [Toad motion](TOAD_MOTION.md#checking-a-change) · [Fixtures](../src/shot.zig)

[`shot_scene.capture`](../src/shot_scene.zig) starts each screenshot with settled HUD indicators and computes sight using the selected trunk recipes. To check a fade, draw consecutive frames of the same scene.

On David’s active desktop, run [CPU-only checks](../AGENTS.md#build-and-verify). Wait for an explicit GPU request before `shot.cmd`, `bench.cmd` or hidden raylib modes. Even hidden windows can activate the NVIDIA overlay. Leave interactive play to the owner.

For [Mesa](https://github.com/pal1000/mesa-dist-win/) software captures, put `opengl32.dll` and `libgallium_wgl.dll` beside a temporary executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for that process. Use a separate Windows desktop without switching to it. Verify `llvmpipe` in the renderer log. Wait for `--shot` to exit, since it also checks fixture setup beyond unit coverage. Software timings measure rasterization. Benchmark on the GPU.

Use one mode per run. Pass game arguments after `--` with `run.cmd` or `build.cmd run`. The `shot.cmd` and `bench.cmd` wrappers supply their own mode. `--map` works in normal play and with `--bench` only. [Argument handling](../src/main.zig)

| Command | Coverage |
| --- | --- |
| `.\shot.cmd` | Game, model and editor captures in `shots/`. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --check-render` | [Rendered pixel checks](#render-checks-in-ci) without the full capture suite. |
| `.\run.cmd -- --shot-ui` | Boss bars, combat effects, equipment, menus, crystal, warp, tip, dialogue and map editor fixtures. Check the names in `amphis-hud.png` and `ljosa-hud.png`, then compare `amphis-impact.png` and `ljosa-last-spit.png` at play zoom. Use the same software desktop precautions as for `--shot`. |
| `.\run.cmd -- --film` | [Fungal Warden stills](#clips), or one clip with `--clip`. |
| `.\run.cmd -- --ground-examples` | Terrain and brush scenes. |
| `.\bench.cmd` | Default performance check on the fixture and bundled start map, plus editor dragging and sculpting. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --bench --map worlds/test/test_terrain.world` | Gameplay on one map. Skips the editor and the default map sequence. |

For new visuals, the [full capture suite](../src/shot.zig) includes these comparisons.

- In `warrior-walk.png`, follow one stride of the patrol and the pursuit from the side and front. Check the dragged foot and the hanging skull, then judge the limp in `warrior-walk-play.png`.
- In `mimic-play.png`, compare the disguise, reveal, slap and bite from left to right. Use `mimic-close.png` to inspect where the tentacles meet the chest.
- Compare `corruptor-play.png`, `corruptor-pulse.png`, `corruptor-ring.png` and `corruptor-spent.png` for the tell, moving hazard and defeated pose. Check the glow in `corruptor-night.png`.
- In `lava-cave.png` and `lava-cave-close.png`, check the crust, shallows and spill against the nearby [cave formations](MAP_EDITOR.md#cave-formations).
- In `formations.png` and its two close-ups, check that basalt pieces meet without gaps and that crystals differ in size, layout and color.

### Clips

`--film` saves the [Fungal Warden](FUNGAL_WARDEN.md) stills. Add `--clip <name>` to save one staged move as numbered 30 fps frames in `shots/`, named `clip-<name>-0000.qoi`. [Clip names and staging](../src/shot_fungal.zig)

Encode the frames with FFmpeg.

```
ffmpeg -framerate 30 -i shots/clip-whip-%04d.qoi -c:v libx264 -crf 18 -pix_fmt yuv420p shots/whip.mp4
```

### Reading the benchmark

Keep the default run for comparisons. Both benchmark commands stream timings. `run.cmd` prints only on failure.

After warmup, add mean simulation and draw times. Draw includes graphics completion and excludes buffer swap. The [benchmark](../src/bench.zig) checks scenario means against budget and reports worst frame and final editor drag bake separately.

Verify simulation advances after the event. First-time tips pause play, so benchmarks mark them seen. Close encounters need always-active spawns. Crowd skips maps where no Pib spots the hero. Pursuit skips maps without active foes.

### Frame watch

**Debug → Frame watch** logs slow frames, uneven ticks and F8 marks to `frame-watch-*.log` in checkout `shots/` or Wanderer app data. Its GPU intervals can include idle time. The log omits zero event counts. For example, see the [Toad mesh check](CREATURES.md#spend-detail-where-it-moves). [Frame watch](../src/frame_watch.zig)
