# Wanderer

A top-down 3D action RPG and map editor built with Zig 0.14.1 and raylib. Explore the Mirevein Coast or build your own map.

Proprietary. All rights reserved. See the [game license](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Play

On Windows, use Zig 0.14.1. The scripts look for `..\.zigtoolchain\zig-x86_64-windows-0.14.1\zig.exe` first, then `zig.exe` on PATH. Run `.\run.cmd` to build and play. For a standalone copy, run `.\build.cmd install -Doptimize=ReleaseFast` and open `zig-out/bin/wanderer.exe`.

Playtesters can download a [matching archive](docs/VERIFY.md#playtest-builds) from **Actions → Check → Artifacts** after a merge to `main`. Use `.\playtest.cmd windows` for a Windows archive. See [local packaging](docs/VERIFY.md#local-packaging) for all three platforms and the Linux dependencies.

Choose **New Game**, pick a slot and press a button to wake beside the shipwreck. You start with a lantern and life and mana flasks. Look for a sword in the nearby cave and equip it in **Tome → Equipment**. Rest at a crystal to save. **If you choose an occupied slot, your first successful save replaces it.** Use **Continue** to return there. [Character systems and saves](docs/SYSTEMS.md)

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
| Switch Tome page | Q / E, or Tab for the next | LB / RB (L1 / R1) |
| Remove equipped gear in the Tome | R | X |
| Choose slot / Confirm item | Enter / Left click | A |
| Choose a dialogue response | Up / Down then Enter or E, click a response, or press 1–4 | Left stick or D-pad up / down, then A or Y |
| Scroll dialogue | Wheel over the dialogue, Page Up / Page Down or Left / Right | Left stick or D-pad left / right |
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

Walk up ramps, drop from ledges or **Interact** with a ladder and hold up or down to climb. Drop folded iron ladders from above with **Interact**. Deep water and deep lava block walking. You can wade through shallows, where murkwater builds poison and lava drains health while filling the burn meter. Remembered terrain stays dim and unexplored ground fades to black.

Stand at the latch and use **Interact** to open a chest. Once the lid is up, use **Interact** again to take the contents. The same action picks up ground loot, enters caves and lets you rest at crystals. At the marked bank, strike a bridge trunk in melee or **Interact** with a melee weapon, bow, wand or staff equipped. You can inspect a vine-covered door before cutting the vines from the front with any melee weapon.

Face a hook-pole across a gap and **Interact** to grapple to it with a hookshot you own, equipped or not. An equipped hookshot also fires with its attack action. [Hookshot](docs/SYSTEMS.md#hookshot)

Use **Interact** at the Crystalline Bud where you died to recover your Fragments. A second death before recovery destroys the previous bud.

### Foe guide

<details>
<summary>Show attack tells and tactics for each foe, including bosses</summary>

| Foe | What to watch for |
| --- | --- |
| Pib | Sleeps at night until you come close or hit it. It raises its knife before a chop. Tripping after a missed charge builds stun. |
| Mold Slime | Swells before lunging. Can poison or split. |
| Regal Slime | Scrunches beneath its glowing crown before healing itself and nearby slimes. |
| Caustic Bloat | Rises beyond sword reach to dart behind you. Its lingering gas deals damage and builds up poison. |
| Sporeling | Headbutts up close and crouches before a long leap. Sometimes it trips. Its blue spores build confusion, reversing movement in both directions. |
| Mimic | Sometimes peeks from under the lid. Open the chest and it hops after you, slaps with alternating tentacles, bites and grabs. When it loses interest, it folds back into a chest where it stopped. |
| Fire Imp | Slashes three times and can leap back. Lifts its orb to breathe fire or draws it back to throw a bouncing fireball. Both build burning. |
| Skeleton Warrior | Swings twice in quick succession. His shield can block or shove. Once it breaks, watch for a two-handed leaping chop. |
| Mud Golem | Give its sweep room and watch for a dash followed by a punch. Dodge the leaping slam, which breaks guard and parry. |
| Fungal Brawler | The small chanterelle one is quick and throws four light punches in a row. The big oyster one is slow and hits hard. Step away when both its fists go up, because the pound breaks a guard. |
| Murkwater Corruptor | Its bulbs swell and brighten before a ring of gas rolls out. The ring hurts and builds up poison. |
| Spine Spitter | Sleeps inside its shell at night. Gapes before firing a spine and leaves a mucus trail. |
| Twinned Centipede | Watch for raised, open pincers before a bite and a crouch before a charge. Bites can cause bleeding. A dust ring signals where it will erupt. |
| [Amphis, Great Twinned Toad](docs/GREAT_TWINNED_TOAD.md) | Stays calm until struck. He lashes with both tongues, slaps and throws his weight around. At half health he can leap twice and spit a stream of flies. |
| [Neruj, Fungal Warden](docs/FUNGAL_WARDEN.md) | Every footfall hurts. One arm coils back before it whips around. Keep away from his swelling blue shrooms and out of the gas from his blue spore balls. When both arms cock back, get clear of the slaps and the slam that ends them. At half health he hauls brawlers out of the ground and hangs back behind them. |
| Larva | Flares its glowing shell and gapes before lunging to bite. |
| [Ljósa, Mother Lantern](docs/MOTHER_LANTERN.md) | The glowing weapon strikes next. When she curls up and shuts her eyes, hide behind a rock to avoid the blinding flash. The fallen lantern is vulnerable as larvae emerge. Switch lock between body and tail tip at any time. Watch for spit when webbed. At half health she heaves, calls more larvae, drops threads and breaks cracked rocks with flashes. |

</details>

### Debug tools

**Debug** in the title and game menus has coordinates, frame timing, the frame watch, the clock and retro filters. Open **Retro Filters** for presets and sliders. Hold Shift or LB for larger steps.

During play, open **Game menu → Debug → Warp to crystal**. Pan with WASD, arrows, mouse drag or left stick. Zoom with the wheel or right stick. Tab or RB cycles between the current map and other non-test maps with crystals. Click a crystal or center it and press Enter or A to arrive facing it.

For bug reports, point at a landmark with **Coordinates** enabled to read its map, placement kind and record number, X/Z, elevation and seed. [Frame timing and captures](docs/VERIFY.md#game-captures-and-timing)

## Editor

Open **Editor** from the title or game menu. Choose **Units**, **Props** (blocking scenery), **Decor** (ground details), **Ground** (terrain, water and areas) or **Interactables** (anything the hero can use) and click to place the preview. Edit geometry, seeds and loot in **Object**. The status bar shows pointer pixels, ground coordinates and cell, hovered object and seed, selection count, camera and frame rate.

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
| Browse **Open map** or a destination list | In **Open map**, choose `test/` for test maps. Type the start of a name, use the wheel, press Up / Down or jump with Home / End. Enter chooses the row and Esc backs out. On a controller, use the left stick, A and B. |
| Choose a **Script** value | Click a chevron field. Type part of a name where **Filter** appears. Use Up / Down and Enter or the left stick and A. Esc or B cancels. |
| Edit **Script** text | Click a pencil field and type. Enter, Tab or a click elsewhere stores it. In dialogue text, Enter adds a line and Ctrl+Enter applies. Esc cancels. |
| Edit any text field | Drag or Shift+arrows to select. Double-click selects a word and triple-click a paragraph. Ctrl moves or deletes by word. Ctrl+A, X, C, V, Z and Y work as usual. |
| Playtest | F5 or sidebar **Play from here** starts at the camera target. The ground menu starts at the clicked point. Esc returns to the editor. |
| Toggle the editor's retro filters | P |

**Reset to Game View** restores gameplay camera framing. Click the map title to edit it or rename the map file. **New**, **Open** and **Back** prompt for unsaved edits. [Map and Look storage](docs/MAP_EDITOR.md#saving-and-loading)

| Editor task | Where to start |
| --- | --- |
| [Favorites](docs/MAP_EDITOR.md#favorites) | Right-click an object to **Add to Favorites**. Right-click its row to rename or remove it. Placed copies survive removal. |
| [Terrain](docs/MAP_EDITOR.md#editor-interaction) and [ponds](docs/WATER.md#editing) | In **Ground**, choose **Sculpt height** or **Paint terrain**. Shift restores level ground or moss. **Eraser** clears textures, borders, shallows and scenery. Use **Stroke border**, **Preview & edit tile** and **Floor dimensions** for edges, materials and size. |
| [Placement](docs/MAP_EDITOR.md#placement) | Place **Fish** in any liquid except lava and mount a **Wall torch** on a wall or pier. Use **Fell from this end** for trunk bridges. |
| [Cave formations](docs/MAP_EDITOR.md#cave-formations) | Find stalagmites, rock shelves, interlocking basalt and solid crystals in **Props** and walk-through crystals in **Decor**. Use **Ground** for lava pools and shallows. |
| [Plank bridges](docs/MAP_EDITOR.md#plank-bridges) | Under **Interactables → Crossings**, choose **Rope bridge** or **Wood bridge**. Set **Yaw**, **Length** and **Width** in **Object**. **Ricketiness** controls plank spacing and sway. |
| [Foe behavior](docs/MAP_EDITOR.md#foe-ai) | Place a foe from **Units**. Where available, use **Object → AI** to set how it waits. Choose **Fight** to face it in a practice arena. |
| [Spawn times](docs/MAP_EDITOR.md#spawn-times) | **Units → Fireflies** places a group. **Object → Spawn time** also applies to foes, birds, rats and fish. |
| [Ladders, gates and loot](docs/MAP_EDITOR.md#other-props-and-fixtures) | **Raise ladder** or **Lower ladder** in **Object**. Right-click an **Iron gate**, **Pickup** or **Chest** to set the opening side or contents. |
| [Travelers and camp](docs/MAP_EDITOR.md#travelers-and-camp) | Place Luido, Wunda and the wolf from **Units → Travelers** and their camp from **Props → Camp**. |
| [Fog doors](docs/MAP_EDITOR.md#fog-doors) | Place a **Fog door** under **Interactables**. Right-click and choose **Set boss** to link Mother Lantern or the Fungal Warden. |
| [Materials and recipes](docs/MAP_EDITOR.md#materials-and-undo) | **Look** edits instances. **Object → Generator** changes individual plants, mushrooms, travelers, camp props, the Great Twinned Toad, the Fungal Warden and his brawlers. **Edit &lt;Model&gt; defaults** or I opens shared settings. |
| [Locations and weather](docs/MAP_EDITOR.md#locations-and-weather) · [Lighting](docs/MAP_EDITOR.md#location-lighting) | In **Ground → Location**, drag a rectangle or click polygon corners. Set light and day/night weather in **Object**. |
| [Areas](docs/MAP_EDITOR.md#area-borders) · [Caves](docs/MAP_EDITOR.md#cave-travel) · [Dialogue and triggers](docs/MAP_EDITOR.md#dialogue-and-triggers) | In **Ground → Area borders**, click three corners to name an area. Click a side to add a point. Place cave doors under **Interactables → Doors** and cliff vines under **Decor → Plants**. Set conversations and triggers in **Script**. |
| [Speakers and portraits](docs/MAP_EDITOR.md#speakers-and-portraits) | Use **Portraits** to pose, light and filter portraits and save versions for different moods. Pair a name with a portrait in **Script → Speakers**. |

## Development

The build, fixed-step loop, camera and XInput loader come from the LTTP sibling. The hero adapts the Soulslike sibling's gait and combat motion. The HUD uses Balthazar and Source Sans 3. [Balthazar license](src/assets/Balthazar-OFL.txt) · [Source Sans 3 license](src/assets/SourceSans3-OFL.txt)

Start with the [contributor instructions](AGENTS.md) and [build and verification guide](docs/VERIFY.md).

| Working on | Guides |
| --- | --- |
| Player experience | [Feeling and discovery](docs/DISCOVERY.md) · [Character systems](docs/SYSTEMS.md) · [UI wording](docs/UI_COPY.md) |
| Equipment and controls | [Interaction and regression checks](docs/UI_REVIEW.md) · [Panel previews](docs/VERIFY.md#panel-previews) |
| World building | [Map editor and file format](docs/MAP_EDITOR.md) · [Water](docs/WATER.md) |
| Creatures | [Model, rig and animation review](docs/CREATURES.md) · [Adding a foe](docs/FOES.md) · [Boss design](docs/BOSSES.md) |
| Amphis, Great Twinned Toad | [Encounter and model](docs/GREAT_TWINNED_TOAD.md) · [Leap study](docs/TOAD_MOTION.md) · [What makes the fight work](docs/BOSSES.md#what-the-toad-teaches) |
| Neruj, Fungal Warden | [Fight and model](docs/FUNGAL_WARDEN.md) |
| Ljósa, Mother Lantern | [Encounter and model](docs/MOTHER_LANTERN.md) · [HUD checks](docs/LANTERN_HUD_PLAN.md) |
