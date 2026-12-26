# Equipment and controls review

## What to borrow

- [Dark Souls Remastered](https://www.fromsoftware.jp/manual/darksoulsremastered/win/menu2.html) distinguishes slot navigation, change, removal and inspection. Browsing should be safe even when an item is already in another slot.
- [Dark Souls III](https://www.fromsoftware.jp/manual/darksouls3/win/menu1.html) puts the operation guide alongside equipment and status. Keep the destination visible while choosing an eligible item. The [starter guide](https://d1vtv52f4vjbmu.cloudfront.net/manuals/darksouls3/goty/ps4/DarkSouls3Goty_PS4_StarterGuide_GBQS.pdf#page=8) also shows why it matters which hand holds a weapon.
- [Elden Ring](https://www.fromsoftware.jp/manual/eldenring/ps4/mainmenu1.html) separates body slot, item details and character status. Give the item a fixed reading position. Only include numbers that can be traced to Wanderer's combat rules.
- [Xbox navigation](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/112) and [focus](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/113). Cover labels and press a direction. The frame should reach a visible neighbor. Uncover them and check each hand reads as a pair. The frame marks focus. The HUD shows held items.
- [Steam Input glyphs](https://partner.steamgames.com/doc/features/steam_controller/getting_started_for_devs?language=english). Use the binding and last input device. Switch devices without moving focus. Check [size](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/101) and [contrast](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/102) on the actual backing.

## Where the old interaction broke down

Cycling equipment applied every preview. Passing over a unique sword could empty the other hand. Scattered bindings also went stale when focus moved between controls. Keep previews reversible and [commands with the active layer](UI_COPY.md#actions-and-controls).

## Findings from integration

- [`State.updateCharacter`](../src/menu.zig) gives Escape to a nested choice first. Only closing the Tome with Escape sets the pause menu as return destination.
- Group hand pairs with a wider gap between hands. Keep headings closer to their own tiles, picker spacing even and hit rectangles identical to drawn ones. Use large silhouettes with distinct grips and heads. Enlarging HUD glyphs lost detail.
- Show weapon names on slot tiles and grip in details. The [item grid](../src/item_grid.zig) shows icons alone, with the name in the details. Open it on the equipped piece and rest focus only on filled cells. Preview a unique weapon’s source slot and compare equipped and proposed damage to the nearest tenth. Use the word `to` between values. In the data font an arrow looked like a greater-than sign. [Check moves](../src/equipment_view.zig) against `withWeapon` and `damage`, especially left sword priority over guard.
- The character panel replaces the playtest HUD. [Script preview](../src/editor_script.zig) must restore choice arrows in `Workspace.update` after the editor filters movement keys.
- Reserve [`commandBar`](../src/editor_ui.zig) space apart from status measurements. Exclude it from map clicks, clamp context menus above it and keep branch labels clear of its separator.

## Keeping the controls consistent

- [`drawHints`](../src/editor_panel.zig) must share the input routing predicate. Location owns input even before the first point.
- [`push`](../src/command_row.zig) can fill the buffer before width measurement. Insert essentials first, narrow gaps and drop trailing pairs to stay on one line.
- Use one decision for button, footer, handler and blocked reason, as in [`NodeAction.forNode`](../src/character_view.zig).
- Separate [`itemIndex`](../src/equipment_view.zig) order from item IDs. A lone Wand comes first. Preview and combat share hand priority. The full-access mask grants every weapon and permits duplicates. Review save compatibility with any inventory changes.

## Performance findings

- Eleven equipment slots and a grid of twenty cells fit without a cache that would need invalidation at each unlock. The command row measures entries in order without heap allocation.
- Separate [death and area title targets](../src/lighting.zig) avoid framebuffer replacement during overlapping fades. [`drawLootNotices`](../src/hud_loot.zig) skips empty queues. Compute the passive action once for both label and footer.
- Up to 262,144 cells can be selected. [`trackCells`](../src/editor.zig) hashes on change. Reuse ordered box results. For uncurved orthographic views, narrow rows by screen X before projection. Keep the full scan for curved views.
- Skip idle [Script picker](../src/editor_script.zig) input lists. Compare [Look drafts](../src/editor_session.zig) only for gestures that can change them.
- Keep the Tome live. Direct frames retain UI and world shaders use elapsed time. Measure passive lighting transitions, checkpoint readback and Warp map baking before changing rendering, saving or loading.

## Regression coverage

| Interaction | What should stay true |
| --- | --- |
| [Cancel a preview](../src/menu.zig), test "canceling an equipment preview with Escape preserves the Tome return screen" | Escape, then closing the Tome, returns to play. |
| [Change gear during a charge](../src/character_view.zig), test "an equipment edit keeps a drawn bow equipped through release" | The shot finishes with the bow. |
| [Edit one weapon](../src/equipment_view.zig), test "choosing a slot edits that weapon without switching hands" | Editing the second right-hand slot leaves both held weapons alone. |
| [Wear armor](../src/equipment_view.zig), test "found armor goes on and comes off through its own slot, and the preview matches the result" | Each slot offers only its own pieces and the previewed total is the one you get. |
| [Preview damage](../src/equipment_view.zig), test "equipment previews use the same damage as each attack" | Check both attacks against the combat calculation before rounding for display. |
| [Change the left hand](../src/equipment_view.zig), test "off-hand damage comparisons reflect the heavy attack available on each loadout" | Compare only attacks available with the selected gear. |
| [Inspect the grid](../src/equipment_view.zig), test "hand pairs have a wider gap and headings clear the previous row" | Hand pairs, row headings and ring numerals stay legible. |
| [Change input device](../src/command_row.zig), test "command glyphs follow the active device and keep the same action" | The glyph changes and the verb stays the same. |
| [Fill the footer](../src/command_row.zig), test "a full row preserves higher priority commands" | Earlier actions survive. Test the measured width as well as buffer capacity. |
| [Open a list](../src/editor_ui.zig), `listCommands` | Empty lists keep Back. Lists with results add Browse and the applicable verb. |
| [Undo and Redo together](../src/editor.zig), `Editor.stepHistory` | Redo takes precedence in the map and Script. |
| [Drag a selection box](../src/editor_box.zig), test "box selection keeps the exact projected cells across camera rotations and curved views" | Selection matches the full projection scan, including under a curved filter. |

## Review routine

Repeat with no unlocks, one item and all items. Inspect, cancel, reopen and confirm. Try moving between hands, a two-handed conflict, an empty slot, the last partial row and a charged shot. Check consequences before confirming and HUD and save data afterward.

At reference and scaled sizes, verify pointer hit areas. Test a nested picker with keyboard, mouse and controller. Only the top layer shows commands. A stationary pointer leaves keyboard focus alone. Back must survive the longest row at minimum width.
