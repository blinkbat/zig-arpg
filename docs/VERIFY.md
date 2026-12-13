# Build and verify

Run `.\check.cmd` while editing. It checks the executable and tests without generating binaries. For final verification, check, test and install in one build graph.

```powershell
.\build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev --summary all
```

The alternate prefix keeps the normal installed game available. CI runs the same targets in ReleaseSafe with the pinned Zig version. For focused Debug tests use `-Dtest-filter=<substring>`, since the full Debug test binary can exceed the Windows executable size limit. [Build targets](../build.zig) · [CI workflow](../.github/workflows/check.yml)

## Shader checks

The game embeds GLSL as text and compiles it when the renderer initializes. On Windows, a windowless software check can use an ANGLE EGL pbuffer backed by SwiftShader Vulkan. Rider's bundled JCEF is a verified source for `libEGL.dll`, `libGLESv2.dll` and `vk_swiftshader_icd.json`.

1. Set `VK_ICD_FILENAMES` to the SwiftShader manifest for the probe process. Request the ANGLE Vulkan platform and SwiftShader device. Confirm `GL_RENDERER` reports SwiftShader.
2. Compile and link the assembled shader pair. For water, the installed executable contains null-terminated GLSL beginning with `#version 330`, including definitions assembled by `lighting.zig`. Adapt the probe copy to GLSL ES 3.10 and provide its precision declarations and desktop uniform defaults.
3. Draw a small offscreen scene with known color and depth samples above and below water. Check a waterline reference against its mirrored world position at several pond elevations and camera angles, including directly overhead and grazing angles.

Report the result as a software-rendered check of the adapted shader. Use a game capture or benchmark to verify desktop OpenGL output or frame cost. [Shader assembly](../src/lighting.zig) · [Water rendering](WATER.md#rendering)

### Shadow specks

Check the caster mesh and shadow sampling separately. The raised-caster fixture shows foliage against a tall pier and a tilted boulder on flat ground and beside a cliff. It captures morning, afternoon and night with the lantern lit. Inspect the exposed underside and the shadow behind it. In a closed rock mesh, two faces share every edge and traverse it in opposite directions. [Capture fixture](../src/shot.zig) · [Rock mesh tests](../src/scenery.zig)

The snag fixture captures upright and leaning snags from early morning through noon. Look for continuous shadows from thin branches. The sun filter blends contact and soft shadows using interpolated blocker coverage. [Snag capture](../src/shot.zig) · [Sun shadow filter](../src/surface.frag)

Probe a lit face at grazing angles and again with a blocker between it and the lantern. Each filter tap compares against the receiver plane at that texel. A shared center depth can turn the receiving face into its own blocker and leave specks. When the specks appear during a fade, also check that partly visible fragments write proportional depth coverage and that fully invisible fragments leave no depth behind. [Lantern sampling](../src/surface.frag) · [Fade depth check](../src/lighting.zig)

## Panel previews

The panel assets come from `zig-roguelike-scratch/assets/ui/`. Check the sibling's `raster.frame` in `src/gfx/raster.zig` for its slice coordinates and use `Get-FileHash` to compare the PNGs when either copy changes. Wanderer snaps to screen pixels, keeps the corners at native size, repeats the rails and crops the last repeat. The backing remains visible at the center.

For a CPU-composed preview, compare positioned pixels to the original slices at both compact and large panel sizes, including scaled UI. Label it as a static preview. [Panel renderer](../src/hud_art.zig)

## Game captures and timing

On David's desktop, keep verification CPU-only unless he requests GPU use. Even hidden raylib modes can activate the NVIDIA overlay.

For a software OpenGL game capture, put Mesa's `opengl32.dll` and `libgallium_wgl.dll` beside a temporary copy of the executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for that process. Run it on a separate Windows desktop without switching to it, and confirm the renderer log reports `llvmpipe`. [Mesa for Windows](https://github.com/pal1000/mesa-dist-win/)

- `shot.cmd` writes game, model and editor captures to `shots/`. `.\run.cmd -- --ground-examples` generates its own terrain and brush scenes.
- `bench.cmd` covers fixture gameplay, editor dragging and sculpting, and gameplay on the bundled starting map. Keep both maps in the default run. Timings include graphics completion and exclude buffer swap. The budget uses mean frame cost. `.\run.cmd -- --bench --map worlds/test_terrain.world` runs gameplay scenarios for one map. `--map` also works in normal play. `--shot`, `--bench` and `--ground-examples` are mutually exclusive. [Benchmark](../src/bench.zig) · [Argument handling](../src/main.zig)
- Check that simulation time advances after the event a benchmark is meant to exercise. The gameplay benchmark marks the close-enemy and first-hit tutorials as seen. The regression takes a real Pib hit and checks that the next tick advances game time. [Benchmark regression](../src/bench.zig)
- **Debug → Frame watch** records slow frames, uneven ticks and F8 marks. It writes `frame-watch-*.log` under `shots/` in a checkout or directly in Wanderer's app-data folder. It reports stage CPU time and available GPU timeline intervals, which can include idle time. **Frame timing** shows FPS and frame time, plus a history graph when the watch is enabled. [Frame watch](../src/frame_watch.zig)
