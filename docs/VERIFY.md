# Build and verify

Keep `.\watch.cmd` running while editing. It re-checks the game and tests on every save and reports type errors within a second. The first pass takes about as long as `.\check.cmd`. Zig 0.14.1's incremental mode is experimental and can't build an executable, so confirm with `.\check.cmd` before testing. For final verification, run all three targets in one build graph.

```powershell
.\build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev --summary all
```

The alternate prefix preserves the normal install. CI uses ReleaseSafe and pinned Zig. For focused Debug tests, use a substring of a test name. The full Debug test binary can exceed the Windows executable size limit. [Build targets](../build.zig) · [CI workflow](../.github/workflows/check.yml)

For example, run this [Toad test](../src/toad_test.zig) to check tracking, commitment and recoil against a moving hero. Quote the whole filter when the name includes spaces.

```powershell
.\test.cmd "-Dtest-filter=Toad tracks a crossing hero" --summary all
```

When `run.cmd` exits with an error, it prints the game’s output and retains the launch log in the Windows temp folder.

## Playtest builds

Every push to `main`, including a merge, starts [Check](../.github/workflows/check.yml). After the Windows checks and tests pass, three jobs build and upload versioned archives. For a one-off build, choose **Actions → Check → Run workflow** and select a branch. Pull requests alone do not upload builds.

Open the run summary and download the matching file under **Artifacts** within 14 days. Send that archive to the tester. Extract it outside the source checkout so the game uses its embedded maps and per-user data. The tester needs OpenGL 3.3 and no build tools.

| Archive suffix | How to play |
| --- | --- |
| `windows-x86_64.zip` | Open the extracted `.exe` on 64-bit Windows. |
| `macos-universal.zip` | Open the `.app` on Apple Silicon or Intel, macOS 11 or newer. CI signs the bundle ad hoc. It is not notarized. |
| `linux-x86_64.tar.gz` | Extract with `tar -xzf` and run `./wanderer` in the extracted folder. Requires glibc 2.31 or newer and X11 or XWayland. |

For example, `Wanderer-v0.1.0-build42.1-3aaa5f871e-windows-x86_64.zip` identifies the version in `build.zig.zon`, workflow run 42, attempt 1 and the first ten characters of the commit. The build name also appears in `Play.txt` for bug reports. Local builds use a UTC timestamp and add `-dirty` for working changes.

### Local packaging

Use Git, Python 3.9+ and Zig 0.14.1. Run `python -B tools/test_playtest.py` to check archive layout and naming with fixtures before building the actual packages. Run `.\playtest.cmd` on Windows or `python3 tools/playtest.py` elsewhere. Append `windows`, `macos` or `linux` for one platform. Archives go in `zig-out/playtest/`. Only a Mac host runs `codesign` and verifies the bundle. Windows packages are unsigned.

For Linux builds on Ubuntu x86-64, install the development packages from the workflow.

```sh
sudo apt-get install libgl-dev libglx-dev libx11-dev libxcursor-dev libxext-dev \
  libxfixes-dev libxi-dev libxinerama-dev libxrandr-dev libxrender-dev
```

Cross-building Linux uses the x86-64 Linux headers under `../.zigtoolchain/linux-x86_64/include` and shared libraries under its `lib` directory. Supply another location with `--linux-prefix PATH`. The Windows and Mac targets need no Linux files.

## Simulation refactors

The [replay test](../src/replay.zig) feeds generated input to the standard, Centipede and Mother Lantern fixtures twice and fails on the first tick with a different state fingerprint. Use [Toad combat tests](../src/toad_test.zig) for his encounter. Seed any new source of randomness in `replay.record`.

To confirm a refactor leaves play unchanged, record traces with the old and new code and compare them tick by tick. Grouping fields into a struct keeps the fingerprint when the field order stays the same. Discard the traces afterwards, since tuning changes them.

## Shader checks

GLSL compiles at renderer startup. For a windowless Windows check, use an ANGLE EGL pbuffer with SwiftShader Vulkan. Rider's bundled JCEF supplies `libEGL.dll`, `libGLESv2.dll` and `vk_swiftshader_icd.json`.

The `MapRow` entries in `mapData` include pickup, crystal, firefly, foe glow and location lights, plus wading wakes. The shader reads the active entries from those rows to keep the fragment uniform count low on NVIDIA's OpenGL 3.3 driver. [Map texture layout](../src/lighting_map.zig) · [Surface shader](../src/surface.frag)

1. Set `VK_ICD_FILENAMES` to the SwiftShader manifest for the probe. Request ANGLE Vulkan and the SwiftShader device. Confirm `GL_RENDERER` reports SwiftShader.
2. Compile and link the assembled pair. For water, extract null-terminated GLSL beginning at `#version 330` from the installed executable. Adapt the probe copy to GLSL ES 3.10 with precision declarations and desktop uniform defaults.
3. Draw known color and depth samples above and below water offscreen. Compare a waterline reference to its mirrored world position across pond elevations and camera angles, including overhead and grazing views.

Report the probe as a software check of the adapted shader. Use a game capture for desktop OpenGL output or a benchmark for frame cost. [Shader assembly](../src/lighting.zig) · [Water rendering](WATER.md#rendering)

### Pixel shimmer

The window requests 4× multisampling. Filtered world views use a separate 4× color and depth buffer at the chosen raster size. Resolve both into the film textures before presentation so a paused scene can still switch depth blur on. If the framebuffer is unavailable, draw directly into the film textures. Hard Pixel always draws directly, so every scene pixel shows one surface. The Pixel grid, HUD and menu graphics keep their own sampling. [Scene buffers](../src/render_target.zig) · [Lens and edge check](../src/shot_check.zig)

For a motion comparison, freeze time, weather and poses in the grove fixture. Move the play camera and target together along camera right in eight equal steps covering one scene pixel. Its width in metres is the orthographic view height divided by the scene raster height at the window aspect. Compare the same preset and resolution before and after. Count large frame-to-frame brightness jumps and inspect thin branches, grass, weapon edges and patterned surfaces. Check Original, Default and Pixel. At distant zoom, ink patterns should converge to their own average color. [Material sampling](../src/hero_material.glsl)

For Original on Windows llvmpipe, resolve the window color into a texture before measuring it, as in `Screen.retainDirect`. With four window samples, reading the window directly returned black for a half-covered white edge. Reading the resolved texture returned 128. Filtered scenes already resolve before presentation.

### Shadow specks

Check caster meshes and sampling separately. In the raised-caster fixture, inspect exposed undersides and trailing shadows in morning, afternoon and lantern-lit night captures. Each edge of a closed rock mesh has two faces with opposite winding along that edge, including the recessed walls of a fracture. Check both damage stages in `boulder-fractures.png` and `boulder-fractures-close.png`. [Capture fixture](../src/shot_ground.zig) · [Rock mesh tests](../src/scenery.zig)

Use the snag fixture to check continuous thin-branch shadows for upright and leaning snags from early morning through noon. [Snag capture](../src/shot_ground.zig) · [Sun shadow filter](../src/surface.frag)

Probe a lit face at grazing angles with and without a lantern blocker. Each tap needs receiver-plane depth at its own texel, since a shared center depth causes self-shadow specks. During fades, verify proportional depth coverage at partial visibility and no depth writes at zero. [Lantern sampling](../src/surface.frag) · [Fade depth check](../src/lighting.zig)

## Panel previews

Panel PNGs come from `zig-roguelike-scratch/assets/ui/`. For slice coordinates, see the sibling's `raster.frame` in `src/gfx/raster.zig`. Compare PNGs with `Get-FileHash` when either copy changes. Wanderer's `hud-border-small.png` intentionally differs: its gold line has no dark pixels beside the corners. Wanderer snaps to screen pixels, keeps native-size corners, crops the last rail repeat and leaves the backing visible at the center. For CPU previews, compare positioned pixels to the original slices at compact and large sizes, including scaled UI, and label the result as a static preview. [Panel renderer](../src/hud_art.zig)

## Editor UI

- **Fields.** Check pencil and chevron shapes, switch positions, typing focus, selection and errors at map and Script scale. Aim for [3 to 1 contrast for control boundaries](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html). Check that long names leave room for icons and the unsaved marker. In a Script picker, filter to several results, navigate, cancel and reopen. Confirm a result, undo it and check the save message in the footer. [W3C combobox keyboard guidance](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/#keyboardinteraction)

- **Readability.** Use the color pairs in [editor_ui.zig](../src/editor_ui.zig). Check neutral, selected, warning, muted and hover states in both sidebars, Script and dialogs. The editor tests use the [W3C small-text contrast threshold](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) of 4.5 to 1 for representative solid pairs. Check translucent hints over bright sand, water and shadow as well. Use a backing that follows the text and fades with it. [Xbox guidance on contrast](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/102)
- **Layout.** Share rectangles between drawing and hit testing. Check the most crowded palette with one object and with **Group transform** visible at the reference size and widescreen. Fit long UTF-8 names before adding the unsaved marker. Keep complete key chords on one line. Check both mouse and controller glyphs where supported.
- **Input.** Start a right drag in a sidebar and cross into the map. Try a small movement before a context click. Drag a dimension slider across the other track and release outside. Only the control that accepted the press should act. Cancel nested prompts one level at a time and verify the draft survives.
- **Lists.** Test empty, one-page and overflowing lists, including an existing choice on the last page. Check arrow repeat, both ends, typing, the wheel and scrollbar clicks. Focus must stay visible. Moving focus must leave the stored value alone. Verify confirmation, cancellation and undo separately. [W3C listbox keyboard guidance](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/#keyboardinteraction)

Use the fixtures in [editor_panel.zig](../src/editor_panel.zig), [editor_tool.zig](../src/editor_tool.zig) and [editor_look.zig](../src/editor_look.zig) for behavior. For visual changes, compare the map, group, water, Favorites, Look and Script captures in [shot.zig](../src/shot.zig).

## Game captures and timing

Use `play_view.cameraFor` and stand the hero beside a new model for scale, as in `captureMotherLantern`. Follow the [creature review](CREATURES.md#review-a-change) for pose and contact, the [HUD review](LANTERN_HUD_PLAN.md) for lock markers and equipment, and the [Toad study](TOAD_MOTION.md#checking-a-change) for motion. `captureRockShapes` shows every rock in both shapes. [Capture fixtures](../src/shot.zig)

[`shot_scene.capture`](../src/shot_scene.zig) starts each screenshot with settled HUD indicators and computes sight using the selected trunk recipes. To check a fade, draw consecutive frames of the same scene.

On David’s active desktop, use [CPU-only checks](../AGENTS.md#build-and-verify). Wait for an explicit GPU request before running `shot.cmd`, `bench.cmd` or hidden raylib modes there. Even a hidden window can activate the NVIDIA overlay. Leave interactive play to the owner.

For a software OpenGL capture, place Mesa's `opengl32.dll` and `libgallium_wgl.dll` beside a temporary game executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for the process. Run on a separate Windows desktop without switching to it and confirm `llvmpipe` in the renderer log. A full `--shot` run takes minutes, so wait for the process to exit rather than for one image. Its exit code also checks capture scene setup, which no unit test covers. Software frame times measure the rasterizer, so benchmark on the GPU. [Mesa for Windows](https://github.com/pal1000/mesa-dist-win/)

Use one mode per run. `--map` works in normal play and with `--bench` only. [Argument handling](../src/main.zig)

| Command | Coverage |
| --- | --- |
| `.\shot.cmd` | Game, model and editor captures in `shots/`. |
| `.\run.cmd -- --ground-examples` | Terrain and brush scenes. |
| `.\bench.cmd` | Default performance check on the fixture and bundled start map, plus editor dragging and sculpting. |
| `.\build.cmd run -Doptimize=ReleaseFast -- --bench --map worlds/test_terrain.world` | Gameplay on one map. Skips the editor and the default map sequence. |

### Reading the benchmark

Keep the default run for comparisons. Both benchmark commands print timings as they run. The `run.cmd` wrapper only prints output on failure.

After warmup, add mean simulation and draw times for the gameplay frame cost. Draw waits for graphics completion and excludes buffer swap. The [benchmark](../src/bench.zig) checks each scenario’s mean against the frame budget. It reports the worst frame and the editor’s final drag bake separately.

Verify simulation advances after the benchmarked event. A first-time tip pauses play, so the gameplay benchmark marks those tips as seen. Close encounters require an always-active spawn. The crowd scenario skips maps where no Pib spots the hero, and pursuit scenarios skip maps with no active foes.

### Frame watch

**Debug → Frame watch** logs slow frames, uneven ticks and F8 marks to `frame-watch-*.log` in checkout `shots/` or Wanderer app data. Its GPU intervals can include idle time. The log omits zero event counts. For example, see the [Toad mesh check](CREATURES.md#spend-detail-where-it-moves). [Frame watch](../src/frame_watch.zig)
