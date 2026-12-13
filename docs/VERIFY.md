# Build and verify

From the checkout, run `check.cmd` while editing. It checks the executable and tests without code generation. Once the changes settle, run the checks, tests, and ReleaseFast install in one build graph.

```powershell
.\build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev --summary all
```

The alternate prefix writes `zig-out-dev/bin/wanderer.exe` while the installed game is open. This command builds the game without launching it. CI runs the same targets in ReleaseSafe on Windows with the pinned Zig toolchain. Use a `-Dtest-filter` for focused Debug runs because the full Debug test image can exceed the Windows executable size limit. [Build wrapper](../build.cmd) · [CI workflow](../.github/workflows/check.yml)

## Shader checks

The build embeds GLSL as text. A graphics context compiles and links it when the renderer initializes, so a passing Zig build leaves shader compilation unverified. For a windowless CPU check on Windows, use an ANGLE EGL pbuffer with the SwiftShader Vulkan backend. Rider's bundled JCEF is one verified source for `libEGL.dll`, `libGLESv2.dll`, and `vk_swiftshader_icd.json`. A local probe can load those libraries with Python's `ctypes`.

1. Point `VK_ICD_FILENAMES` at the SwiftShader manifest for the probe process. Request ANGLE's Vulkan platform with the SwiftShader device, create an EGL pbuffer, and confirm `glGetString(GL_RENDERER)` reports SwiftShader before drawing.
2. Compile and link the assembled shader pair. For the water pass, use the null-terminated GLSL strings beginning with `#version 330` in the installed executable. They include the definitions assembled by `lighting.zig`. With ANGLE, adapt the probe copy to GLSL ES 3.10, add precision declarations, and supply GLSL 330 uniform defaults through the host when drawing.
3. Exercise the behavior in a small offscreen scene. For water, use known color and depth samples above and below ponds at different elevations. Place a visible reference object at the waterline and check the reflected image against its mirrored world position with a tilted camera. Also check directly overhead and at a grazing angle.

Report these results as software-rendered checks. A GLSL ES link checks the adapted shader on that backend. Desktop OpenGL behavior and frame costs require a game capture or benchmark. [Shader assembly](../src/lighting.zig) · [Water rendering](WATER.md#rendering)

## Panel previews

When reusing a sibling project's art, inspect how it slices and draws the asset. Wanderer's `hud-border*.png` files match the copies in `zig-roguelike-scratch/assets/ui/`. Compare their bytes with `Get-FileHash` when either copy changes. The roguelike's `src/gfx/raster.zig` documents the original cuts through `raster.frame`. Wanderer snaps panel bounds to screen pixels, renders the corners at native size, repeats the rails, and crops the last repeat to fit. The center leaves the paper backing visible. [Panel renderer](../src/hud_art.zig)

For a CPU-composed preview, compare the placed pixel regions against slices of the PNG. Check a compact and a large frame at a scaled UI size. Label the result as a static preview.

## Game captures and timing

On David's desktop, use CPU-only checks unless he explicitly requests a GPU run. The hidden raylib modes can activate the NVIDIA overlay.

For a full gameplay capture with software OpenGL, place Mesa's `opengl32.dll` and `libgallium_wgl.dll` beside a temporary copy of the executable. Set `GALLIUM_DRIVER=llvmpipe` and `LIBGL_ALWAYS_SOFTWARE=true` for that process. Run the hidden capture on a separate Windows desktop created for the process, without switching to it. Confirm the renderer log says `llvmpipe` before using the result. Keep the DLLs local to the temporary copy. [Mesa for Windows](https://github.com/pal1000/mesa-dist-win/)

- `shot.cmd` captures menus, combat, terrain, foes, models, and the editor under `shots/`. Use `.\run.cmd -- --ground-examples` for terrain and brush examples.
- `bench.cmd` measures gameplay on the fixture, editor dragging and sculpting, and gameplay on the bundled starting map. Keep both maps in the default run. Gameplay and editor timings include the graphics finish and end before the buffer swap. The report includes worst frames and uses mean frame cost for its budget check. Use `.\run.cmd -- --bench --map worlds/test_terrain.world` to isolate one map.
- In a game session, **Debug → Frame watch** logs slow frames, uneven simulation ticks, and marks you add with **F8**. It reports per-stage CPU timings and GPU timeline intervals when available. GPU intervals can include idle time between command submissions. `frame_watch.lap` marks stages and `frame_watch.count` records events. Logs go to `shots/frame-watch-*.log` in a checkout, or the corresponding app-data folder for a standalone copy. **Frame timing** shows the current FPS and frame time. With **Frame watch** enabled, it also graphs recent frame times.
