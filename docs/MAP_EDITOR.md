# Map editor design

A `.world` file stores terrain, placements, areas and scripts. [Editor controls](../README.md#editor)

## Code guide

[World](../src/world.zig) owns a loaded map and resolves location references. For a single field or record, use [map settings](../src/map_settings.zig), [names](../src/map_names.zig), [items](../src/map_items.zig), [placements](../src/placement.zig), [grid data](../src/terrain_grid.zig) or [script records](../src/map_script.zig) directly. The [map format](../src/map_format.zig) handles text for both [bundled maps](../src/map_bundle.zig) and [disk files](../src/world_store.zig).

Make edits through [Editor](../src/editor.zig), which owns selection and tracks changes to the live scene. Follow a [menu command](../src/editor_commands.zig) to the relevant [placement](../src/editor_placement.zig) or [area and link](../src/editor_references.zig) operation. [Transactions](../src/editor_transactions.zig) group gestures and apply undo and redo.

## Editor interaction

Hover for placement rules, Look scope, Script effects or the name of a color tab. Tips hide while dragging, editing text or playtesting.

Use the wheel over a long list or drag its scrollbar. The palette and Favorites leave the file buttons and group controls in place. Scrolling keeps the current placement tool active.

In **Script**, the list and details scroll separately. Adding a response, condition or action brings its fields into view. Scroll inside a long dialogue draft to read other lines without moving the caret. Typing brings the caret back into view.

Script text edits in place, and a new line, response, trigger or flag starts with its text ready to type. Clicking elsewhere, Tab, Ctrl+S and F5 keep what you typed. Esc drops it. Lists open beside the field that asked. In a flag list, type a new name and press Enter to create the flag and link it.

Every text field shares [text_edit.zig](../src/text_edit.zig). Undo inside a field covers the typing. After the text is stored, undo covers the whole change.

The palette sorts each tab under headings. Crystals, loot, doors, crossings, fires and arrow targets are under **Interactables**. **Props** are solid, **Decor** never blocks and **Ground** shapes the map. The palette shows the next placement. **Object** shows the selection, which can coexist with a placement tool. Brushes, water, area borders and floor dimensions clear the selection and open **Object**. The command row prioritizes the current gesture and cancellation, then wheel adjustments and shortcuts. Hover over a selection for wheel transforms. An open list takes over the row.

Drag **Ground → Eraser** to restore base texture and inherited borders, erase shallows and clear plants, ordinary rocks, cave formations, loose debris and standalone cliff vines by placement point. Heights, deep water, structures, camp props, wildlife, units, items and interactables survive, including linked and breakable boulders. Undo restores the whole stroke.

Box selection includes outlined terrain cells, even without objects. Copy and paste transfer height, water, cover and borders in one grid-snapped undo step. Pasting identical terrain alone preserves redo. Right-click **Objects only** to exclude terrain.

| Control | Behavior |
| --- | --- |
| Pencil / chevron / paired arrows | Edit text / choose from a list / step through options. A thick border and caret mark typing focus. |
| **Open map** | Choose a map or open `test/` to browse test maps. Choose **Back to maps**, press Esc or use the controller back action to return. |
| **Set destination**, **Drop on location**, **Script** | Lists start at the current value. Green follows focus. A side mark identifies the stored choice. Cancel preserves it. Destination and location drafts need **Apply**. Script choices, switches and typed text apply immediately and support undo. |
| Script **Filter** | Type a partial name. Home and End move the caret, or jump to the first and last rows when empty. |

An asterisk beside **Map Script** marks unsaved changes. The footer reports save results. [UI review checklist](VERIFY.md#editor-ui)

## Map format

Begin with the version. The floor is centered at the origin and measured in metres. Write `at: kind X Z [yaw [scale]]` followed by any `key=value` fields. Yaw is in degrees from +Z. Only `Kind.scaled` kinds accept a scale. Supply a yaw of `0` to set scale without turning the object. Lift is relative to the ground seat. Lean pivots at the foot.

```text
version: 9
name: Example
floor: 54 54
start: 0 3.5 0
at: tree -11.2 6.4 212 1.04 lean=2.5 leanDir=140 seed=88213
at: arch 9.8 -2.8 0 1 w=1.68 d=0.46 top=3.03 missing=4
at: pib -11.5 2 90
at: location 0 0 w=8 d=8 weather=fog nightWeather=moonbeams path=-1,-1:-1,1:0,1:0,0:1,0:1,-1
area_title: Coast
area_border: {"title":"Quarry","path":[[-27,0],[0,-6],[27,0]],"side":"second"}
area_border: {"title":"Grove","path":[[-4,4],[4,4],[0,10]],"side":"inside"}
```

`placement.fieldsOf` defines fields for the writer, parser and Object gauges. Unknown keys and invalid values fail to load. Map titles, script text and favorite names cannot contain embedded nulls. Script text and favorite names must be valid UTF-8. Runtime IDs survive gestures and undo but reset on load.

| Kind | Required dimensions |
| --- | --- |
| Ruin | Half-extents `w`, `d` and height `top` |
| Ramp | Half the climb run `w` and half the width `d` |
| Fog door | Half the width `w` and height `top` |
| Bridge, location | Full dimensions `w`, `d` |

Pickups and chests default to one Cracked Fragment. Use `item=sword` or `item=bow,arrows*12` for custom loot. Armor tags are `patched_cap`, `padded_vest` and `worn_boots`. Ground loot uses `cracked_fragment`. Maps and Favorites accept `cracked_soul` for placements and items and update it on save.

`ground:`, `water:`, `cover:` and `border:` rows start with a zero-based index and fill the entire grid width, even on a small floor. Use 512 cells per row from version 4 onward and 128 in older files. Use `value*count` for runs and `_` for dry water cells. Clear water uses a plain level, `murk/-1` is murkwater at level −1, `lava/-1` is lava and `soup/-1` is fungal soup at the same level. Use `shallow`, `murk-shallow`, `lava-shallow` or `soup-shallow` for a permanent fill at the local ground level. Omitted rows default to level, dry moss. Unspecified borders inherit nearby styles and fall back to soft. [Parser](../src/map_format.zig) · [Placement fields](../src/placement.zig) · [Terrain rules](../src/terrain.zig) · [Pond containment](WATER.md)

Versions 2 to 8 added, in order, height and water, cover, the wider centered grid, border styles, murkwater, shallows and area borders. Version 9 adds [location outlines and local weather](#locations-and-weather) and [location lighting](#location-lighting). Older rows keep their world coordinates. The parser accepts legacy Look overrides for trunk-bridge leaves, puffball gills and stalks, and Mother Lantern slabs, along with pre-v4 pier and wall `missing` keys. The writer drops them.

`climate: showers` enables changing weather and `climate: cave` sets lantern-lit visibility. Caverns have a stone ceiling with hanging stalactites visible from crystal rests. Its height follows the highest terrace. The overhead play and editor views look through it. [Weather](../src/weather.zig) · [Ground fog](../src/weather_fog.zig)

Use **Ground → Skybox** to change the backdrop for one map. **Auto** follows the climate. **Open sky** and **Cavern** override the backdrop and water reflections while preserving weather and visibility. The preview shows the selected colors. Set red, green and blue to 100% for the original tint. **View day** and **View night** only change the sky preview.

Adjust ceiling height and stalactite density in caverns, or cloud cover and star brightness under open skies. Switching modes keeps both sets of controls. **Reset skybox** restores Auto and the original values. Default maps omit the optional `skybox` record. For example, `skybox: cavern red=145 height=8.5 stalactites=60` gives the ceiling a warmer tint.

### Saving and loading

Maps live in `worlds/<name>.world` in the checkout or the [Wanderer data folder](SYSTEMS.md#save-files). The editor saves names starting with `test_` under [`worlds/test/`](../worlds/test/). For example, enter `test_lava_cave` as the filename to save `worlds/test/test_lava_cave.world`. Map links use the filename without the folder or extension. The destination list includes test maps only when editing a test map.

If an older test map is missing or opens the bundled version without your edits, check for `worlds/test_*.world`. Move it into `worlds/test/` with the same filename. If a copy already exists there, compare the two before replacing either one.

Only a missing disk file falls back to its bundled copy. Without `--map`, the game chooses `start` if it is bundled, otherwise the first bundled shipping map alphabetically. An empty shipping list gives an empty floor. The build and warp menu identify `test_` fixtures using the same case rules as map names. Tests may write only paths with the lowercase `test_` prefix. [Map store](../src/world_store.zig) · [Fixture rules](../src/map_files.zig)

- **Rename map file** under the title works on disk maps. **Rename and save** moves the file and updates incoming links without reformatting other maps or losing comments. **New Game**, saves, return doors and Crystalline Buds follow the rename. Cancel **Rename map file** to resume editing the title. The running build retains any embedded copy under the old name.
- **Save As** switches to a separate copy and its floor dimensions. Local links, including clipboard doors, point within the copy.

If the editor cannot read a save from disk, the rename stops and keeps your draft open for another try. If the editor can read the file but cannot load its contents, it leaves that save untouched and lists the skipped slot numbers after renaming. Those slots may still refer to the old filename.

The editor prepares the new map, incoming links and affected saves before replacing any files. It checks each linked file against its original bytes before replacement and removes the old map last. If a write fails, it restores completed replacements in reverse order. If it cannot restore a backup, it keeps the backup beside the affected file and logs its filename. Rollback requires a running editor. A crash or power loss can leave the rename incomplete. [Linked files](../src/world_store.zig) · [Save slots](../src/save_slots.zig)

Shared Look settings save to `src/assets/looks.json` in a checkout or `looks.json` in app data. Checkout discovery searches upwards from the working directory, then the executable directory, for `build.zig.zon` and `src/wardrobe.zig`. `applySavedFields` fills missing fields from embedded checkout defaults. A legacy `hero.json` can supply the outfit. An unreadable `looks.json` uses bundled defaults and blocks saving over the file. [Look store](../src/looks_store.zig)

Saved portraits and speakers go to `portraits.json` in the same two places. If the file is unreadable, the editor starts from the bundled portraits and won’t save over it. [Portrait library](../src/portraits.zig)

## Placement

Placement rerolls the ghost via `jitter.bounds`. A refused click keeps it. A refused drag restores selection. An existing footprint covering most of a candidate blocks placement. Shrinking must leave every placement origin, the hero start and area borders inside. Loader and editor share limits for fixtures and split descendants. [Placement checks](../src/jitter.zig) · [Arena capacities](../src/arena.zig)

`Ground.seat` includes draft for floating props. Fish and floating debris require a liquid other than lava at the cursor, including on flooded ramps. Draining a pond or converting it to [lava](WATER.md#lava) keeps the placements. Fish lose their swimming area and floating debris rests on the bed. The cover brush paints the bed. Grounded crates and barrels block movement. Low planks and floating debris allow passage. Ruin movement and sight use posed height sections, while strikes test posed stones. Tilt updates solid collision bounds, and sight samples boulders at eye height.

### Mushrooms

Under **Props → Mushrooms**, broadcaps, bellcaps and tablecaps block movement at the main stem. **Decor → Mushrooms** holds mushroom clusters, puffballs and shelf fungus. Each of the six types has its own Look and Generator. Open the [Mushroom grove fixture](../worlds/test/test_mushrooms.world) to see them together.

- **Object → Generator** adjusts cap shape and width, stem shape and bend, and gill depth without moving the base. Puffballs use shape, size and spacing.
- **Look** edits cap, gill and stem surfaces, or the single puffball surface. Mixed selections affect only the lead type.
- Model defaults isolate one type and add seed variation. Shared settings save in `looks.json`, placement overrides in the map.
- Older maps keep their `fungusCap`, `fungusGills` and `fungusStalk` overrides on every type with that surface. Older shared materials carry over to each type until it has its own saved settings.

### Fungal snags

**Props → Trees → Fungal snag** is a dead trunk that fungus is taking over. It blocks movement and sight like a snag.

- **Generator** shares the trunk, limb, crown and root choices with the snag. **Spread** sets how far mold and shelves have climbed. **Shelves** sizes the brackets, and **Caps** changes the number of mushrooms at the foot, on the bark and at the break.
- **Look** edits the wood, mold, shelves, caps, gills and stems separately from snags and mushrooms.
- Mold, shelves and bark mushrooms follow each posed trunk segment, so they stay attached when the snag leans. [Growth](../src/fungal_snag.zig)

### Plank bridges

Place a **Rope bridge** or **Wood bridge** under **Interactables → Crossings**. Set **Yaw**, **Length** and **Width** in **Object**. Each end follows its bank, even across terraces. A red outline marks an unusable span, hidden in play. Check for unwalkable landings, terrain through the boards or a grade that needs a longer span.

Both are immediately walkable. Enter at either end. Rails block both sides, gaps support feet and high decks allow passage underneath. Zero **Ricketiness** gives even, steady boards. Increase it for gaps, crooked planks and sway. Rope bridges dip and flex more than timber.

**Seed** changes the board pattern. **Look** edits the planks separately from the rope or timber frame. The map stores `rope_bridge` and `wood_bridge` with full length `w`, full width `d` and optional `ricketiness`. Open [Plank bridges](../worlds/test/test_plank_bridges.world) to try both crossings and the route underneath.

### Other props and fixtures

Crates and barrels are under **Props → Debris**. Planks and floating debris are under **Decor → Debris**. Each has its own **Look**, including the floating versions.

Under **Interactables → Crossings**, place a **Trunk bridge** or **Snag bridge** (`trunk_bridge`, `snag_bridge`) where it should land. Set the starting bank with **Fell from this end** (`fellFromFar=1` for the yaw-facing end). From that bank, use a melee strike or **Interact** with an attack-capable weapon. Editor and game share bank and deck checks. Landing supports walking through the rebound. Steps toward deep water slide along the tapered edge to the bank. [Bridge geometry](../src/bridge.zig)

**Raise ladder** and **Lower ladder** in **Object** or the context menu toggle `raised=1`. A ladder joins a cliff foot to the top of the same sheer face at any height. A lowered ladder is wood. A raised one is telescoping iron, folded at the lip beside its release wheel, and **Look** has a part for each. In the editor, click a raised ladder at the top, where it hangs. Its outline marks the foot. **Interact** from above drops it. The sections fall together at `Ladder.drop_pull` and each locks below the one above, so taller cliffs get more sections and a longer `Ladder.dropTime`. Climbing and routing wait for landing. Dropped ladders stay down across visits and checkpoints. Bake each section on the hanging sheet where it lands and lift it by `Ladder.Stack.lift` through the model transform. [Ladder state](../src/terrain_features.zig) · [Ladder art](../src/ground_art.zig)

Braziers, standing torches, wall torches and frost bowls are under **Interactables → Fire and arrows**, each with its own **Look**. **Put out fire** and **Light fire** toggle `unlit=1` on a brazier, standing torch or wall torch. An unlit fire gives no light until a burning arrow or Firebolt kindles it. Resting, dying and returning to the map restore each fire to its placed state.

A `frost_bowl` chills passing arrows. A `ricochet_stone` turns them. Its **Yaw** aims both faces, and **Re-roll** keeps that angle. The bow sits left of the hero, so leave room for an arrow to strike off center. [Arrow rules](SYSTEMS.md) · [Example map](../worlds/test/test_arrow_puzzles.world)

An `explosive_barrel` is under **Interactables → Fire and arrows**. It blocks movement like a barrel until fire sets it off. Barrels closer than `Blast.chain_reach` set each other off in turn. Stand one behind a wall to shelter whoever is on the other side. [Blast rules](SYSTEMS.md) · [Example map](../worlds/test/test_explosive_barrels.world)

An `iron_gate` opens from opposite its yaw direction. The editor arrow and the latch show the opening side. **Reverse opening side** turns it 180 degrees. The pointed grille slides up between the fixed posts. A raised gate allows travel both ways and stays raised on return visits and in checkpoints. Legacy square stone gateways still load.

A `hook_pole` is under **Interactables → Crossings**. The [hookshot](SYSTEMS.md#hookshot) reaches `hookshot.reach` from the hero's hand to the ring, so stand the pole near the far edge with level ground beside its foot. Put another on the near side if the hero should be able to return. Place the hookshot itself as a pickup or in a chest with `item=hookshot`. [Pole model and landing spots](../src/hook_pole.zig) · [Example](../worlds/test/test_hookshot.world)

Other editor arrows show trunk fall direction, boulder destinations and the hero's starting facing.

Hover over a placed pickup or chest to see each item and its quantity. Right-click a pickup for **Set items** or a chest for **Set contents**, or use the **Object** panel. One prop can mix Cracked Fragments, equipment and Arrows.

### Travelers and camp

Luido, Wunda and the wolf are under **Units → Travelers**. The wagon, tent, campfire, lantern post, log seat, sack, weapon rack and goods table are under **Props → Camp**, and the bedroll is under **Decor → Camp**. They are scenery with no AI. To give one something to say, place a named location around them and bind a conversation to it under [Dialogue and triggers](#dialogue-and-triggers). Move that location with them. Luido, Wunda and the wolf idle in play. By day the wolf stands and sits down now and then, and at night it mostly lies down. At night Luido pulls a stump from his coat and sits until morning. His **Stance** can keep him seated all day. Place the wolf between the wagon's shafts at the same yaw to hitch it.

**Look** edits the material of each part and **Generator** changes its build. Set a different build, dyes or **Seed** for one placement in **Object**. The rack and table can hold different goods and less stock. [Goods](../src/goods.zig) · [Recipes](../src/generation.zig) · [Camp models](../src/camp.zig)

The campfire, lantern post, wagon lamp and Wunda's staff use the game's shared flame and real lights. They cast shadows, stop at walls and count toward the fires a map can hold. Tents and wagons block sight. Open [Luido's camp](../worlds/test/test_camp.world) to see them together.

### Fog doors

Place **Interactables → Doors → Fog door** on level ground with clearance on both sides. Set **Yaw**, **Half width** (`w`) and **Height** (`top`). Right-click **Set boss**, choose a Mother Lantern or Fungal Warden by its hover number and position or select **None**, then **Apply**. Deleting a boss clears links. Copying the door with its boss links the copies.

**Look → Unsealed** and **Sealed** preview independent mist colors and textures without changing gameplay or links. Isolation edits shared defaults.

Mist blocks movement, sight and attacks both ways. **Interact** protects the hero from damage, including burns, through the crossing and briefly afterward. Timed bosses must spawn first. Crossing seals all doors linked to that boss until it dies. Mist fades on death and returns with foes after rest or rising. Unlinked doors never seal. Crystal close-ups hide doors and linked bosses.

Each map-local `boss` number links one boss to any number of doors.

```text
at: fog_door 0 0 90 w=1.7 top=2.4 boss=1
at: mother_lantern 8 0 boss=1
```

### Favorites

Favorites preserve seed, transform, shape, recipe, Look, contents and spawn time. Copies omit position, crystal and door names, destinations, boss links and boulder targets. Fish, rats and birds vary by position. Terrain-facing objects and wall torches adapt to the new site. Locations and the hero start are ineligible.

Favorites save immediately outside map undo in `src/assets/favorites.json` (checkout) or `favorites.json` (app data). Each entry pairs a name with an `at:` record body. Unreadable files disable saving and leave the tab empty. Confirming **Remove** permanently deletes the favorite and keeps placed copies. [Favorites store](../src/editor_favorites.zig)

### Rocks

Boulders, rocks and small rocks come in two shapes. The default is angular, broad at the foot and slanted on top. **Make round** stores `round=1`. **Make angular** removes that field. A boulder linked to a location is always round, because it drops and rolls. [Rock meshes](../src/scenery.zig)

**Flashes to break** counts phase 2 [Mother Lantern](MOTHER_LANTERN.md#the-fight-in-code) flashes that reach the boulder. `brittle=1` or `brittle=2` starts with a crown split. A two-hit rock gains another branch on first impact. Broken rocks return with foes. Leave some at zero for permanent cover.

### Cave formations

Open [Basalt and crystals](../worlds/test/test_formations.world) to see the solid pieces together, or [Cinder Hollow](../worlds/test/test_lava_cave.world) for [formations](../src/formations.zig) beside lava pools and shallows.

- **Props → Rocks** includes **Stalagmite** and **Rock shelf**. They block movement. Use **New seed** to change their shape.
- **Props → Basalt** holds columns, a single column, a row, a trio and low stubs. All five are cut from one hexagonal grid. They place upright at the same turn and size, so pieces lock together. Turn them in steps of 60° and keep their scales equal to stay on the grid. The seed varies only the heights and shading. **Re-roll** and **Duplicate** keep their turn, lean and size.
- **Props → Crystals** holds a spire, a crown, a cluster and a ridge. They block movement, and the spire and crown also block sight. The seed varies the number of crystals, their layout and their color. Each has its own **Look**. Set its range of colors under **Variation**.
- **Decor → Crystals** includes **Crystal growth**, **Floor crystals** and **Wall crystals**. These allow passage and have no rest action. Aim at the foot of a cliff or near a wall or pier to snap wall crystals to the face. Adjust **Lift** to set their height.
- Every piece has its own **Look** and isolated preview. Change the color of a single piece or edit the defaults for its type.
- Older maps keep their `spar`, `basalt`, `rock`, `debrisWood`, `bark`, `leaves`, `wood`, `heartwood`, `stone` and `bowl` overrides. Older shared settings carry over to each type until it has its own.

### Foe AI

Hover over a placed foe to see its name, health, AI and spawn time. For foes with a choice of waiting behavior, use **Object → AI**. The [map fields](../src/placement.zig) allow `ai=` only on those foes.

[**Units → Mimic**](FOES.md#mimic) waits for **Open chest**. Rotate its latch toward the player’s approach. It shares **Wood** and **Trim** with chests and awards Fragments like other foes. Reroll its seed to vary the tentacles that emerge from the back. Choose **Fight** to start with the Mimic awake.

| AI | Before combat | Map value |
| --- | --- | --- |
| Idle junkyard dog | Alternates between standing still and wandering close to home at the same elevation. This is the default. | `ai=idle_junkyard_dog` |
| Idle | Stays where placed until it spots the hero. Use this for an ambush behind cover. | `ai=idle` |
| Idle neutral | Holds its ground and lets the hero pass until struck. | `ai=idle_neutral` |

The Twinned Centipede, Mother Lantern and Fungal Warden have fixed **Idle** behavior. The editor shows the centipede above ground so you can see both heads while placing it. It starts underground in play. The Great Twinned Toad always uses **Idle neutral**.

[**Units → Murkwater Corruptor**](FOES.md#murkwater-corruptor) also has a fixed AI. It pulses in place even on dry ground. For splashes around the roots, place it in **Murkwater shallows**.

### Spawn times

Each **Fireflies** placement anchors a small group. **Scale** adjusts their roaming area, **Lift** sets the height above the ground or water, and **Seed** varies their flight and pulses. They default to **Dusk and night** and fade at the edges of their window.

**Spawn time** in **Object** also applies to foes, birds, rats and fish. **Any time** places units when the map loads. For other settings, the unit appears once its window opens and the hero is out of range. It stays active after the window closes. Resting or rising rearms timed foes along with the usual foe reset.

The clock windows are **Dawn** (5–7), **Day** (7–17), **Dusk** (17–19), **Night** (19–5) and **Dusk and night** (17–5). Map records use `spawnTime=`, such as `at: pib 3 0 spawnTime=night`. Omitted values use the placement's default.

## Live edits and baking

Editor and game derive faceted cliff corners and terrace joins from saved levels. Sampling and collision follow those edges. Ladder landings and cave fixture faces retain their placement shapes. [Ground](../src/terrain.zig) · [Corners](../src/terrain_corners.zig) · [Ramps and ladders](../src/terrain_features.zig) · [Movement](../src/terrain_movement.zig) · [Cliff mesh](../src/ground_art.zig)

A changed placement hides its baked range and draws a cached specimen. `grove.liveMatrices` keeps trunk feet pinned and supplies live shadow transforms. After the gesture settles, a worker rebakes affected batches. The main thread swaps the result and keeps newer edits live. Fixture-only edits reuse scenery, as do terrain edits that preserve placement heights, floating motion and plant fog anchors. The depth under a floating prop can change how far it bobs even when its seat stays level. [Editor view](../src/editor_view.zig) · [Scenery batches](../src/grove.zig)

Boughs and snag prongs start with a closed ring centered on the posed trunk. Each ring shares its joint’s wind motion, so twig bases follow their parent bough and leaves follow their attachment points along the stem.

Footsteps fold ground plants around their roots. Each point can travel only a fixed distance under pressure, so tall stems bend through a smaller angle than short blades. Wind still moves them independently. [Foliage motion](../src/foliage.zig)

Transform-only edits refresh collision and sight on built ground before the mesh bake. Geometry edits reuse the material cuts while the loaded arena and the map's material overrides match. Editor bakes skip pursuit routing. Terrain caches use the ground build serial. `Arena.sightRevision` tracks ground serial, layout generation and trunk recipes. Ground cover IDs map to `wardrobe.Part` names in the ground texture. [Arena loads and sight](../src/arena.zig) · [Map texture](../src/lighting_upload.zig)

Reuse the map texture while ordered opaque blocks, landed boulders and gate lintels match. The [map texture](../src/lighting_upload.zig) repacks if light rows exceed its width or fires change bins. Within a bin, update only the brazier row. Ground textures and visible location lights update independently. Include every trunk and blocker crossing eye height above the base floor regardless of root elevation. [Layout refresh](../src/editor_view.zig) · [Shader packing](../src/lighting_map.zig)

F5 and both **Play from here** actions flush edits, check the start against active trunk recipes and prepare routing. Maps with foes build waypoints on entry, others on first detour. Playtests use a separate character and draft map. Esc restores selection, camera and undo. An invalid start keeps the editor open. **New Game** checks the saved adventure start. Blocked starts at launch open the editor for repair. [Editor session](../src/editor_session.zig) · [Startup](../src/main.zig)

Choose **Fight** on an enemy’s **Object** or **Look** panel to face it in a temporary, open arena. In the isolated viewer, Enter or the controller’s confirm button also starts the fight. A selected foe keeps its appearance. The isolated viewer uses the draft defaults. The opponent starts alert, even if it normally waits for nightfall or for the hero to attack. Retry after death to start a fresh bout. Esc returns to the same panel with the draft, selection, camera and undo history intact.

## Materials and undo

Under **Ground → Paint terrain**, choose **Fungal dirt** (`fungal_dirt`) or **Dark fungal dirt** (`dark_fungal_dirt`). Both have pale threads that continue across their shared edges. **Preview & edit tile** adjusts each material independently.

**Look** edits selected instances of the lead model. Isolation edits shared defaults. Maps store explicit overrides (`leaves.red=120`, `crown=weeping`). **Use the default** clears a part. Step past the last Generator option to inherit that row. Mother Lantern shares shape but allows individual colors. Overflowing parts cycle in one row.

In isolation, use M or RT for the next model, Tab or RB for the next part or Generator, and C or right stick click to switch panels. Drag the model or use WASD or the arrows to orbit. On a controller, press LB to switch the left stick from orbiting to adjusting values. Move up or down to select a row and left or right to change it. Press LB again to resume orbiting. [Recipes](../src/generation.zig) · [Look panel](../src/editor_look.zig)

For the [Great Twinned Toad](GREAT_TWINNED_TOAD.md#static-model-in-the-editor), choose **Object → Generator → Lash** to expose both tongues. The [Fungal Warden](FUNGAL_WARDEN.md#editing-him) can hold a pose from each of his attacks.

Select anything under **Interactables** to edit its Look. **Crystalline Bud** opens shared defaults for buds that grow on death. Adjust the crystal, stalk and petals, or motes in the preview.

In **Texture**, click a swatch or cycle patterns with E or the controller's X button. **Smoothness**, **Shade variance** and **Pixel size** tune the selected pattern.

`wardrobe.Cuts` keeps each active part override in a stable slot. Material edits update `materialData` and roll back if slots run out. Stone carries its slot in vertex alpha because its UVs encode fog and variation. Falling bridge geometry bakes in wood and cut-face patterns. [Materials](../src/wardrobe.zig)

Gestures and Look edits share one undo stack. Placement undo preserves touched records and their order. Save writes map and shared Look files independently. **New** and **Open** prompt for map edits and carry the shared Look draft forward.

## Crystal names

Select a crystal and choose **Name crystal** in **Object** or the right-click menu. Apply a blank name to restore **Crystal**. Names can include spaces and punctuation. The map stores the optional `crystalName=` field with percent encoding, so `High Tide` becomes `High%20Tide`. The name appears when resting and under the area title in the save slot.

## Cave travel

Place **Interactables → Doors → Cave door** at a cliff foot to recess it into the rock. Dragging or a group transform turns a moved cliff entrance to face its new cliff. Use **Add door vines** or **Remove door vines** from **Object** or the right-click menu. **Decor → Plants → Cliff vines** are a separate decoration with their own Look. The seed varies the entrance or vegetation. Removing the cliff preserves the placement.

Right-click **Name door**. On the source, use **Set destination** to choose a map and named door or **Hero start**. **This map** links locally. Records use `doorName=`, `destination=` (filename stem) and `targetDoor=`. Names are unique per map ignoring case. Use letters, digits, hyphens and underscores.

Renaming updates local links immediately and other maps on save. Clearing a name removes incoming links. Deleting a door removes local incoming links. Pasted **This map** links require a matching door name.

An arrival door without a destination returns to the source entrance. Unlinked, unnamed entrances use the Undercroft. When an arrival goes to **Hero start**, an unlinked `cave_exit` can return to the source entrance. Visited map state lasts for the session. A return to the map just left can reuse its waypoint graph when obstacle geometry still matches. [Travel and return links](../src/cave_travel.zig)

## Locations and weather

With **Ground → Location**, drag a rectangle or click at least three corners and click the first point to close. Right-click to undo a point while drawing. Esc or undo discards the drawing. Select an outline to drag a corner, click an edge to insert a point or right-click a corner to remove it. Keep the edges from crossing. Locations have no collision.

The [example map](#map-format) cuts one corner out of an eight-metre square. `path` lists up to 32 local X,Z pairs separated by colons. Each axis runs from −1 to 1 about the placement center, scaled by half the width or depth. Omit `path` for a rectangle. Name the location with `locationName` to reference it in a script or link a boulder.

Use **Object → Day weather** (`weather`) and **Night weather** (`nightWeather`) independently. **Moonbeams** is night only. Above ground, the last overlapping location with an explicit setting for that time wins. **Map default** lets earlier choices through. Weather fades as the hero crosses the outline, and the underlying map weather keeps advancing. Caves ignore these overrides. [Location lookup](../src/arena.zig) · [Weather transitions](../src/weather.zig)

**Showers** runs a changing weather cycle. **Light rain**, **Rain**, **Storm** and **Fog** last while the hero stays inside. **Clear** keeps the sky clear. **Fair**, **Clearing** and **Birds** repeat their outdoor phases. On the Coast, the Great Twinned Toad’s clearing uses `weather=light nightWeather=moonbeams`. A separate night light on the same polygon gives the ground a soft blue tint.

## Cave-ins

Draw and name a [location](#locations-and-weather). Place and select the boulders, then use **Drop on location** to link them to it. When pasting a linked boulder into another map, include its named location in the selection or use a map that already has the location. `rollTo=x,z` rolls a linked boulder from its authored position to that point. Landed boulders block movement, strikes and sight.

A group normally drops on location entry. A trigger can take over that group with **Collapse linked boulders**, which starts the fall and waits for it to settle. Assign all of the trigger's condition targets and require only one state for each flag. Follow with **Turn toward boulders** or **Open dialogue**. **Hold hero** suppresses gameplay input while letting the hero clear a blocked landing. **Linked boulders settle** can trigger another sequence after landing. [First cave example](../worlds/first_cave.world)

## Location lighting

In **Object**, raise a [location’s](#locations-and-weather) **Light** from **Off**. Choose **Tint** and adjust **Edge fade**. **Roundness** brings the light toward an oval without shrinking trigger or boulder boundaries. Lights need no name, script or visible prop.

**Light hours** offers **Always** or **Night only**. **View day** and **View night** preview lighting without changing weather, schedule or playtest time. Overlapping lights mix. **Night sight → Extended** increases visibility up to daytime range inside the light, as in the Coast toad arena. Sight fades at the edges and respects walls, terrain and blindness. Choose **Normal** for ordinary range.

Locations store `light`, `lightFade` and `lightRound` as percentages, `lightTint` as a swatch index, `lightNight=1` for night only and `lightSight=1` for extended sight. Unlit locations keep their old behavior.

## Area borders

In **Ground → Area borders**, click three corners inside the map. The third click closes the triangle and opens **Name area**. The surrounding area keeps its title. Click any side to add another point, then drag it to reshape the area. Keep at least three corners. While drawing, right-click to take back a point or press Esc to cancel.

To split an area, start on a map edge or Shift-click an existing border. Click corners inside one area and finish on its boundary. Choose the side to name. Right-click inside an area to rename it or name the first area. Trigger references follow renames.

Drag square handles to move points. Click or drag a line to insert one. Right-click to delete. Endpoints slide along the divided edge and cannot be deleted. Attached borders follow. A red handle marks a crossing and holds the last valid shape. Esc cancels. Each edit undoes in one step.

From version 8 onward, the map stores a starting `area_title` for the whole floor and one `area_border` record per additional area. Each path lists X/Z coordinates. With `"side":"inside"`, the last corner connects back to the first. The corners stay fixed when the floor resizes. The innermost area supplies the title, including on its border.

For splits, the first side follows the drawn path and returns along the polygon perimeter. The second follows the path in reverse. Every split covers the same space as its parent, with the newer area taking priority on the shared edge. Floor-edge endpoints follow an edge when the floor resizes. An optional `anchors` pair preserves endpoints whose original attachment differs from the current floor, with values `interior`, `x`, `z` or `corner`. Script actions can still show a title, including on maps with area borders.

Area titles follow the hero's grounded position. A new game shows the starting area's title on first movement. On a crossing, the destination title appears after the hero stays on that side for a moment. New checkpoint labels use the area at the hero's saved respawn position. [Area geometry](../src/areas.zig) · [Coast map](../worlds/start.world)

## Dialogue and triggers

Use **Script → Dialogue** for lines, [speakers and portraits](#speakers-and-portraits) and response links. The selected conversation lists its lines beneath it. A line without a name shows its first words, and an unnamed trigger shows its event. Responses can set flags or end dialogue. Add conditions to a response to show it only when they hold. If a line has responses but none can show, it follows **Continue to**. **Preview** starts at the selected line with every flag clear. **Add trigger** can bind a conversation to interaction at a named location. Events also include map load, location entry, chest opening, a dialogue line appearing and conditions becoming true. Conditions can check flags and completed conversations. Actions run in order. **Open dialogue** can start at any line, and later actions wait for the dialogue to close. On simultaneous events, higher-priority rules start first. Repeating entry rules rearm on exit.

**Dialogue line appears** starts its actions while the dialogue is open. Flags and waits run at once. Anything else waits until the dialogue closes. **Open shop** opens a shop, which has no stock yet. [Shop](../src/shop_view.zig)

To open a shop from a response, have the response set a flag. Add a repeating **Conditions become true** trigger for that flag that clears it and opens the shop.

**Enter a location** and **Exit a location** accept named areas and locations. Filter by crossing edge or require **Settle time** on the new side. Crossing back cancels the wait.

| Trigger | Position used |
| --- | --- |
| Area crossings, location exits, filtered or delayed entries | Grounded hero position, including after stepping off a ladder |
| Any-edge, zero-delay entry into a placed location | Immediate hero position |
| Interaction / chest opening | Hero / chest position. Both accept areas. Nearby objects take priority over an Interact trigger. Climbing, crossing a fog door, cave travel, roots and a Mimic’s grip prevent scripted interaction. |
| **Linked boulders settle** and boulder action targets | Placed locations only |

The coast intro uses **New game starts** with **Wake hero**. **Clear equipment** removes the loadout, armor, arrows and memorized spell and locks Tome equipment changes. Collecting equipment unlocks that item in the Tome. **Open a chest at a location** matches the chest position, and **Collect chest contents** grants the loot from the triggering chest.

Scripts are stored as `dialog_line:`, `trigger:` and `script_flag:` records. `script_ids:` preserves allocation history so checkpoints cannot transfer deleted records' progress to replacements. F5 runs the draft script in a playtest. [Script records](../src/map_script.zig) · [Script runtime](../src/script.zig) · [Dialogue fixture](../worlds/test/test_dialogue.world) · [Coast example](../worlds/start.world)

## Speakers and portraits

The **Portraits** tab opens a workspace for every dialogue portrait. Choose a figure or one of its saved versions, then set the camera angle, lighting, background, filter and expression. Figures without a face have no **Expression** controls. In the preview, left-drag turns the figure, right-drag moves it and the wheel zooms.

**Save** changes the portrait on every line and speaker that uses it. **Save as new** adds a named version, such as `Pib (mad)`, and leaves the original alone. Give each line its own version to change a character’s expression during a conversation.

**Script → Speakers** pairs a name with a portrait. Any line on any map can use the speaker, and changing the speaker updates them all. To vary one line, choose another **Portrait** there. **Save speaker** on a line turns its current name and portrait into a reusable speaker. Thoughts written in code use the Wanderer’s speaker.

Portraits and speakers are shared between maps and take their colors from the figure’s Look. A line stores the saved record’s ID along with its own name and figure. If the version or speaker is deleted, the line falls back to those. [Portraits workspace](../src/editor_portraits.zig) · [Portrait rendering](../src/hero_view.zig) · [Expressions](../src/expression.zig)
