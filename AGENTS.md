# AGENTS.md — Wanderer

Before editing map data, placement, editor or surface code, ponds or foes, read the relevant guide. [Project and controls](README.md) · [Maps and editor](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) · [Foes](docs/FOES.md)

Follow the UI wording guide for every on-screen text change. Review each changed string in context and check control prompts on every supported input device. [UI wording](docs/UI_COPY.md)

Reuse existing helpers and prefer code without comments. Ask before making product or design decisions. Commit, push or branch only when asked. Document behavior and keep tuning values in code.

## Build and verify

- Run `check.cmd` while editing, then check, test and install. Verify CPU-only on David's desktop unless he requests GPU use. Leave interactive play to the owner. [Verification](docs/VERIFY.md)
- Assert measurable behavior and make new inline tests reachable from `main.zig`'s `test {}` block. Use fixtures for experiments and reserve captures for new visuals. Never build an autoplay bot to judge balance or difficulty.
- Use `controls.bindings` and the shared `prompt_text.zig` and `prompt_icon.zig` glyphs for gameplay prompts. Preserve `.gitattributes` line endings. Keep raylib audio disabled.
- Move owned fog buffers when parking a map and clone them for independent captures. Hoist computed grid indices or index through a pointer to avoid array copies. Index large `BoundedArray`s through `constSlice()` because `get` takes them by value.

## Maps and editor

- Mutate maps through `Editor` and invalidate live state with `changes`. Bank selection with `beginGesture`, commit with `endGesture` and restore refused edits with `cancelGesture`. Group shared Look edits with `changeLooks` and `bankLooks`.
- Use `Ground.seat` for placement, including lift and floating draft. Use the exact quarter turns of `masonry.Turn` for ruin collision, sight and strikes on axis-aligned maps.
- After posing, keep trunk nodes below body height inside the octagonal foot for collision, pursuit and sight. Use `Tree.pose` for live and baked crowns. Preserve seeded tuft blade sequences across blade counts.
- Keep `world.fieldsOf` aligned with Object gauges and give new `Looks` fields bundled defaults. Generator field order drives the UI. Per-placement recipe field and option names belong to the map format. [Map schema and Look storage](docs/MAP_EDITOR.md)

## Rendering

- Fade elements into and out of view, including spawns, removals and UI effects. Pass sight opacity to models, effects, lights and shadows. Cull at zero and verify one intermediate frame in each direction.
- Use broad, flat-shaded facets with stable variation in shape, proportions, color and texture scale. Use brown earth for cliffs and stone for ruins. Register each fast swing with the shared swipe trail. [Foe poses and strikes](docs/FOES.md#shape-and-combat)
- Call `Renderer.dropCachedShadows` when static geometry changes. Preserve `grove.Batch` item order for contiguous visibility draws.
- Match the `mapData` upload to GLSL `MapRow`. Use an identity surface transform for baked geometry and explicit transforms for live meshes and falling boulders. `art.stoneUV` packs fog position and variation. Keep `layer_fragment` reads unrolled for GLSL 330 constant sampler indices.
- Preserve water pass order and original panel pixel cuts. [Water rendering](docs/WATER.md#rendering) · [Panel previews](docs/VERIFY.md#panel-previews)
