# UI wording

Follow [Feeling and discovery](DISCOVERY.md). Keep prompts off boss bars and tactics, weak points and solutions out of combat copy. Put bindings in Controls. The lock marker confirms the player’s choice.

Add text only when the scene, icons, counts and placement leave an item, state or action unclear. Match UI terms and casing. Use short labels and ordinary sentence punctuation.

## HUD frames

Use [Wanderer’s border renderer](../src/hud_art.zig) for decorative HUD and menu frames. Use `hud.borderedPanel` for a backed panel, `hud.panelBorder` over existing content and `hud.smallBorder` for compact details. These helpers use `hud-border.png` and `hud-border-small.png`. Preserve their pixel cuts and corners. Use fill or opacity for emphasis and avoid extra outlines, hand-drawn corners and replacement frames. Keep the skill tree’s existing border.

Keep the crystal menu fade dark gray. Balance the saving crystal over the visible lettering and check the space to both screen edges at play size. [Panel checks](VERIFY.md#panel-previews)

## Items and equipment

| Context | Wording |
| --- | --- |
| Currency, pickup, recovery plant | **Fragments**, **Cracked Fragment**, **Crystalline Bud** |
| **Tome → Equipment** | Put the name under each weapon icon in a slot. In the item grid, caption only equipped pieces, with their slot. Name worn armor the same way. Use `Empty` for unfilled hands, the slot name for unworn armor and `Ring I` through `Ring IV` for rings. Keep details such as `Two-handed`. Give armor as plain numbers under `Armor` and `Total armor`, without percentages. |
| Controls | `Switch right-hand weapon` and `Switch left-hand weapon` |
| Quantities | Count arrows and flask charges on icons. Pair a pickup name with one detail, such as `+… arrows` or `Item x…`. |
| **Tome → Items** | Count stacks on icons. Use `Use` and `Use several` for the actions. |

[Equipment](../src/equipment_view.zig) · [HUD](../src/hud_play.zig)

## Actions and controls

Only the layer accepting input shows a bottom [command row](../src/command_row.zig). A picker or confirmation replaces its parent’s row. Prioritize navigation, confirmation and cancellation. Keep glyph and verb together, optionally in a clickable frame. Omit bindings from headings, descriptions and choices. [Review cases](UI_REVIEW.md)

Lead with a verb (`Rest`, `Open gate`). Show only available actions for the active device. In **Controls**, list one action per row. Use `/` for alternatives, `+` for chords and `Hold`, `Flick` or `then` for gestures and order. [HUD](../src/hud_play.zig) · [Editor prompts](../src/editor_prompt.zig)

Take gameplay hints from `controls.bindings` and editor shortcuts from `editor_input.Key.hint()`. Use `prompt_text.zig` and `prompt_icon.zig` for glyphs. Match the current state, such as the bindings for the hand holding the sword. [Gameplay bindings](../src/controls.zig) · [Editor bindings](../src/editor_input.zig)

### Editor prompts

Describe the next input. Use the active tool for click actions and the fields under the pointer for wheel options. Selection and placement preview can coexist. Drop lower-priority pairs whole when space runs short. Hide map shortcuts during dialogs, Script and Portraits.

Use the inspector for information the gesture cannot convey. For example, the Water sliders affect every map. In a nested picker, distinguish **Choose** from **Apply**. Name the affected item in a removal prompt and say what survives. [Editor behavior](MAP_EDITOR.md#editor-interaction) · [UI checks](VERIFY.md#editor-ui)

Keep labels visible after entry. Use the shared pencil for editable text and the chevron for a list. Keep switch labels stable as the switch moves. Place format hints and corrections beside the field. [GOV.UK text inputs](https://design-system.service.gov.uk/components/text-input/) · [Carbon dropdowns](https://carbondesignsystem.com/components/dropdown/usage/) · [W3C switches](https://www.w3.org/WAI/ARIA/apg/patterns/switch/)

## Feedback and instructions

Name the result (`Point refunded`) or next step (`Rest at a crystal to refund`). In confirmations, name the change and label the choices, as in `Replace slot 1?` with `Start New Game` and `Cancel`. [Progression](../src/character_view.zig) · [Save slots](../src/menu.zig)

In first-time tips, put body-sized glyphs inline with each step in order. Keep only Dismiss in the footer. For loot, put Dismiss below centered banners. Right-hand toasts fade without prompts. [Tips](../src/hud_tips.zig) · [Loot notices](../src/hud_loot.zig)

Leave room to experiment with a control. State the consequence in warnings. Name controls and screens as they appear. Keep dialogue and thoughts in the speaker’s voice. [World dialogue](../src/script.zig)

Player docs follow the same names. Keep the full binding list in the [README controls table](../README.md#controls) and name an input elsewhere only when a step depends on it.
