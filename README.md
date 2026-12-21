# Wanderer

A top-down 3D action RPG and map editor built with Zig 0.14.1 and raylib. Explore the Mirevein Coast or build your own map.

Proprietary. All rights reserved. See the [game license](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Play

Run `.\run.cmd` to build and play. For a standalone copy, run `.\build.cmd install -Doptimize=ReleaseFast` and open `zig-out/bin/wanderer.exe`. The wrapper looks for Zig in the sibling `.zigtoolchain` directory, then on PATH.

Playtesters can download a [matching archive](docs/VERIFY.md#playtest-builds) from **Actions → Check → Artifacts** after a merge to `main`. Build all three with `.\playtest.cmd`.

Choose **New Game**, pick a slot and press a button to wake beside the shipwreck. You start with a lantern and life and mana flasks. Look for a sword in the nearby cave. Rest at a crystal to save. **Your first rest overwrites the chosen slot.** Use **Continue** to return there. [Character systems and saves](docs/SYSTEMS.md)

### Controls

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move | WASD or arrows. Hold Space to run. | Left stick. Hold B to run. |
| Aim | Point at the ground with a mouse attack or guard | Right stick |
| Light strike / Quick shot / Cast | J or left click | RB / R1 |
| Heavy / Charge bow or spell | K or Shift+left click | RT / R2 |
| Switch right-hand weapon | 2 | D-pad right |
| Switch left-hand weapon | 1 | D-pad left |
| Toggle lock-on | Tab or middle click | Right stick click |
| Switch target | Z / C or mouse wheel | Flick right stick |
| Switch lock point on Mother Lantern | V | Left stick click |
| Guard / Use left-hand weapon | L or right mouse | LB / L1 |
| Parry / Heavy left-hand sword strike | U or Shift+right click | LT / L2 |
| Dodge | Space | B |
| Drink selected flask | Q | X |
| Cycle flask | R | D-pad down |
| Interact | E | Y |
| Game menu | Esc | Select |
| Tome | F2 | Start |
| Next Tome page | Tab | RB / R1 |
| Choose slot / Confirm item | Enter / Left click | A |
| Back / Cancel | Esc / Backspace | B |
| View controls | F1 | Select, then Controls |
| Toggle fullscreen | Alt+Enter | |
| Advance time | T | D-pad up |
| Rise after death | R | A |

The right stick has a wider deadzone than the left to ignore drift while aiming, panning or zooming. Windows XInput controllers support dual-motor rumble. Raylib handles other mapped controllers.

Sit at a crystal to [level up, memorize spells or allot flasks](docs/SYSTEMS.md#progression).

### Combat and exploration

Movement sets your facing unless you aim or lock on. Lock-on holds briefly if you lose sight within range. Guard frontal blows with a buckler or parry just before impact. Hits and parries build stun, leaving foes open to stronger hits. A dodge evades attacks at the start of the roll. You can squeeze through narrow gaps, but passing through mobile foes requires Slipstream.

The first time you find a bow or buckler, a tip shows how to use it and where to equip it. Quick and charged shots each use one arrow. Hold the heavy action to charge a bow shot or spell, then release to fire. Use the left-hand action for an off-hand wand. [Weapons, attributes and spells](docs/SYSTEMS.md)

Walk up ramps, drop from ledges or **Interact** with a ladder and hold up or down to climb. Drop raised ladders from above with **Interact**. Deep water blocks walking. You can wade through shallows, where murkwater builds poison. Remembered terrain stays dim and unexplored ground fades to black.

Use **Interact** twice at a chest to open it and collect its contents. Use it to pick up ground loot, enter caves and rest at crystals. At the marked bank, strike a bridge trunk in melee or **Interact** with a weapon equipped. You can inspect a vine-covered door before cutting the vines from the front with any melee weapon.

Use **Interact** at the Crystalline Bud where you died to recover your Fragments. A second death before recovery destroys the previous bud.

### Foe guide

<details>
<summary>Show attack tells and tactics for each foe, including bosses</summary>

| Foe | What to watch for |
| --- | --- |
| Pib | Sleeps at night until you come close or hit it. A raised sword signals a slam. A missed charge can cause a trip and posture loss. |
| Mold Slime | Swells before lunging. Can poison or split. |
| Regal Slime | Scrunches beneath its glowing crown before healing itself and nearby slimes. |
| Caustic Bloat | Rises beyond sword reach. Its lingering gas deals damage and builds up poison. |
| Sporeling | Headbutts up close and crouches before a long leap. Sometimes it trips. Its blue spores build confusion, reversing movement in both directions. |
| Fire Imp | Slashes three times and can leap back. Lifts its orb to breathe fire or draws it back to throw a bouncing fireball. Both build burning. |
| Skeleton Warrior | Swings twice in quick succession. His shield can block or shove. Once it breaks, watch for a two-handed leaping chop. |
| Mud Golem | Give its sweep room and watch for a dash followed by a punch. Dodge the leaping slam, which breaks guard and parry. |
| Spine Spitter | Sleeps inside its shell at night. Gapes before firing a spine and leaves a mucus trail. |
| Twinned Centipede | Watch for raised, open pincers before a bite and a crouch before a charge. Bites can cause bleeding. A dust ring signals where it will erupt. |
| [Amphis, Great Twinned Toad](docs/GREAT_TWINNED_TOAD.md) | Stays calm until struck. He lashes with both tongues, slaps and throws his weight around. At half health he can leap twice and spit a stream of flies. |
| Larva | Flares its glowing shell and gapes before lunging to bite. |
| [Ljósa, Mother Lantern](docs/MOTHER_LANTERN.md) | The glowing weapon strikes next. When she curls up and shuts her eyes, hide behind a rock to avoid the blinding flash. The fallen lantern is vulnerable as larvae emerge. Switch lock between body and tail tip at any time. Watch for spit when webbed. At half health she heaves, calls more larvae, drops threads and breaks cracked rocks with flashes. |

</details>

### Debug tools

**Debug** in the title and game menus has coordinates, frame timing, the frame watch, the clock and retro filters. Open **Retro Filters** for presets and sliders. Hold Shift or LB for larger steps.

During play, open **Warp to crystal**. Pan with WASD, arrows, mouse drag or left stick. Zoom with the wheel or right stick. Tab or RB cycles maps with crystals. Click a crystal or center it and press Enter or A to arrive facing it.

For bug reports, point at a landmark with **Coordinates** enabled to read its map, placement kind and record number, X/Z, elevation and seed. [Frame timing and captures](docs/VERIFY.md#game-captures-and-timing)

## Editor

Open **Editor** from the title or game menu. Choose **Units**, **Props** (blocking scenery), **Decor** (ground details), **Ground** or **Interactables** and click to place the preview. Edit geometry, seeds and loot in **Object**. The status bar shows pointer pixels, ground coordinates and cell, hovered object and seed, selection count, camera and frame rate.

| Task | Control |
| --- | --- |
| Select or change selection | Click to select. Shift+click toggles an object. Drag a box on empty floor and hold Shift to add. |
| Deselect or stop placing | Esc clears the selection first. Press it again to put away the active tool. |
| Move the selection | Drag it. **Group transform** offsets, rotates or scales around the group. |
| Turn, scale or lean | Wheel over the selection. Hold Shift to scale, Alt to lean or Ctrl to turn the lean direction. Add Ctrl to Shift or Alt for finer steps. |
| Pan, orbit, zoom or focus | WASD or arrows, right-drag, wheel away from the selection, or F |
| Scroll palettes, lists and Script panels | Use the wheel over the panel or drag its scrollbar. |
| Placement and ground actions | Right-click without dragging |
| Copy, paste or duplicate | Ctrl+C, Ctrl+V or Ctrl+D. Paste centers at the pointer. Duplicate rolls fresh jitter. |
| Re-roll or delete | R or Delete |
| Undo or redo | Ctrl+Z or Ctrl+Y. Ctrl+Shift+Z also redoes. |
| Save | Ctrl+S. Use **Save As** for a new file. |
| Browse **Open map** or a destination list | Type the start of a name, use the wheel, press Up / Down or jump with Home / End. Enter chooses the row and Esc backs out. On a controller, use the left stick, A and B. |
| Choose a **Script** value | Click a chevron field. Type part of a name where **Filter** appears. Use Up / Down and Enter or the left stick and A. Esc or B cancels. |
| Edit **Script** text | Click a pencil field. Enter applies a single line. In dialogue text, Enter adds a line and Ctrl+Enter applies. |
| Playtest | F5 or sidebar **Play from here** starts at the camera target. The ground menu starts at the clicked point. Esc returns to the editor. |
| Toggle the editor's retro filters | P |

**Reset to Game View** restores gameplay camera framing. Click the map title to edit it or rename the map file. **New**, **Open** and **Back** prompt for unsaved edits. [Map and Look storage](docs/MAP_EDITOR.md#saving-and-loading)

| Editor task | Where to start |
| --- | --- |
| [Favorites](docs/MAP_EDITOR.md#favorites) | Right-click an object to **Add to Favorites**. Right-click its row to rename or remove it. Placed copies survive removal. |
| [Terrain](docs/MAP_EDITOR.md#editor-interaction) and [ponds](docs/WATER.md#editing) | In **Ground**, choose **Sculpt height** or **Paint terrain**. Shift restores level ground or moss. **Eraser** clears textures, borders, shallows and scenery. Use **Stroke border**, **Preview & edit tile** and **Floor dimensions** for edges, materials and size. |
| [Placement](docs/MAP_EDITOR.md#placement) | Place **Fish** in ponds and mount a **Wall torch** on a wall or pier. Use **Fell from this end** for trunk bridges. |
| [Plank bridges](docs/MAP_EDITOR.md#plank-bridges) | In **Props**, choose **Rope bridge** or **Wood bridge**. Set **Yaw**, **Length** and **Width** in **Object**. **Ricketiness** controls plank spacing and sway. |
| [Spawn times](docs/MAP_EDITOR.md#spawn-times) | **Units → Fireflies** places a group. **Object → Spawn time** also applies to foes, birds, rats and fish. |
| [Ladders, gates and loot](docs/MAP_EDITOR.md#other-props-and-fixtures) | **Raise ladder** or **Lower ladder** in **Object**. Right-click an **Iron gate**, **Pickup** or **Chest** to set the opening side or contents. |
| [Fog doors](docs/MAP_EDITOR.md#fog-doors) | Place a **Fog door** under **Interactables**. Right-click and choose **Set boss** to link Mother Lantern. |
| [Materials and recipes](docs/MAP_EDITOR.md#materials-and-undo) | **Look** edits instances. **Object → Generator** changes individual trees, bushes, snags, flowers, mushrooms and the Great Twinned Toad. **Edit &lt;Model&gt; defaults** or I opens shared settings. |
| [Locations and weather](docs/MAP_EDITOR.md#locations-and-weather) · [Lighting](docs/MAP_EDITOR.md#location-lighting) | In **Ground → Location**, drag a rectangle or click polygon corners. Set light and day/night weather in **Object**. |
| [Areas](docs/MAP_EDITOR.md#area-borders) · [Caves](docs/MAP_EDITOR.md#cave-travel) · [Dialogue and triggers](docs/MAP_EDITOR.md#dialogue-and-triggers) | Draw and name regions with **Ground → Area borders**. Place cave doors and vines in **Ground**. Set conversations and triggers in **Script**. |

## Development

The build, fixed-step loop, camera and XInput loader come from the LTTP sibling. The hero adapts the Soulslike sibling's gait and combat motion. The HUD uses Balthazar and Source Sans 3. [Balthazar license](src/assets/Balthazar-OFL.txt) · [Source Sans 3 license](src/assets/SourceSans3-OFL.txt)

Start with the [contributor instructions](AGENTS.md) and [build and verification guide](docs/VERIFY.md).

| Working on | Guides |
| --- | --- |
| Player experience | [Feeling and discovery](docs/DISCOVERY.md) · [Character systems](docs/SYSTEMS.md) · [UI wording](docs/UI_COPY.md) |
| World building | [Map editor and file format](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) |
| Creatures | [Model, rig and animation review](docs/CREATURES.md) · [Adding a foe](docs/FOES.md) · [Boss design](docs/BOSSES.md) |
| Amphis, Great Twinned Toad | [Encounter and model](docs/GREAT_TWINNED_TOAD.md) · [Leap study](docs/TOAD_MOTION.md) · [What makes the fight work](docs/BOSSES.md#what-the-toad-teaches) |
| Ljósa, Mother Lantern | [Encounter and model](docs/MOTHER_LANTERN.md) · [HUD checks](docs/LANTERN_HUD_PLAN.md) |
