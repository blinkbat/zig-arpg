# Wanderer

A top-down 3D action RPG and map editor built with Zig 0.14.1 and raylib. Explore the Mirevein Coast or build your own map.

## Play

Build and play with `.\run.cmd`, or launch the installed `zig-out/bin/wanderer.exe`. The build wrapper finds Zig in the sibling `.zigtoolchain` directory or on PATH.

Choose **New Game** and a slot, then press a button to wake beside the shipwreck with a lantern and life and mana flasks. Look for your first sword in the nearby cave. Rest at a crystal to save and choose **Continue** to return there. Occupied slots show the checkpoint area and play time when available. After you confirm a replacement, the slot is overwritten at your first crystal rest. **Quit to Main Menu** in the game menu returns to the title. [Character systems and saves](docs/SYSTEMS.md)

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move | WASD or arrows. Hold Shift to run. | Left stick. Hold B to run. |
| Aim | Point at the ground with a mouse attack or guard | Right stick |
| Light strike / Quick shot / Cast | J or left click | RB / R1 |
| Heavy / Charge bow or spell | K or Shift+left click | RT / R2 |
| Cycle right hand | E | D-pad right |
| Cycle left hand | F | D-pad left |
| Toggle lock-on | Tab or middle click | Right stick click |
| Switch target | Z / C or mouse wheel | Flick right stick |
| Guard / Use left-hand weapon | L or right mouse | LB / L1 |
| Parry / Heavy left-hand sword strike | U | LT / L2 |
| Dodge | Space | B |
| Drink selected flask | Q | X |
| Cycle flask | R | D-pad down |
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

Movement sets your facing unless you aim or lock on. Lock-on faces attacks and guard toward a visible living foe while you strafe and holds briefly after losing sight within range. Guard frontal blows with a buckler or parry just before impact. Hits and parries build stun, opening foes to stronger hits. A dodge fits through tight gaps and evades attacks at the start. Foe bodies stop the roll.

Hold the heavy action to charge a bow shot or spell, then release to fire. Quick bow shots fire automatically. Use the left-hand action for an off-hand wand. [Weapons, attributes and spells](docs/SYSTEMS.md)

Use ramps and ladders to change height, or walk off a ledge to drop. **Interact** mounts a ladder, then hold up or down to climb. Higher ground fades into view as you climb. Ponds block walking and ruin openings allow passage and sight. At night, lanterns and braziers light the way. Remembered terrain stays dim and unexplored ground fades to black. Fireflies faintly light nearby surfaces as they pulse, and their glow can be seen beyond lantern range.

**Interact** opens a chest, then collects all its contents. The sword pickup shows how to equip it in the Tome. Close the Tome with the sword equipped to see that hand's attack controls. **Interact** also collects ground loot, uses a cave entrance and rests at a crystal. From its marked bank, fell a bridge trunk with a melee strike or use **Interact** with a weapon equipped. Inspect a vine-covered door before cutting its vines with one sword hit.

| Foe | What to watch for |
| --- | --- |
| Pib | A raised sword signals a slam. A missed charge can cause a trip and posture loss. |
| Mold Slime | Swells before lunging. Can poison or split. |
| Regal Slime | Scrunches beneath its glowing crown before healing itself and nearby slimes. |
| Caustic Bloat | Rises beyond sword reach. Its lingering gas deals damage and builds up poison. |
| Mud Golem | Give its sweep room and watch for a dash followed by a punch. Dodge the leaping slam, which breaks guard and parry. |
| Spine Spitter | Gapes before firing a spine and leaves a mucus trail. |
| Twinned Centipede | Watch for raised, open pincers before a bite and a crouch before a charge. Bites can cause bleeding. A dust ring signals where it will erupt. |

### Debug tools

**Debug** is the last row of the title and game menus. It has coordinates, frame timing, the frame watch, the clock and retro filters. Move left or right on **Retro Filters** to change presets, or open the row for sliders. Hold Shift or LB for larger steps. Filters affect the scene while the HUD and menus stay sharp.

During a game, **Warp to crystal** shows the current map with its crystals. Pan with WASD, the arrows, a mouse drag or the left stick. Zoom with the mouse wheel or right stick. Press Tab or RB to show the next map with crystals. Click a crystal, or center it in the reticle and press Enter or A, to arrive facing it.

For bug reports, point at a landmark with **Coordinates** enabled to read its map, placement kind and record number, X/Z and seed. Use the grid and pointer elevation to locate the spot. The toggle carries into the editor and playtests. [Frame timing and captures](docs/VERIFY.md#game-captures-and-timing)

## Editor

Open **Editor** from the title or game menu. Choose from **Units**, **Props**, **Decor**, **Ground** or **Interactables**, then click the floor to place the preview. Edit selected geometry, seeds or loot in **Object**.

| Task | Control |
| --- | --- |
| Select or add to selection | Click or Shift+click. Drag a box on empty floor and hold Shift to add. |
| Move the selection | Drag it. **Group transform** offsets, rotates or scales around the group. |
| Turn, scale or lean | Wheel over the selection. Hold Shift to scale, Alt to lean or Ctrl to turn the lean direction. Add Ctrl to Shift or Alt for finer steps. |
| Pan, orbit, zoom or focus | WASD or arrows, right-drag, wheel away from the selection, or F |
| Placement and ground actions | Right-click without dragging |
| Copy, paste or duplicate | Ctrl+C, Ctrl+V or Ctrl+D. Paste centers at the pointer. Duplicate rolls fresh jitter. |
| Re-roll or delete | R or Delete |
| Undo or redo | Ctrl+Z or Ctrl+Y. Ctrl+Shift+Z also redoes. |
| Save | Ctrl+S. Use **Save As** for a new file. |
| Playtest | F5 or sidebar **Play from here** starts at the camera target. The ground menu starts at the clicked point. Esc returns to the editor. |
| Toggle the editor's retro filters | P |

**Reset to Game View** restores gameplay camera framing. Click the map title to edit it or choose **Rename map file** on a saved map. Renaming the file saves the map and updates incoming cave links. **New** and **Open** prompt for unsaved map edits. **Back** or Esc with no selection lets you keep or discard pending map and Look edits before returning to the title. [Map and Look storage](docs/MAP_EDITOR.md#saving-and-loading)

- **Terrain.** In **Ground**, use **Sculpt height** or **Paint terrain**. Shift restores level ground or moss. Set edges with **Stroke border**, open the shared material with **Preview & edit tile**, or resize with **Floor dimensions**. [Pond tools and drainage](docs/WATER.md#editing)
- **Props and wildlife.** Place **Fish** in ponds, mount a **Wall torch** on a wall or pier and use **Fell from this end** to set a bridge's starting bank. [Placement rules and bridges](docs/MAP_EDITOR.md#placement)
- **Fireflies and timed units.** Place **Fireflies** under **Decor**. Set **Spawn time** in **Object** for fireflies, foes, birds, rats and fish. Fireflies default to **Dusk and night**. Timed units wait until the hero is out of range. [Spawn times](docs/MAP_EDITOR.md#spawn-times)
- **Iron gates.** Place from **Interactables**. The arrow points from the opening side toward the gate. Right-click for **Reverse opening side**. [Placement rules](docs/MAP_EDITOR.md#placement)
- **Loot.** Place a **Pickup** or **Chest** from **Interactables**. Right-click for **Set items** or **Set contents** to mix Cracked Souls, equipment and Arrows on one prop. [Placement rules](docs/MAP_EDITOR.md#placement)
- **Materials.** **Look** edits selected instances. **Edit &lt;Model&gt; defaults** or I opens shared materials and any **Generator**. Trees, snags and flowers support per-object recipes. [Materials, recipes and undo](docs/MAP_EDITOR.md#materials-and-undo)
- **Areas, caves and scripts.** Draw shared boundaries with **Ground → Area borders** to name areas and use them in triggers. Place cave doors, vines and rectangular locations through **Ground**. Use **Script** for conversations and triggers. [Area borders](docs/MAP_EDITOR.md#area-borders) · [Cave travel](docs/MAP_EDITOR.md#cave-travel) · [Dialogue and triggers](docs/MAP_EDITOR.md#dialogue-and-triggers)

## Development

The build, fixed-step loop, camera and XInput loader come from the LTTP sibling. The hero adapts the Soulslike sibling's gait and combat motion. The HUD uses Balthazar and Source Sans 3. [Balthazar license](src/assets/Balthazar-OFL.txt) · [Source Sans 3 license](src/assets/SourceSans3-OFL.txt)

[Contributor instructions](AGENTS.md) · [Build and verification](docs/VERIFY.md) · [Map editor design](docs/MAP_EDITOR.md) · [Foe development](docs/FOES.md)
