# Wanderer

A top-down 3D action RPG and map editor built with Zig 0.14.1 and raylib. Explore the Mirevein Coast or build your own map.

Proprietary. All rights reserved. See the [game license](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Play

Build and play with `.\run.cmd`. To install a standalone copy, run `.\build.cmd install -Doptimize=ReleaseFast` and launch `zig-out/bin/wanderer.exe`. The build wrapper finds Zig in the sibling `.zigtoolchain` directory or on PATH.

For playtesters, download the matching archive from **Actions → Check → Artifacts** after a merge to `main`. To build all three locally, run `.\playtest.cmd`. [Playtest builds and requirements](docs/VERIFY.md#playtest-builds)

Choose **New Game** and a slot, then press a button to wake beside the shipwreck with a lantern and life and mana flasks. Look for your first sword in the nearby cave. Rest at a crystal to save and choose **Continue** to return there. Replacing an occupied slot overwrites it at your first crystal rest. [Character systems and saves](docs/SYSTEMS.md)

### Controls

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move | WASD or arrows. Hold Space to run. | Left stick. Hold B to run. |
| Aim | Point at the ground with a mouse attack or guard | Right stick |
| Light strike / Quick shot / Cast | J or left click | RB / R1 |
| Heavy / Charge bow or spell | K or Shift+left click | RT / R2 |
| Cycle right hand | 2 | D-pad right |
| Cycle left hand | 1 | D-pad left |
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
| View controls | F1 | Select, then Controls |
| Toggle fullscreen | Alt+Enter | |
| Advance time | T | D-pad up |
| Rise after death | R | A |

The right stick has a wider deadzone than the left to ignore drift while aiming, panning or zooming. Windows XInput controllers support dual-motor rumble. Raylib handles other mapped controllers.

The crystal menu opens beside a close view of the hero when you sit. Use the menu to level up, memorize spells, allot flasks, or wait until morning or evening. [Crystal menu controls](docs/SYSTEMS.md#progression)

### Combat and exploration

Movement sets your facing unless you aim or lock on. Lock-on holds briefly after losing sight within range. Guard frontal blows with a buckler or parry just before impact. Hits and parries build stun, opening foes to stronger hits. A dodge evades attacks at its start and fits through tight gaps. Foes block a dodge. Slipstream lets you pass through mobile foes.

Hold the heavy action to charge a bow shot or spell, then release to fire. Use the left-hand action for an off-hand wand. [Weapons, attributes and spells](docs/SYSTEMS.md)

Use ramps and ladders to change height, or walk off a ledge to drop. **Interact** mounts a ladder, then hold up or down to climb. A raised ladder hangs out of reach until you drop it from the top with **Interact**. Deep water blocks walking. You can wade through shallows, where murkwater builds up poison. Remembered terrain stays dim and unexplored ground fades to black.

**Interact** opens a chest, then collects its contents. It also collects ground loot, uses a cave entrance and rests at a crystal. From its marked bank, fell a bridge trunk with a melee strike or use **Interact** with a weapon equipped. Cut vines from the front of a door with any melee weapon. You can inspect the door first.

Use **Interact** at the crystal bud where you died to recover your souls. A second death before recovery destroys the previous bud.

### Foe guide

<details>
<summary>Show attack tells and tactics for each foe, including bosses</summary>

| Foe | What to watch for |
| --- | --- |
| Pib | A raised sword signals a slam. A missed charge can cause a trip and posture loss. |
| Mold Slime | Swells before lunging. Can poison or split. |
| Regal Slime | Scrunches beneath its glowing crown before healing itself and nearby slimes. |
| Caustic Bloat | Rises beyond sword reach. Its lingering gas deals damage and builds up poison. |
| Mud Golem | Give its sweep room and watch for a dash followed by a punch. Dodge the leaping slam, which breaks guard and parry. |
| Spine Spitter | Gapes before firing a spine and leaves a mucus trail. |
| Twinned Centipede | Watch for raised, open pincers before a bite and a crouch before a charge. Bites can cause bleeding. A dust ring signals where it will erupt. |
| [Great Twinned Toad](docs/GREAT_TWINNED_TOAD.md) | Stays calm until struck. He lashes with both tongues, slaps and throws his weight around. At half health he can leap twice and spit a stream of flies. |
| Larva | Flares its glowing shell and gapes before lunging to bite. |
| [Mother Lantern](docs/MOTHER_LANTERN.md) | Turns to follow you from her burrow. The weapon that lights up strikes next. When she curls up and shuts her eyes, get behind a rock before the flash hurts and blinds you, then attack the fallen lantern as her brood crawls out. You can lock onto her body or tail tip at any time. Watch for spit if her web catches you. At half health she heaves, calls more larvae and drops sticky threads, and her flashes break cracked rocks. |

</details>

### Debug tools

**Debug** in the title and game menus has coordinates, frame timing, the frame watch, the clock and retro filters. Open **Retro Filters** for presets and sliders. Hold Shift or LB for larger steps.

During a game, **Warp to crystal** shows the current map with its crystals. Pan with WASD, the arrows, a mouse drag or the left stick. Zoom with the mouse wheel or right stick. Press Tab or RB to show the next map with crystals. Click a crystal, or center it in the reticle and press Enter or A, to arrive facing it.

For bug reports, point at a landmark with **Coordinates** enabled to read its map, placement kind and record number, X/Z, elevation and seed. [Frame timing and captures](docs/VERIFY.md#game-captures-and-timing)

## Editor

Open **Editor** from the title or game menu. Choose from **Units**, **Props**, **Decor**, **Ground** or **Interactables**, then click the floor to place the preview. **Props** holds blocking scenery. Find ground details in **Decor** and gates and fog doors in **Interactables**. Edit selected geometry, seeds or loot in **Object**. The bar under the map shows the pointer's window pixels, the ground point and cell under it, the hovered object with its seed, the selection count, the camera and the frame rate.

| Task | Control |
| --- | --- |
| Select or change selection | Click to select. Shift+click toggles an object. Drag a box on empty floor and hold Shift to add. |
| Deselect or stop placing | Esc clears the selection first. Press it again to put away the active tool. |
| Move the selection | Drag it. **Group transform** offsets, rotates or scales around the group. |
| Turn, scale or lean | Wheel over the selection. Hold Shift to scale, Alt to lean or Ctrl to turn the lean direction. Add Ctrl to Shift or Alt for finer steps. |
| Pan, orbit, zoom or focus | WASD or arrows, right-drag, wheel away from the selection, or F |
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

- **Favorites.** Right-click an object, choose **Add to Favorites** and name it. Pick it from the **Favorites** tab to place copies on any map. Right-click its row to rename or remove it. Confirming **Remove** keeps the copies already on the map. [Favorites](docs/MAP_EDITOR.md#favorites)
- **Terrain.** In **Ground**, use **Sculpt height** or **Paint terrain**. Shift restores level ground or moss. Drag **Eraser** to clear textures, borders, shallows and scenery together. Set edges with **Stroke border**, open the shared material with **Preview & edit tile**, or resize with **Floor dimensions**. [Pond tools and drainage](docs/WATER.md#editing)
- **Props and wildlife.** Place **Fish** in ponds, mount a **Wall torch** on a wall or pier and use **Fell from this end** to set a bridge's starting bank. [Placement rules and bridges](docs/MAP_EDITOR.md#placement)
- **Fireflies and timed units.** Place **Fireflies** under **Units**. Set **Spawn time** in **Object** for fireflies, foes, birds, rats and fish. [Spawn times](docs/MAP_EDITOR.md#spawn-times)
- **Raised ladders.** Select a ladder and choose **Raise ladder** to hang it out of reach until a player drops it from the top. **Lower ladder** restores an ordinary one. [Placement rules](docs/MAP_EDITOR.md#placement)
- **Fog doors.** Place a **Fog door** under **Interactables**. Right-click it and choose **Set boss** to link it to a Mother Lantern on the map. [Fog doors](docs/MAP_EDITOR.md#fog-doors)
- **Gates and loot.** Place an **Iron gate**, **Pickup** or **Chest** from **Interactables**, then right-click it to set its opening side or contents. [Placement rules](docs/MAP_EDITOR.md#placement)
- **Materials.** **Look** edits selected instances. **Edit &lt;Model&gt; defaults** or I opens shared materials and any **Generator**. Use **Object → Generator** for individual trees, bushes, snags, flowers and the Great Twinned Toad. [Materials, recipes and undo](docs/MAP_EDITOR.md#materials-and-undo)
- **Locations.** Under **Ground → Location**, drag a rectangle or click corners to draw a polygon. Use **Object** to set lighting and choose day and night weather. [Drawing and weather](docs/MAP_EDITOR.md#locations-and-weather) · [Location lighting](docs/MAP_EDITOR.md#location-lighting)
- **Areas, caves and scripts.** Draw shared boundaries with **Ground → Area borders** to name areas and use them in triggers. Drag a border's points to reshape it, click a line to add a point and right-click a point to delete it. Place cave doors and vines through **Ground**. Use **Script** for conversations and triggers. [Area borders](docs/MAP_EDITOR.md#area-borders) · [Cave travel](docs/MAP_EDITOR.md#cave-travel) · [Dialogue and triggers](docs/MAP_EDITOR.md#dialogue-and-triggers)

## Development

The build, fixed-step loop, camera and XInput loader come from the LTTP sibling. The hero adapts the Soulslike sibling's gait and combat motion. The HUD uses Balthazar and Source Sans 3. [Balthazar license](src/assets/Balthazar-OFL.txt) · [Source Sans 3 license](src/assets/SourceSans3-OFL.txt)

Start with the [contributor instructions](AGENTS.md) and [build and verification guide](docs/VERIFY.md).

| Working on | Guides |
| --- | --- |
| Player experience | [Feeling and discovery](docs/DISCOVERY.md) · [Character systems](docs/SYSTEMS.md) · [UI wording](docs/UI_COPY.md) |
| World building | [Map editor and file format](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) |
| Creatures | [Model, rig and animation review](docs/CREATURES.md) · [Adding a foe](docs/FOES.md) · [Boss design](docs/BOSSES.md) |
| Great Twinned Toad | [Encounter and model](docs/GREAT_TWINNED_TOAD.md) · [Leap study](docs/TOAD_MOTION.md) · [What makes the fight work](docs/BOSSES.md#what-the-toad-teaches) |
| Mother Lantern | [Encounter and model](docs/MOTHER_LANTERN.md) · [HUD checks](docs/LANTERN_HUD_PLAN.md) |
