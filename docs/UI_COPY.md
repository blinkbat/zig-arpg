# UI wording

Read [Feeling and discovery](DISCOVERY.md) before adding gameplay guidance. A label can give away a discovery even when every word is clear. Keep boss bars free of prompts. Put bindings in Controls and let the lock marker confirm the player's own choice. Keep tactical advice, weak points and solutions out of combat prompts.

Let the scene, icons, counts and placement carry meaning, and add only the text needed to identify the item, understand the state or act. Match UI terms and casing. Use fragments for labels and ordinary punctuation for sentences and questions.

## Items and equipment

Use **Tome** and **Equipment**. Name items (`Sword`), slots (`Left 1`) and states (`Empty`, `Active`, `Stowed`). Keep details that affect the choice, such as `Two-handed`. Use icon counts for arrows and flask charges. Pickups can pair the name with one detail, such as `Cracked Soul` with `+… souls`. [Equipment](../src/character_view.zig) · [HUD](../src/hud.zig)

## Actions and controls

Lead with a verb and add the target when useful, as in `Rest` or `Open gate`. Put the glyph beside the action and show only available actions for the current device. In **Controls**, use one row per action. Use `/` for alternatives and `+` for chords. Specify `Hold`, `Flick` or `then` when gesture or order matters. [HUD](../src/hud.zig) · [Editor prompts](../src/editor_panel.zig)

Take gameplay hints from `controls.bindings` and editor shortcuts from `editor_input.Key.hint()`. Use `prompt_text.zig` and `prompt_icon.zig` for glyphs. Match the current state, such as the bindings for the hand holding the sword. [Gameplay bindings](../src/controls.zig) · [Editor bindings](../src/editor_input.zig)

### Editor prompts

Explain what the next input will do. The same click can select, place, paint or choose a side of an area border. Take the action from the active tool and the wheel options from the fields under the pointer. A selected object and a placement preview can coexist. Keep the glyph and verb together when wrapping, and hide map shortcuts while a dialog or Script owns input.

Use the inspector for information the gesture cannot convey. For example, the Water sliders affect every map. In a nested picker, distinguish **Choose** from **Apply**. Name the affected item in a removal prompt and say what survives. [Editor behavior](MAP_EDITOR.md#editor-interaction) · [UI checks](VERIFY.md#editor-ui)

Keep labels visible after entry. Use the shared pencil for editable text and the chevron for a list. Keep switch labels stable as the switch moves. Place format hints and corrections beside the field. [GOV.UK text inputs](https://design-system.service.gov.uk/components/text-input/) · [Carbon dropdowns](https://carbondesignsystem.com/components/dropdown/usage/) · [W3C switches](https://www.w3.org/WAI/ARIA/apg/patterns/switch/)

## Feedback and instructions

Name the result (`Point refunded`) or next step (`Rest at a crystal to refund`). In confirmations, name the change and label the choices, as in `Replace slot 1?` with `Start New Game` and `Cancel`. [Progression](../src/character_view.zig) · [Save slots](../src/menu.zig)

When a basic control needs a first-time tip, give the input in action order. Leave room to experiment with what it can do. State the consequence in warnings. Name controls and screens as they appear. Keep dialogue and thoughts in the speaker’s voice. [Tutorials](../src/hud.zig) · [World dialogue](../src/script.zig)

Player docs follow the same names. Keep the full binding list in the [README controls table](../README.md#controls) and name an input elsewhere only when a step depends on it.
