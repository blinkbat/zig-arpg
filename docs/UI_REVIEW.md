# Equipment and controls review

## Rules

### Interaction

- Keep previews reversible. Browsing is safe even when an item is already in another slot.
- Keep [commands with the active layer](UI_COPY.md#actions-and-controls). Only the top layer shows them.
- Use one decision for button, footer, handler and blocked reason, as in [`NodeAction.forNode`](../src/character_view.zig).
- Escape or Select backs out of a nested choice first. If you opened the Tome from play, close it with Escape or Select to open the pause menu, or use the Tome shortcut to return to play. [`State.updateCharacter`](../src/menu.zig)
- Glyphs follow the binding and the last input device. Switching devices never moves focus, and a stationary pointer leaves keyboard focus alone.
- The frame marks focus. The HUD shows held items.
- Only show numbers that trace to Reverie's combat rules. Preview and combat share hand priority, with a left sword over guard. [Check moves](../src/equipment_view.zig) against `withWeapon` and `damage`.
- Keep [`itemIndex`](../src/equipment_view.zig) order separate from item IDs. Review save compatibility with any inventory change.

### Layout

- Hit rectangles match drawn ones. Hand pairs have a wider gap between hands and headings sit closest to their own tiles.
- Use large silhouettes with distinct grips and heads. Enlarged HUD glyphs lose detail.
- Slot tiles show weapon names. In the [item grid](../src/item_grid.zig), only equipped pieces show a slot caption. The grid opens on the equipped piece and rests focus only on filled cells. Item details keep a fixed reading position with the destination slot visible.
- Compare equipped and proposed damage to the nearest tenth, with the word `to` between them. An arrow reads as a greater-than sign in the data font.
- [`push`](../src/command_row.zig) can fill the buffer before width measurement. Insert essentials first, narrow gaps and drop trailing pairs to stay on one line.
- Reserve [`commandBar`](../src/editor_ui.zig) space apart from status measurements, outside map clicks, with context menus clamped above it.

### Editor

- [`drawHints`](../src/editor_panel.zig) shares the input routing predicate. Location owns input even before the first point.
- The character panel replaces the playtest HUD. [Script preview](../src/editor_script.zig) must restore choice arrows in `Workspace.update` after the editor filters movement keys.

### Performance

- Keep the Tome live, with no cache to invalidate at each unlock. Direct frames retain UI and world shaders use elapsed time.
- Keep separate [death and area title targets](../src/lighting.zig) to avoid framebuffer replacement during overlapping fades.
- A box can select every cell on the floor. [`trackCells`](../src/editor.zig) hashes on change. Reuse ordered box results. Narrow rows by screen X before projection in uncurved orthographic views and keep the full scan for curved ones.
- Skip idle Script picker input lists and empty loot queues. Compare [Look drafts](../src/editor_session.zig) only for gestures that can change them.
- Measure passive lighting transitions, checkpoint readback and Warp map baking before changing rendering, saving or loading.

## Review routine

1. Repeat with no unlocks, one item and all items. Inspect, cancel, reopen and confirm.
2. Try moving between hands, a two-handed conflict, an empty slot, the last partial row and a charged shot. Check consequences before confirming, and HUD and save data afterward.
3. At reference and scaled sizes, verify pointer hit areas. Test a nested picker with keyboard, mouse and controller. Back must survive the longest row at minimum width.
4. Cover the labels and press a direction. The frame should reach a visible neighbor, and each hand should read as a pair.

## Regression coverage

| Interaction | What should stay true |
| --- | --- |
| [Cancel a preview](../src/menu.zig), test "canceling an equipment preview with Escape preserves the Tome return screen" | Open the Tome from play, cancel the preview with Escape, then use the Tome shortcut to return to play. |
| [Change gear during a charge](../src/character_view.zig), test "a drawn bow locks equipment through release" | The Tome allows inspection and refuses equipment changes during the shot. |
| [Edit one weapon](../src/equipment_view.zig), test "choosing a slot edits that weapon without switching hands" | Editing the second right-hand slot leaves both held weapons alone. |
| [Wear armor](../src/equipment_view.zig), test "found armor goes on and comes off through its own slot, and the preview matches the result" | Each slot offers only its own pieces and the previewed total is the one you get. |
| [Wear rings](../src/equipment_view.zig), test "found rings move between open slots without doubling and the preview matches the hero" | Any ring fits any ring slot, is worn once, and the previewed attributes are the ones you get. |
| [Preview damage](../src/equipment_view.zig), test "equipment previews use the same damage as each attack" | Check both attacks against the combat calculation before rounding for display. |
| [Change the left hand](../src/equipment_view.zig), test "off-hand damage comparisons reflect the heavy attack available on each loadout" | Compare only attacks available with the selected gear. |
| [Inspect the grid](../src/equipment_view.zig), test "hand pairs have a wider gap and headings clear the previous row" | Hand pairs, row headings and ring numerals stay legible. |
| [Change input device](../src/command_row.zig), test "command glyphs follow the active device and keep the same action" | The glyph changes and the verb stays the same. |
| [Fill the footer](../src/command_row.zig), test "a full row preserves higher priority commands" | Earlier actions survive. Test the measured width as well as buffer capacity. |
| [Open a list](../src/editor_ui.zig), `listCommands` | Empty lists keep Back. Lists with results add Browse and the applicable verb. |
| [Undo and Redo together](../src/editor.zig), `Editor.stepHistory` | Redo takes precedence in the map and Script. |
| [Drag a selection box](../src/editor_box.zig), test "box selection keeps the exact projected cells across camera rotations and curved views" | Selection matches the full projection scan, including under a curved filter. |

## References

- Slots, change, removal and inspection: [Dark Souls Remastered](https://www.fromsoftware.jp/manual/darksoulsremastered/win/menu2.html) · [Dark Souls III](https://www.fromsoftware.jp/manual/darksouls3/win/menu1.html) and its [starter guide on hands](https://d1vtv52f4vjbmu.cloudfront.net/manuals/darksouls3/goty/ps4/DarkSouls3Goty_PS4_StarterGuide_GBQS.pdf#page=8) · [Elden Ring](https://www.fromsoftware.jp/manual/eldenring/ps4/mainmenu1.html)
- Xbox guidance: [navigation](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/112) · [focus](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/113) · [size](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/101) · [contrast](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/102)
- [Steam Input glyphs](https://partner.steamgames.com/doc/features/steam_controller/getting_started_for_devs?language=english)
