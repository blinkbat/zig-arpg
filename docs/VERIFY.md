# Build and verify

Run `.\check.cmd` while editing to check the executable and tests without generating binaries. For final verification, run all three targets in one build graph.

```powershell
.\build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev --summary all
```

The alternate prefix preserves the normal install. CI uses ReleaseSafe and pinned Zig. For focused Debug tests, use `-Dtest-filter=<substring>` because the full Debug test binary can exceed the Windows executable size limit. [Build targets](../build.zig) · [CI workflow](../.github/workflows/check.yml)

## Shader checks

GLSL compiles at renderer startup. For a windowless Windows check, use an ANGLE EGL pbuffer with SwiftShader Vulkan. Rider's bundled JCEF supplies `libEGL.dll`, `libGLESv2.dll` and `vk_swiftshader_icd.json`.

1. Set `VK_ICD_FILENAMES` to the SwiftShader manifest for the probe. Request ANGLE Vulkan and the SwiftShader device. Confirm `GL_RENDERER` reports SwiftShader.
2. Compile and link the assembled pair. For water, extract null-terminated GLSL beginning at `#version 330` from the installed executable. Adapt the probe copy to GLSL ES 3.10 with precision declarations and desktop uniform defaults.
3. Draw known color and depth samples above and below water offscreen. Compare a waterline reference to its mirrored world position across pond elevations and camera angles, including overhead and grazing views.

Report the probe as a software check of the adapted shader. Use a game capture for desktop OpenGL output or a benchmark for frame cost. [Shader assembly](../src/lighting.zig) · [Water rendering](WATER.md#rendering)

### Shadow specks

Check caster meshes and sampling separately. The raised-caster fixture covers foliage against a tall pier and a tilted boulder on flat ground and beside a cliff. Inspect exposed undersides and trailing shadows in morning, afternoon and lantern-lit night captures. Each edge of a closed rock mesh has two faces with opposite winding along that edge. [Capture fixture](../src/shot.zig) · [Rock mesh tests](../src/scenery.zig)

Use the snag fixture to check continuous thin-branch shadows for upright and leaning snags from early morning through noon. The sun filter blends contact and soft shadows using interpolated blocker coverage. [Snag capture](../src/shot.zig) · [Sun shadow filter](../src/surface.frag)

Probe a lit face at grazing angles with and without a lantern blocker. Each tap needs receiver-plane depth at its texel. Shared center depth can cause self-shadow specks. During fades, verify proportional depth coverage at partial visibility and no depth writes at zero. [Lantern sampling](../src/surface.frag) · [Fade depth check](../src/lighting.zig)

## Panel previews

Panel PNGs come from `zig-roguelike-scratch/assets/ui/`. For slice coordinates, see the sibling's `raster.frame` in `src/gfx/raster.zig`. Compare PNGs with `Get-FileHash` when either copy changes. Wanderer snaps to screen pixels, keeps native-size corners, crops the last rail repeat and leaves the backing visible at the center.

For CPU previews, compare positioned pixels to the original slices at compact and large sizes, including scaled UI. Label the result as a static preview. [Panel renderer](../src/hud_art.zig)

## Game captures and timing

Verify CPU-only on David's desktop unless he requests GPU use. Hidden raylib modes can activate the NVIDIA overlay.

For a software OpenGL capture, place Mesa's `opengl32.dll` and `libgallium_wgl.dll` beside a temporary game executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for the process. Run on a separate Windows desktop without switching to it and confirm `llvmpipe` in the renderer log. A full `--shot` run takes minutes, so wait for the process to exit rather than for one image. Its exit code also checks capture scene setup, which no unit test covers. Software frame times measure the rasterizer, so benchmark on the GPU. [Mesa for Windows](https://github.com/pal1000/mesa-dist-win/)

- `shot.cmd` writes game, model and editor captures to `shots/`. `.\run.cmd -- --ground-examples` generates terrain and brush scenes.
- `bench.cmd` covers gameplay on a fixture and the bundled start map, plus editor dragging and sculpting. Keep both maps in the default run. Mean frame cost includes graphics completion and excludes buffer swap. `.\run.cmd -- --bench --map worlds/test_terrain.world` selects a gameplay map. `--map` also works in normal play. Use only one of `--shot`, `--bench` and `--ground-examples`. [Benchmark](../src/bench.zig) · [Argument handling](../src/main.zig)
- Verify simulation advances after the benchmarked event. The gameplay benchmark marks the close-enemy and first-hit tips as seen. The regression takes a real Pib hit and checks that the next tick advances time. [Benchmark regression](../src/bench.zig)
- **Debug → Frame watch** logs slow frames, uneven ticks and F8 marks to `frame-watch-*.log` in checkout `shots/` or Wanderer app data. It reports stage CPU time and available GPU intervals, which can include idle time. **Frame timing** shows FPS and frame time, plus history and the number of captures written when the watch is on. [Frame watch](../src/frame_watch.zig)
