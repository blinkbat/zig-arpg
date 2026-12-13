# UI wording

Trust the player. Give them just enough information to act, learn, and succeed. Let the scene, icons, counts, and placement carry meaning, and leave room for discovery. Use the fewest words that make the item, state, or next action clear. Match the surrounding UI’s terms and casing. Use fragments for labels and ordinary punctuation for sentences and questions.

## Items and equipment

Call the menu **Tome** and its gear page **Equipment**. Use item names such as `Sword` and `Buckler`, hand and slot labels such as `Left 1`, and distinct states such as `Empty`, `Active`, and `Stowed`. Keep item details to what affects the choice, such as `Two-handed` or `Scales with Dexterity`. On the HUD, a bow icon and a number show arrows, and a flask icon and a number show charges. A pickup can show its name and one detail, such as `Cracked Soul` with `+… souls`. [Equipment](../src/character_view.zig) · [HUD](../src/hud.zig)

## Actions and controls

Use a direct verb and add the target when it helps. `Rest`, `Open gate`, `Change item`, and `Save` are complete labels. Put the input glyph next to the action in local prompts, as in the Y glyph followed by `Rest`. In **Controls**, give each action a row with its inputs beside it. Use `/` for alternatives and `+` for a chord. Specify `Hold`, `Flick`, or `then` when the gesture or order matters. Show the current input device and only the actions available in that context. [HUD](../src/hud.zig) · [Editor prompts](../src/editor_panel.zig)

Take gameplay hints from `controls.bindings` and editor shortcuts from `editor_input.Key.hint()`. Use `prompt_text.zig` and `prompt_icon.zig` for glyphs. When a tip names a control, use the binding that applies to the current state, such as the attacks for the hand holding the sword. [Gameplay bindings](../src/controls.zig) · [Editor bindings](../src/editor_input.zig)

## Feedback and instructions

Name the result or the next step. `Point refunded` confirms a result. `Rest at a crystal to refund` tells the player what to do. For confirmations, name what will change and give the choices clear labels, as in `Replace slot 1?` with `Start New Game` and `Cancel`. [Progression](../src/character_view.zig) · [Save slots](../src/menu.zig)

Use short sentences when a first-time tip needs a sequence or a warning needs a consequence. Name the visible controls and screens in the order the player uses them. Give dialogue and thoughts the speaker’s voice, and put the input hint in the surrounding UI. [Tutorials](../src/hud.zig) · [World dialogue](../src/script.zig)

Use the exact on-screen names in player documentation. Put the full binding list in the controls reference and name individual inputs where a step depends on them. [Project and controls](../README.md#play)
