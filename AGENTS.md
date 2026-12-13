# AGENTS.md — Wanderer

Read the relevant guide before editing map data, placement, editor or surface code, ponds, or foes. [Project and controls](README.md) · [Maps and editor](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) · [Foes](docs/FOES.md)

Follow the [UI wording guide](docs/UI_COPY.md) every time you add or change on-screen text. Trust the player and give them only what they need to act and learn. Before finishing any UI text change, review each changed string in context against the guide, including every supported input device for control prompts.

Prefer no code comments and reuse existing helpers. Ask before making product or design decisions. Commit, push or branch only when asked. Describe behavior in docs and comments and leave tuning values to the code.

## Build and verify

- Run `check.cmd` while editing and follow the final check, test and install workflow in the verification guide. Keep verification CPU-only on David's desktop unless he requests GPU use. Leave the interactive game to the owner. [Verification](docs/VERIFY.md)
- Assert measurable behavior in tests. Inline tests in a new module need to be reachable from `main.zig`'s `test {}` block. Use fixtures for experiments and reserve captures for new visuals. Never build an autoplay bot to judge balance or difficulty.
- Use `controls.bindings` for gameplay prompts and the shared `prompt_text.zig` and `prompt_icon.zig` renderers for their glyphs. Preserve the line endings in `.gitattributes`. Raylib audio is disabled. The large executable stack accommodates `Game`'s by-value fog grid.
- Hoist a computed index or index through a pointer when reading a grid-sized array. Zig can otherwise copy the array before evaluating the index. Index a large `BoundedArray` through `constSlice()` because `get` takes it by value.

## Maps and editor

- Keep map mutations in `Editor`. Use `changes` for live invalidation. Bank selection with `beginGesture`, commit with `endGesture` and restore refused edits with `cancelGesture`. Group shared Look edits through `changeLooks` and `bankLooks`.
- Derive placement coordinates from `Ground.seat`, including lift and the draft of floating debris. Keep ruin collision, sight and strikes in the `masonry.Turn` frame. Its exact quarter turns preserve axis-aligned maps.
- Keep the trunk nodes below body height pinned inside the octagonal foot after posing. Collision, pursuit and sight depend on that invariant. Live and baked crowns use the same `Tree.pose`. Preserve seeded tuft blade sequences when the blade count changes.
- Keep `world.fieldsOf` aligned with Object gauges. Give new `Looks` fields bundled defaults for older saves. Generator field order drives the UI, and per-placement recipe field and option names are part of the map format. [Map schema and Look storage](docs/MAP_EDITOR.md)

## Rendering

- Fade elements into and out of view, including spawns, removals and UI effects. Propagate sight opacity through models, effects, lights and shadows. Cull at zero and verify an intermediate frame in both directions.
- Use broad, flat-shaded facets and stable variation of shape, proportions, color and texture scale. Cliff faces are brown earth and built ruins are stone. Register each fast swing with the shared swipe trail. [Foe poses and strikes](docs/FOES.md#shape-and-combat)
- Invalidate the static sun depth with `Renderer.dropCachedShadows` when static geometry changes. Preserve `grove.Batch` item order because visibility draws contiguous vertex runs.
- Keep the `mapData` upload and GLSL `MapRow` layout in sync. The surface model transform is identity for baked geometry. Live meshes and falling boulders set it explicitly. `art.stoneUV` packs the fog position and variation into one UV. GLSL 330 sampler arrays need constant indices, so `layer_fragment` unrolls its reads.
- Preserve the water pass order and the original pixel cuts when working on pond rendering or panel art. [Water rendering](docs/WATER.md#rendering) · [Panel previews](docs/VERIFY.md#panel-previews)
