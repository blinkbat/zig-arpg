# AGENTS.md — Wanderer

Read [Feeling and discovery](docs/DISCOVERY.md) before changing player-facing design, encounters, exploration or UI. Trust the player to discover tactics through the world and the consequences of their choices. Keep boss bars free of hints and preserve the player's target.

A lock the player can’t open yet is a question to remember, so never put its key nearby or add pickups, chests, foes or routes to David’s maps unless he asks for that exact thing. Report what is missing. [Locks and keys](docs/DISCOVERY.md#a-lock-the-player-remembers)

Before editing map data, placement, editor or surface code, ponds or foes, read the relevant guide. [Project and controls](README.md) · [Maps and editor](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) · [Foes](docs/FOES.md) · [Bosses](docs/BOSSES.md)

Follow the [UI wording guide](docs/UI_COPY.md) for every on-screen text change and check control prompts on every supported input device.

Reuse existing helpers and prefer code without comments. Ask before making product or design decisions. Commit, push or branch only when asked. Document behavior and keep tuning values in code.

## Build and verify

- If [cache cleanup](docs/VERIFY.md#local-cache) is needed, run `python -B tools/build_cache.py --prune` while builds and tests are idle, before final verification. Pruning clears Zig’s build records even when it removes nothing. After verification, omit `--prune` so `run.cmd` can reuse the verified build.
- Keep `watch.cmd` running in the background while editing and read its latest output after each edit. Then check, test and install. Before ending the turn, stop the watcher you started and its child processes with `taskkill /T /F /PID <root>`. Verify CPU-only on David's desktop unless he requests GPU use. Leave interactive play to the owner. [Verification](docs/VERIFY.md)
- Assert measurable behavior and list each new file with tests in `main.zig`'s `test {}` block. Use fixtures for experiments and reserve captures for new visuals. Never build an autoplay bot to judge balance or difficulty.
- Preserve `.gitattributes` line endings. Keep raylib audio disabled.
- Move owned fog buffers when parking a map and clone them for independent captures. Hoist computed grid indices or index through a pointer to avoid array copies. Index large `BoundedArray`s through `constSlice()` because `get` takes them by value.

## Maps and editor

- Keep test maps in `worlds/test/test_<name>.world`. Use the bare `test_<name>` in map links. Restart `watch.cmd` when adding, moving or removing bundled maps.
- Mutate maps through `Editor` and invalidate live state with `changes`. Bank selection with `beginGesture`, commit with `endGesture` and restore refused edits with `cancelGesture`. Group shared Look edits with `changeLooks` and `bankLooks`.
- Use `Ground.seat` for placement, including lift and floating draft. Use the exact quarter turns of `masonry.Turn` for ruin collision, sight and strikes on axis-aligned maps.
- After posing, keep trunk nodes below body height inside the octagonal foot for collision, pursuit and sight. Use `Tree.pose` for live and baked crowns. Preserve seeded tuft blade sequences across blade counts.
- Give every prop and every decor type its own Look slot and isolated preview, always. Never edit or group different types through one shared Look. `wardrobe.Model.of` refuses to compile a prop or decor kind without its own model. List crystals, loot, doors, crossings, fires, arrow targets and anything else the hero acts on under Interactables, never Props, Decor or Ground. [Look slots](docs/MAP_EDITOR.md#cave-formations)
- Give each mushroom type its own Generator. Keep cap, stem and gill controls independent where those parts exist. [Mushrooms](docs/MAP_EDITOR.md#mushrooms)
- Give new `Looks` fields bundled defaults. Generator field order drives the UI. Per-placement recipe field and option names belong to the map format. [Map schema and Look storage](docs/MAP_EDITOR.md)

## Rendering

- Use Wanderer’s existing HUD borders for decorative frames. Call `hud.borderedPanel`, `hud.panelBorder` or `hud.smallBorder`. Keep the skill tree’s own border. [HUD frames](docs/UI_COPY.md#hud-frames)
- Never use black in the artwork. Choose a deep hue for the darkest details, including pupils, mouths and folds. Let light and view direction produce shine. Never paint highlights or stick bright geometry on a model to imitate reflections.
- Build every model for the in-game view. Judge silhouette, parts and colors in a play-camera capture at play zoom before close-ups. Match [Amphis](docs/CREATURES.md#toad-studies) for character and weight, [Neruj](docs/CREATURES.md#neruj-in-stride) for balance and overlapping motion, and the [Twinned Centipede](docs/CREATURES.md#bite-or-charge) for distinct tells on a small body. Keep the [Toad benchmark for boss fights](docs/BOSSES.md#what-the-toad-teaches).
- For every foe, check [animation coverage](docs/CREATURES.md#animation-coverage) from rest through death, including turns, misses, interruptions and recovery. [Review changed moves and transitions](docs/CREATURES.md#review-a-change) at game speed and frame by frame. Report the [shots](docs/VERIFY.md#creature-shots), tests and any unchecked views.
- Follow [humanoid locomotion and weapon use](docs/HUMANOIDS.md) for bipedal fighters. Check foot plants, weight transfer, opposing arm swing and grip reach during patrol, pursuit and attacks.
- Keep [triangle counts comparable for foes of similar size](docs/CREATURES.md#triangle-counts-by-size). Compare at play zoom and count the complete model, including equipment and membranes.
- Fade elements into and out of view, including spawns, removals and UI effects. Pass sight opacity to models, effects, lights and shadows. Cull at zero and verify one intermediate frame in each direction.
- Use broad, flat-shaded facets with stable variation in shape, proportions, color and texture scale. Use brown earth for cliffs and stone for ruins. Register each fast swing with the shared swipe trail. [Foe poses and strikes](docs/FOES.md#shape-and-combat)
- Call `Renderer.dropCachedShadows` when static geometry changes. Preserve `grove.Batch` item order for contiguous visibility draws.
- Index the shader's `mapData` rows through `lighting_map.MapRow`. Use an identity surface transform for baked geometry and explicit transforms for live meshes and falling boulders. `stone_art.stoneUV` packs fog position and variation. Keep `layer_fragment` reads unrolled for GLSL 330 constant sampler indices.
- Give new plant geometry a `Vertex.arm`, zero where it is held and growing toward the tip, so wind moves it. Keep `arm` independent of tree scale. Plants rooted in the ground also need `Vertex.stem`, the offset from their own root, so footsteps lay them over. Scenery sinks set it through `stand`. Light and shadows use the resting shape. [Foliage motion](src/foliage.zig)
- Preserve water pass order and original panel pixel cuts. [Water rendering](docs/WATER.md#rendering) · [Panel previews](docs/VERIFY.md#panel-previews)
