# UI wording

Let the scene, icons, counts and placement carry meaning. Give players just enough text to identify the item, understand the state or act. Match UI terms and casing. Use fragments for labels and ordinary punctuation for sentences and questions.

## Items and equipment

Use **Tome** and **Equipment**. Name items (`Sword`), slots (`Left 1`) and states (`Empty`, `Active`, `Stowed`). Keep details that affect the choice, such as `Two-handed`. Use icon counts for arrows and flask charges. Pickups can pair the name with one detail, such as `Cracked Soul` with `+… souls`. [Equipment](../src/character_view.zig) · [HUD](../src/hud.zig)

## Actions and controls

Lead with a verb and add the target when useful, as in `Rest` or `Open gate`. Put the glyph beside the action and show only available actions for the current device. In **Controls**, use one row per action. Use `/` for alternatives and `+` for chords. Specify `Hold`, `Flick` or `then` when gesture or order matters. [HUD](../src/hud.zig) · [Editor prompts](../src/editor_panel.zig)

Take gameplay hints from `controls.bindings` and editor shortcuts from `editor_input.Key.hint()`. Use `prompt_text.zig` and `prompt_icon.zig` for glyphs. Match the current state, such as the bindings for the hand holding the sword. [Gameplay bindings](../src/controls.zig) · [Editor bindings](../src/editor_input.zig)

## Feedback and instructions

Name the result (`Point refunded`) or next step (`Rest at a crystal to refund`). In confirmations, name the change and label the choices, as in `Replace slot 1?` with `Start New Game` and `Cancel`. [Progression](../src/character_view.zig) · [Save slots](../src/menu.zig)

Give first-time tips in action order and state the consequence in warnings. Use short sentences and visible control and screen names. Keep dialogue and thoughts in the speaker’s voice and put input hints in the surrounding UI. [Tutorials](../src/hud.zig) · [World dialogue](../src/script.zig)

Use exact on-screen names in player docs. Keep the full binding list in the controls reference and name individual inputs when a step depends on them. [Project and controls](../README.md#play)
