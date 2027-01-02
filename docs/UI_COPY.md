# UI wording

## Rules

- Follow [Feeling and discovery](DISCOVERY.md). Keep prompts off boss bars, and tactics, weak points and solutions out of combat copy.
- Add text only when the scene, icons, counts and placement leave an item, state or action unclear.
- Match UI terms and casing. Use short labels and ordinary sentence punctuation.
- Lead with a verb (`Rest`, `Open gate`). Show only available actions for the active device.
- Name the result (`Point refunded`) or next step (`Rest at a crystal to refund`). State the consequence in warnings.
- In confirmations, name the change and label the choices: `Replace slot 1?` with `Start New Game` and `Cancel`.
- Keep dialogue and thoughts in the speaker's voice. Leave room to experiment with a control.
- Put bindings in Controls and the [README controls table](../README.md#controls). Elsewhere, name an input only when a step depends on it.

## HUD frames

- Use [Reverie's border renderer](../src/hud_art.zig) for decorative frames: `hud.borderedPanel` for a backed panel, `hud.panelBorder` over existing content, `hud.smallBorder` for compact details.
- Preserve the pixel cuts and corners of `hud-border.png` and `hud-border-small.png`.
- Emphasize with fill or opacity. No extra outlines, hand-drawn corners or replacement frames.
- Keep the skill tree's own border.
- Keep the crystal menu fade dark gray. Balance the saving crystal over the visible lettering and check the space to both screen edges at play size. [Panel checks](VERIFY.md#panel-previews)

## Actions and controls

- Only the layer accepting input shows a bottom [command row](../src/command_row.zig). A picker or confirmation replaces its parent's row.
- Prioritize navigation, confirmation and cancellation. Keep glyph and verb together, optionally in a clickable frame.
- Omit bindings from headings, descriptions and choices.
- In **Controls**, list one action per row. Use `/` for alternatives, `+` for chords and `Hold`, `Flick` or `then` for gestures and order.
- Take gameplay hints from [`controls.bindings`](../src/controls.zig), editor shortcuts from [`editor_input.Key.hint()`](../src/editor_input.zig) and glyphs from `prompt_text.zig` and `prompt_icon.zig`.
- Match the current state, such as the bindings for the hand holding the sword. [Review cases](UI_REVIEW.md)

### Editor prompts

- Describe the next input: the active tool for clicks, the fields under the pointer for wheel options. [Code](../src/editor_prompt.zig)
- Drop lower-priority pairs whole when space runs short. Hide map shortcuts during dialogs, Script, Portraits and Sounds.
- Use the inspector for what the gesture can't convey, such as Water sliders affecting every map.
- In a nested picker, distinguish **Choose** from **Apply**. Name the affected item in a removal prompt and say what survives.
- Keep labels visible after entry. Use the shared pencil for editable text and the chevron for a list. Keep switch labels stable as the switch moves. Place format hints and corrections beside the field.

[Editor behavior](MAP_EDITOR.md#editor-interaction) · [UI checks](VERIFY.md#editor-ui) · [GOV.UK text inputs](https://design-system.service.gov.uk/components/text-input/) · [Carbon dropdowns](https://carbondesignsystem.com/components/dropdown/usage/) · [W3C switches](https://www.w3.org/WAI/ARIA/apg/patterns/switch/)

## Tips and notices

- In first-time [tips](../src/hud_tips.zig), put body-sized glyphs inline with each step in order. Keep only Dismiss in the footer.
- For [loot](../src/hud_loot.zig), put Dismiss below centered banners. Right-hand toasts fade without prompts.

## Items and equipment

| Context | Wording |
| --- | --- |
| Currency, pickups, recovery plant | **Fragments**, **Cracked Fragment**, **Chipped Fragment**, **Balanced Fragment**, **Prismatic Fragment**, **Crystalline Bud** |
| **Tome → Equipment** | Put the name under each weapon icon in a slot. In the item grid, caption only equipped pieces, with their slot. Name worn armor the same way. Use `Empty` for unfilled hands, the slot name for unworn armor and `Ring I` through `Ring IV` for rings. Keep details such as `Two-handed`. Give armor as plain numbers under `Armor` and `Total armor`, without percentages. State every ring effect with its exact number. |
| Controls | `Switch right-hand weapon` and `Switch left-hand weapon` |
| Quantities | Count arrows and flask charges on icons. Pair a pickup name with one detail, such as `+… arrows`, `Item x…` or `Note` under a note's title. |
| **Tome → Items** | Count stacks on icons. Use `Use` and `Use several` for the actions. Show a note by its own title with `Read` as its action. |
| **Tome → Bestiary** | List only foes the player has killed. Show the name and `Health`, then `Description`, `Weaknesses` and `Lore` as they unlock. Never mention kill counts or what is still locked. Use `No foes recorded` when empty. |
| **Bestiary toast** | Put the foe's name over `New bestiary entry` or `Bestiary updated`. |

[Equipment](../src/equipment_view.zig) · [HUD](../src/hud_play.zig) · [Progression](../src/character_view.zig) · [Save slots](../src/menu.zig) · [World dialogue](../src/script.zig)
