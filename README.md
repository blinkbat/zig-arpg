# Wanderer

A top-down 3D action RPG and map editor built with Zig 0.14.1 and raylib. Explore the Mirevein Coast, find your first sword in the nearby cave, or build a world in the Editor.

## Play

Run `.\run.cmd` to build and play, or open `zig-out/bin/wanderer.exe` after installing. The build wrapper finds Zig in the sibling `.zigtoolchain` directory or on PATH.

Choose **New Game** and pick a slot. Press a button to wake beside the shipwreck, then take a step to reveal the area title. You start unarmed with a lantern and life and mana flasks. Rest at a crystal to save, and choose **Continue** to resume there. Occupied slots show the checkpoint area and saved play time when available. Replacing a slot asks for confirmation and writes the new checkpoint at the first crystal rest. [Character systems and saves](docs/SYSTEMS.md)

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move | WASD or arrows | Left stick |
| Aim | Point at the ground with a mouse attack or guard | Right stick |
| Light strike, quick shot or cast | J or left click | RB / R1 |
| Heavy strike or charge bow or spell | K or Shift+left click | RT / R2 |
| Cycle right or left hand | E or F | D-pad right or left |
| Toggle lock-on | Tab or middle click | Right stick click |
| Switch locked target | Z / C or mouse wheel | Flick right stick |
| Guard or use left-hand weapon | L or right mouse | LB / L1 |
| Parry or heavy left-hand sword strike | U | LT / L2 |
| Dodge / Run | Space / Hold Shift while moving | Press B / Hold B while moving |
| Drink / Cycle flask | Q / R | X / D-pad down |
| Interact | Y | Y |
| Game menu | Esc | Select |
| Tome | F2 | Start |
| Progression while resting | C | Right stick click |
| View controls | F1 | Select, then Controls |
| Toggle fullscreen | Alt+Enter | |
| Advance time | T | D-pad up |
| Rise after death | R | A |

Windows XInput controllers support dual-motor rumble. Raylib handles other mapped controllers.

### Combat and exploration

Movement sets your facing when you have no independent aim. Lock-on selects a visible living foe and lets you strafe while attacks and guard face it. A target within lock range stays locked for two seconds after it goes out of sight. Guard frontal blows with a buckler or time a parry just before impact. Hits and parries build stun, leaving a stunned foe open to stronger hits. A dodge can slip through tight gaps and evade attacks during its opening. Foe bodies still stop the roll.

Hold the heavy action to charge a bow shot or spell and release to fire. Use the left-hand action for an off-hand wand. A quick bow shot releases on its own. The Tome lists attributes and equipment, and **Progression** at a crystal opens **Passives** and **Spells**. [Weapons, attributes and spells](docs/SYSTEMS.md)

Take ramps and ladders to cross height changes, or walk off a ledge to drop. Use **Interact** to mount a ladder, then hold up or down to climb. Higher ground fades into view as you climb. Ponds block walking. Lantern light limits night sight, and nearby braziers can extend it. Unexplored terrain fades to black, while remembered terrain remains dim. Ruin openings admit sight and movement.

Use **Interact** to open a chest and again to collect its contents. When you pick up the sword, a dismissible tip shows how to equip it from the Tome. Close the Tome with the sword equipped to see the light and heavy attack controls for that hand. Use **Interact** to inspect a vine-covered cave door, then cut the vines with a single sword hit. The same control picks up a Cracked Soul, traverses a cave entrance, rests at a crystal, or fells a bridge trunk from its marked bank with a weapon equipped.

| Foe | What to watch for |
| --- | --- |
| Pib | A raised sword signals the slam. A missed charge can make it trip and lose posture. |
| Mold Slime | It swells before lunging and can poison or split. |
| Regal Slime | It scrunches beneath its glowing crown before healing itself and nearby slimes. |
| Caustic Bloat | It can rise beyond sword reach and release a lingering poison cloud. |
| Mud Golem | Give its sweep room and watch for a quick punch after a short dash. Dodge the leaping slam, which breaks through guard and parry. |
| Spine Spitter | It gapes before firing a spine and leaves a mucus trail as it moves. |
| Twinned Centipede | It weaves toward you in wide S-curves. Either head can snap, and the leading head can lunge along its current heading. |

### Debug tools

Open **Debug** for coordinates, frame timing, the frame watch, the clock and retro filters. Move left or right on **Retro Filters** to change presets, or open the row for individual sliders. Shift or LB adjusts sliders in larger steps. Filters affect the scene while the HUD and menus stay sharp.

For a bug report, enable **Coordinates** and point at a landmark. The readout gives the map, placement kind and record number, X/Z and seed. The ground grid and pointer elevation help locate the spot. The toggle carries into the editor and its playtests. [Frame timing and captures](docs/VERIFY.md#game-captures-and-timing)

## Editor

Open **Editor** from the title or game menu. Choose an entry from **Units**, **Props**, **Decor**, **Ground** or **Interactables** and click the floor. The ghost previews the actual placement. Use **Object** to edit the selected geometry, seed or chest item.

| Task | Control |
| --- | --- |
| Select or add to selection | Click or Shift+click. Drag a box on empty floor, with Shift to add. |
| Move the selection | Drag it. Use **Group transform** for offsets, rotation and scaling around the group. |
| Turn, scale or lean | Wheel over the selection. Hold Shift to scale, Alt to lean, or Ctrl to turn the lean direction. Ctrl with Shift or Alt takes finer steps. |
| Pan, orbit, zoom or focus | WASD or arrows, right-drag, wheel away from the selection, or F |
| Placement and ground actions | Right-click without dragging |
| Copy, paste or duplicate | Ctrl+C, Ctrl+V or Ctrl+D. Paste centers the group at the pointer. Duplicate applies fresh jitter. |
| Re-roll or delete | R or Delete |
| Undo or redo | Ctrl+Z or Ctrl+Y. Ctrl+Shift+Z also redoes. |
| Save | Ctrl+S. Use **Save As** for a new file. |
| Playtest | F5 or the sidebar's **Play from here** starts at the camera target. The ground context menu starts at the point you clicked. Esc returns to the editor with selection and undo intact. |
| Toggle the editor's retro filters | P |

Use **Reset to Game View** to restore the gameplay camera framing. Click the map title to rename it. **New** and **Open** protect pending map edits, and **Back** and Esc from a cleared selection ask before returning to the title. Keep or discard dirty map and Look changes in that prompt. [Map and Look storage](docs/MAP_EDITOR.md#saving-and-loading)

- **Terrain.** Use **Ground → Sculpt height** to paint levels, with Shift to restore level ground. **Paint terrain** sets the cover and its **Stroke border**. Shift restores moss, and **Preview & edit tile** opens the shared material. Use **Floor dimensions** to resize the playable area. [Pond tools and drainage](docs/WATER.md#editing)
- **Props and wildlife.** Place a **Bush** for a low canopy, a **Wall torch** against a wall or pier, or **Fish** in a pond. **Debris** includes grounded and floating variants. Place a **Trunk bridge** or **Snag bridge** across two dry banks, then use **Fell from this end** on the starting bank. [Placement rules and bridges](docs/MAP_EDITOR.md#placement)
- **Iron gates.** Place one from **Interactables**. The arrow points toward the gate from the side where it can be opened. Right-click the gate and choose **Reverse opening side** to flip it. Once raised, it allows passage in both directions. [Placement rules](docs/MAP_EDITOR.md#placement)
- **Materials.** **Look** edits selected instances. **Edit &lt;Model&gt; defaults** or I isolates the model to edit its shared materials and, where available, its **Generator**. Object-level generator overrides are available for trees, snags and flowers. [Materials, recipes and undo](docs/MAP_EDITOR.md#materials-and-undo)
- **Caves and scripts.** Use **Ground** to place cave entrances, vines and named locations. Use **Script** to author and preview conversations or trigger sequences such as cave-ins. [Cave travel](docs/MAP_EDITOR.md#cave-travel) · [Dialogue and triggers](docs/MAP_EDITOR.md#dialogue-and-triggers)

## Development

- `main.zig` and `driver.zig` run the loop and fixed-step input. `controls.zig` defines gameplay bindings. `menu.zig`, `hud.zig` and `character_view.zig` draw the menus, HUD and Tome.
- `world.zig` reads and writes maps. `arena.zig` owns loaded collision and spawns, `terrain.zig` builds the ground, and `vision.zig` handles visibility. `editor_session.zig` connects the editor, its views and playtests.
- `game.zig` runs combat and foes. `progression.zig` defines the passive tree and equipment, and `save_slots.zig` persists checkpoints.
- `art.zig` assembles posed actors and effects. `grove.zig` batches scenery, `wardrobe.zig` defines materials, and `lighting.zig` drives scene shading and shadows.

The LTTP sibling supplied the build, fixed-step loop, camera orientation and XInput loader. The hero adapts the Soulslike sibling's gait and combat motion. The HUD embeds Balthazar and Source Sans 3. [Balthazar license](src/assets/Balthazar-OFL.txt) · [Source Sans 3 license](src/assets/SourceSans3-OFL.txt)

[Contributor instructions](AGENTS.md) · [Build and verification](docs/VERIFY.md) · [Foe development](docs/FOES.md)
