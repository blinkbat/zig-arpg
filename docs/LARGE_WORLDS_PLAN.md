# Large worlds plan

Support 512 × 512 maps first, then 1024 × 1024, with continuous walking and no loading screens. `worlds/start.world` stays untouched. All work uses generated fixtures until David chooses to expand it.

All ten steps are built, and floors go up to 1024 m. The sections below keep the plan as written. [Map storage](MAP_EDITOR.md) · [Build and verify](VERIFY.md)

## Status

The 2026-12-30 measurements used a 256 m start map. The [CPU-only probe](VERIFY.md#game-captures-and-timing) starts at the bundled map’s own size, then tests [larger floors](../src/large_worlds.zig) with empty ground or copies of that map. Compare rows only when the starting size and content match. Other work was running, so treat small differences as noise.

| | 256 | 512 filled | 1024 empty | 1024 filled |
| --- | --- | --- | --- | --- |
| Foes | 131 | 521 | 131 | 2,081 |
| Quiet tick, median | 0.06 ms | 0.32 ms | 0.07 ms | 1.18 ms |
| Fight tick, median | 0.70 ms | 1.14 ms | 0.85 ms | 2.09 ms |
| Map load without meshes | 36 ms | 197 ms | 156 ms | 687 ms |
| Simulation memory | 38 MB | 55 MB | 129 MB | 204 MB |

**Not met**

- **Tick within 10% of 256.** A filled 1024 m floor adds about 1.4 ms to a fight tick. Two thousand foes would each have to finish in about 35 ns, which every foe ticking everywhere rules out.
- **Identical geometry at 256.** The skirt around the floor is now cut at chunk edges, so its foot can move by about 5 cm.

**Not run**

- `bench.cmd` and its sprint across a filled 1024 m floor need the GPU. Upload hitches and frame time are unmeasured until then.

**Changed from the plan**

- **Cell indices.** Cells keep the same index on every map, counted from the middle of the world, and storage covers only what a map uses. Growing a floor moves nothing.
- **Resting foes.** A waiting foe skips turns that would only shorten its wait. Tests compare the whole game with and without this on every tick. [Rest](../src/foe_rest.zig)
- **Pathfinding window.** Searches reach 200 m from the goal. The longest detour on the shipped maps strays 196 m.

## What scales today

Measured on 2026-12-30 with a ReleaseFast CPU probe in a scratch copy, using the start map's content. The 1024 column sets `terrain_grid.side` to 2048 and widens the floor with empty ground. Other builds were running, so treat small timing differences as noise.

| | 256 map | 1024 map |
| --- | --- | --- |
| Tick and reveal, median | 0.74 ms | 0.77 ms |
| Map load without meshes | 30 ms | 86 ms |
| `Arena` | 47 MB | 526 MB |
| Fog, one copy | 16 MB | 256 MB |

Area alone barely affects the simulation. Memory and content do.

| Content cost | Now | At 16 times the content |
| --- | --- | --- |
| Scenery vertices | 172 MB | 2.7 GB of GPU memory |
| Scenery mesh build, one thread | 0.6 s | about 10 s |
| `advanceFoes`, idle Pibs | 0.16 ms for 256, 0.79 ms for 512 | about 12 ms for 2,048 |

The last column is extrapolated. Foe cost grows about fivefold per doubling because `spaceFoe` compares every pair.

### Limits hit before performance

- **Fog has three map-sized copies**, not one: `Vision.pixels`, `TerrainFade.pixels` and the GPU mask. That is 192 MB at 512, 769 MB at 1024 and 3 GB at 2048. Each parked map also keeps its own `Vision`.
- **Texture width.** The fog mask is 16,388 pixels wide at 2048, just over the 16,384 limit on many GPUs.
- **Placement caps are per map.** The start map already uses 131 of 256 foe spawns, 142 of 512 fires and 29 of 127 ladders. `LadderId` is an `i8`.
- **Plants lose their spatial index** above 8,192 and fall back to a full scan. [Layout](../src/arena_layout.zig)
- **`Routes.distances`** stores waypoints × foe slots. It is 6 MB now and would be about 380 MB with 16 times the waypoints and 2,048 slots.
- **Map files** stop at 8 MB. The start map is 0.56 MB, so 16 times the content is about 9 MB.
- **Fixed storage.** `Arena` has a 48 MB test budget and uses 47. A default `World` would grow from 1.3 to 20 MB, and the source has about 400 `World{}` literals. Debug test binaries already have to stay under 2 GB.
- **Saved exploration** uses fog-grid indices, and map rows use grid indices. Both shift when the grid grows.

## Design

**Keep simulation data resident and stream only what is drawn.** At 1024, terrain cells take about 118 MB per `Ground`, which is affordable. Collision, placements, foes and progress are then always present, so nothing can be reached before it loads.

| Data | Where it lives |
| --- | --- |
| Terrain cells, collision, placements, foes, progress | Whole map, sized to its floor |
| Scenery, cliff and water meshes | Chunks near the camera, in a bounded cache |
| Live fog, terrain fade and ground textures | Fixed windows that follow the camera |
| Explored ground | Compact chunks for the whole map |
| Terrain pathfinding | Fixed window around the hero |

Chunks are 32 × 32 m, aligned to the world origin. Today's ground chunks start at the floor's corner, so resizing a map would move every boundary.

## Steps

Each step lands separately, leaves 256 maps playing the same and passes every existing test.

### 1. Fixtures and probes

- Generate fixtures in code: one fixed play area with empty surroundings, and the same area with surroundings filled at the start map's density. The first isolates area and the second isolates content.
- Keep a CPU probe for tick time, load time, mesh build time, foe scaling and storage per system.
- Extend `bench.zig` with a long straight run that reports the worst frame. Run it only when David asks for GPU use.

### 2. Size storage to the map

- Replace the compile-time `side` with extents held by each map. Allocate `Grid`, `Ground`, relief, `Paths`, `Regions` and fog from them.
- Add map version 10 with rows relative to the map's own grid. Read version 9 rows as 512 wide and centered, as version 4 did for 128. Raise the file limit.
- Add a save version that stores exploration in world-aligned chunks. Convert old bounds by their world position.
- Test that every bundled map and an old save keep identical coordinates, collision and explored ground.

This comes first because larger fixtures cannot load without it, and because raising the constant breaks the storage budgets.

### 3. Remove caps and quadratic costs

- Size placement lists, buckets and foe slots to the map. Widen `LadderId`.
- Find foe neighbors through a grid, visiting pairs in today's index order so results stay identical.
- Bound the `Routes` goal cache by recently used goals instead of foe slots.
- Always index plants.
- Make breakable, gate and boulder changes update nearby collision and waypoints only.

### 4. Chunk the scenery

This is the largest gain. [Scenery](../src/grove.zig) is one batch per kind for the whole map, so culling scans every item and any edit rebuilds the kind.

- Split batches by chunk and query visible chunks directly for the scene, shadow and reflection passes.
- Build a chunk from its placements plus a neighbor margin, as the cliff chunks do. Test that neighbors built in either order match a whole-map build.
- Assign each object to the chunk holding its origin and cull by its full bounds, so wide crowns, bridges and wrecks never vanish at an edge.
- Preserve item order inside a chunk, and call `dropCachedShadows` when a chunk entering the shadow range changes static geometry.

### 5. Stream meshes

- Build on background threads and upload on the main thread. [`workers.zig`](../src/workers.zig) only splits work the frame waits for, so add a job queue beside it. The editor's `Bake` already shows the pattern of building on a worker and swapping on the main thread.
- Remove shared mutable state from the ground mesh path first, including `canvas` and `ground_chunks`.
- A start map chunk averages 9.5 ms to build and 2.7 MB to upload. Budget upload bytes per frame and split large chunks.
- Load a ring derived from camera and shadow reach, with a wider release distance so pacing across an edge does not reload. Order requests by distance and heading.
- Finish the arrival ring while the travel curtain is closed. If a visible chunk is ever late, build it immediately and record the hitch.

### 6. Windowed fog and ground textures

- Size the fog window to the camera's view plus shadows, not only sight range, because explored ground stays visible beyond it.
- Wrap the window as it moves and fill only the rows and columns that enter, from explored chunks.
- Give the ground texture the same treatment. It is about 170 MB on each of CPU and GPU at 1024.
- Convert world positions to window positions in one shader function. Stone packs its fog position in its UVs, so decode that to world space first.
- Compare fades, sight and explored ground with whole-map results at 256.

### 7. Chunk the water

- Split the single water mesh by chunk. Preserve pass order, reflections, waterfalls and [original pixel cuts](WATER.md#rendering).

### 8. Windowed pathfinding

- Limit `Paths` and `Regions` to a window around the hero. At 1024 they would otherwise use 265 MB.
- Skip a chunk graph for long routes. Foes turn back once the hero stays 18 m from their home, and block detours already stop at 72 m.
- Measure the longest detour foes take on current maps and set the window above it.

### 9. Editor at scale

- Refresh layout, seats and terrain only in chunks an edit touches. Undo already stores individual cells.
- Draw distant chunks as simplified terrain when zoomed out.
- Test copy, paste, box selection, area borders and floor resizing across chunk edges.

### 10. Raise the limit

- **512** after steps 1 to 5. Fog costs 192 MB there, which can wait.
- **1024** after steps 6 to 9.
- **2048** stays a storage stress test. No release depends on it.

## Removed from the first draft

- **Active, nearby and distant foe tiers.** Fixing the pair scan solves the measured cost. Slower updates would change wandering, regrouping and the [Murkwater Corruptor](FOES.md), which pumps at any distance.
- **Streaming collision and terrain data.** It saves memory that 1024 maps don't need and adds the risk of falling through the world.
- **Sparse terrain chunks.** Storage sized to the map is enough at 1024.
- **Local undo.** It already works that way.
- **“Less than 5% more simulation time” with empty surroundings.** The current game already passes it, so it would prove nothing.

## Acceptance

- With surroundings filled at start map density, median tick time at 1024 is within 10% of 256 for the same nearby fight.
- Mesh, fog window, ground texture and pathfinding memory are the same at 512 and 1024.
- Walking the full map creates no late visible chunk. With GPU use approved, the straight run stays within the frame budget at its worst frame.
- Chunked and whole-map builds produce identical geometry at 256, including cliffs, water, bridges and foliage at chunk edges.
- A replay on each existing map ends in the same state before and after steps 3 to 8.
- Old maps and saves keep coordinates, explored ground, defeated bosses, opened chests and collected items.

## David decides

- **Pursuit limit.** A foe stands still when its only route leaves the search window. No detour on current maps does.
