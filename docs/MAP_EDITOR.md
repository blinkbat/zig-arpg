# Map editor design

A `.world` file stores terrain, placements, areas and scripts. [Editor controls](../README.md#editor)

## Rules

### Editing and undo

- Make edits through [Editor](../src/editor.zig), which owns selection and tracks changes to the live scene. [Transactions](../src/editor_transactions.zig) group gestures and apply undo and redo.
- Gestures and Look edits share one undo stack. Undo restores a whole stroke or drag, and placement undo preserves touched records and their order.
- A refused click keeps the ghost. A refused drag restores the selection.
- Floors run from 8 to 1024 m a side and stay centered at the origin, so resizing trims or extends opposite sides together and nothing else moves. Shrinking must leave every placement origin, the hero start and area borders inside. Undo brings back the ground it cut off.
- Loader and editor share limits for fixtures and split descendants. A map holds up to 65,536 trees, 8192 props, 8192 ramps, 4096 ruins, 4096 foes, 4096 fires and 1024 each of gates, bridges, ladders, cave mouths, chests, crystals and locations. [Placement checks](../src/jitter.zig) · [Arena capacities](../src/arena.zig)
- Every text field shares [text_edit.zig](../src/text_edit.zig). Undo inside a field covers the typing. Once stored, undo covers the whole change.

### Format and storage

- Unknown keys and invalid values fail to load. `placement.fieldsOf` defines fields for the writer, parser and Object gauges.
- Map titles, script text and favorite names cannot contain embedded nulls. Script text and favorite names must be valid UTF-8.
- Runtime IDs survive gestures and undo but reset on load.
- Test maps start with `test_` and live in [`worlds/test/`](../worlds/test/). Map links use the filename without folder or extension. Tests may write only paths with the lowercase `test_` prefix. [Fixture rules](../src/map_files.zig)
- Only a missing map falls back to its bundled copy. If a shared file is unreadable, the editor uses bundled Looks or portraits, or an empty favorites list. It refuses to overwrite the unreadable file.

### Looks

- Every prop and decor type has its own Look slot and isolated preview. Isolation edits shared defaults. **Look** on a selection edits instances of the lead model.
- Older maps' shared overrides (`fungusCap`, `fungusGills`, `fungusStalk`, `spar`, `basalt`, `rock`, `debrisWood`, `bark`, `leaves`, `wood`, `heartwood`, `stone`, `bowl`) still work on the types with that surface. Older shared settings carry over to each type until it has its own.

### Baking and caches

- Editor and game derive faceted cliff corners and terrace joins from saved levels. Sampling and collision follow those edges. Each cliff face keeps a fixed texture direction as the camera moves. Ground that a ledge hides from the camera darkens where it comes back into view, and top edges lighten slightly, so drops read in daylight. [Terrain rim](../src/surface.frag)
- Keep trunk feet pinned. Each bough starts with a closed ring on the posed trunk, and ring, twigs and leaves share the joint's wind motion.
- Ruin movement and sight use posed height sections. Strikes test posed stones. Tilt updates solid collision bounds. Sight samples boulders at eye height.
- **Ground relief is drawn, never simulated.** [relief.zig](../src/relief.zig) builds a height lattice from the painted styles, and the [vertex shaders](../src/relief.glsl) lift everything standing on it by the same amount. Movement, collision, sight, shadows and fog use the level ground beneath, so relief can't change play. Water, its banks and the floor's edge stay level. Tops split on the lattice's own triangles, which keeps cliffs and scenery on the surface.
- **Cliff rims** carry the upper ground's paint over a narrow bevel. Moss has a fuller edge, sand hangs a little lower and hard ground stays close to the wall. Grass grows in scattered tufts and river gravel has occasional pebbles. Adjacent faces share the same profile at each corner. The lip tapers away at ends and leaves ladders and waterfalls clear. Painting near a cliff rebakes only the rims. [Cliff mesh](../src/cliff_rim.zig)
- Include every trunk and blocker crossing eye height above the base floor, regardless of root elevation.
- Bake each ladder section on the hanging sheet where it lands and lift it by `Ladder.Stack.lift` through the model transform.

## Editor interaction

The map stays at window resolution as you zoom out. A filter preview can still add pixelation. Past the play camera, the editor skips multisampling, cast shadows and water reflections. Zoom back in to check lighting and reflections. Playtests and isolated Look previews keep their usual rendering.

On floors wider than 256 m the wheel zooms out farther, in step with the wider side. Ground, water and scenery beyond the loaded area show as [simplified chunks](../src/distant_chunks.zig) in the same colors, with a few blocks standing in for each tree, ruin or large prop. They catch up with edits a few chunks a frame, nearest first. Zoom in to place or judge details. The game never shows them.

The top bar switches between **Map**, **Script**, **Portraits** and **Sounds** from anywhere in the editor. Unsaved portrait or sound changes ask first, then the switch continues.

[Sounds](SOUNDS.md) lists everything in the game that makes a sound. Pick an action or dialogue line, then add library sounds, record, layer and edit. Sound edits have their own save and undo history.

- **Palette.** Tabs sort under headings. Crystals, loot, doors, crossings, fires, arrow targets, hook-poles and breakables are **Interactables**. **Props** are solid, **Decor** never blocks and **Ground** shapes the map. The palette shows the next placement and **Object** the selection, and both can coexist. Brushes, water, area borders and floor dimensions clear the selection and open **Object**.
- **Scrolling.** Use the wheel over a long list or drag its scrollbar. The placement tool stays active. In **Script**, list and details scroll separately.
- **Field labels.** A small label sits on the top edge of a field when there is no separate caption. It stays visible as you type or choose a value. In Script, the label identifies what a condition checks or an action needs, such as a flag, conversation or duration.
- **Tips.** Hover for placement rules, item and foe stats, Look adjustments, Script conditions and actions, portrait settings or sound actions and effects. Tips hide while dragging, editing text or playtesting. The command row prioritizes the current gesture and cancellation, then wheel adjustments and shortcuts.
- **Text.** Script text edits in place, and a new line, response, trigger or flag is ready to type. Clicking elsewhere, Tab, Ctrl+S and F5 keep what you typed. Esc drops it. In a flag list, type a new name and press Enter to create and link it.
- **Eraser.** **Ground → Eraser** restores base texture and inherited borders, erases shallows and clears plants, ordinary rocks, cave formations, corpses, loose debris and standalone cliff vines by placement point. Heights, structures, camp props, wildlife, units, items and interactables survive, including skeletons and linked or breakable boulders. The brush skips deep water, but removing supporting shallows can [drain the pond above](WATER.md#containment) in the same undo step.
- **Smooth or rumple.** Ground rises and falls gently until painted. **Ground → Smooth or rumple** paints **Smooth** for buildings and paths, **Rolling** for broad swells and **Rumpled** for short bumps. Shift restores **Natural**. The eraser leaves relief alone.
- **Box selection** includes outlined terrain cells. Copy and paste transfer height, water, cover, borders and relief in one grid-snapped undo step. Right-click **Objects only** to exclude terrain. Pasting identical terrain alone preserves redo.

| Control | Behavior |
| --- | --- |
| Pencil / chevron / paired arrows | Edit text / choose from a list / step through options. A thick border and caret mark typing focus. |
| **Open map** | Choose a map or open `test/`. **Back to maps**, Esc or the controller back action returns. |
| **Set destination**, **Drop on location**, **Script** | Lists start at the current value. Green follows focus and a side mark shows the stored choice. Destination and location drafts need **Apply**. Script choices, switches and typed text apply immediately and support undo. |
| Script **Filter** | Type a partial name. Home and End move the caret, or jump to the first and last rows when empty. |

An asterisk beside **Map Script** marks unsaved changes. The footer reports save results. [UI review checklist](VERIFY.md#editor-ui)

## Map format

Begin with the version. The floor is centered at the origin and measured in metres. Write `at: kind X Z [yaw [scale]]` followed by any `key=value` fields. Yaw is in degrees from +Z. Only `Kind.scaled` kinds accept a scale, and it needs a yaw before it. Lift is relative to the ground seat. Lean pivots at the foot.

```text
version: 10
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

| Kind | Required dimensions |
| --- | --- |
| Ruin | Half-extents `w`, `d` and height `top` |
| Ramp | Half the climb run `w` and half the width `d` |
| Fog door | Half the width `w` and height `top` |
| Bridge, location | Full dimensions `w`, `d` |

- **Loot.** Pickups and chests default to one Cracked Fragment. Choose a tag from [`Item`](../src/map_items.zig), add `*count` for a stack and separate entries with commas. Use each tag once and counts from 1 to 255. Examples include `item=chipped_fragment*2,prismatic_fragment`, `item=bow,arrows*12` and `item=flame_bow,ice_arrows*6`. Use the [ring](../src/rings.zig) name for a ring, such as `copper_band`, and append `_scroll` to a spell name, as in `firebolt_scroll`. `cracked_soul` is accepted and saves as `cracked_fragment`. A pickup or chest can also hold one [note](#notes), written as `note=<title>:<text>` with both parts percent-encoded. `item=none` leaves only the note.
- **[Weapon variants](SYSTEMS.md#weapon-variants).** Use the variant’s own item tag. All bows share two [ammunition stacks](SYSTEMS.md#bow-ammunition), `arrows` and `ice_arrows`.
- **Grid rows.** `ground:`, `water:`, `cover:`, `border:` and `relief:` start with the row and its first cell, both counted from the middle of the floor. `cover: -3 5 sand*4` paints four half-metre cells three rows toward -Z and five cells toward +X. Use `value*count` for runs and `_` for dry cells. Omitted cells are level, dry moss. Unspecified borders inherit nearby styles, then soft. Unspecified relief is `natural`, and the others are `smooth`, `rolling` and `rumpled`.
- **Water values.** A plain level is clear water. `murk/-1`, `lava/-1` and `soup/-1` set kind and level. `shallow`, `murk-shallow`, `lava-shallow` and `soup-shallow` fill permanently at the local ground level.
- **Versions** 2 to 8 added, in order, height and water, cover, the wider centered grid, border styles, murkwater, shallows and area borders. Version 9 adds [location outlines and local weather](#locations-and-weather) and [lighting](#location-lighting). Version 10 counts grid rows from the middle and allows floors up to 1024 m. Before it, a row had only its zero-based index and filled the whole grid: 512 cells from version 4, 128 before. Older rows keep their world coordinates.
- **Legacy, dropped on save:** Look overrides for trunk-bridge leaves, puffball gills and stalks, and Mother Lantern slabs, and pre-v4 pier and wall `missing` keys.
- **Climate.** `climate: showers` enables changing weather. `climate: light_fog` drifts between fair spells and thin fog. `climate: cave` sets lantern-lit visibility under a stone ceiling whose height follows the highest terrace. Overhead views look through it. [Weather](../src/weather.zig) · [Ground fog](../src/weather_fog.zig)
- **Tall scenery.** Trees, ruins, posts and other tall scenery show whole once the hero sees any ground they cover on screen. Objects wider than they are tall, such as long walls, show column by column. [`showWhole`](../src/grove.zig)
- **Skybox.** **Ground → Skybox** changes the backdrop and water reflections while preserving weather and visibility: **Auto** follows the climate, or choose **Open sky** or **Cavern**. Set red, green and blue to 100% for the original tint. Caverns have ceiling height and stalactite density. Open skies have cloud cover and star brightness. **Reset skybox** restores Auto. Example: `skybox: cavern red=145 height=8.5 stalactites=60`. Default maps omit the record.

[Parser](../src/map_format.zig) · [Placement fields](../src/placement.zig) · [Terrain rules](../src/terrain.zig) · [Pond containment](WATER.md)

### Map options

Choose **Ground → Map options**. Drag the sliders or use the step buttons in **Object**. The editor previews the hour. Open [**Weather settings**](#weather-settings) to preview the weather, or playtest to see the clock in motion. **Reset map options** restores the defaults in one undoable edit and leaves the skybox alone.

- **Climate** sets the outdoor default to **Clear**, **Showers** or **Light fog**. **Cave** keeps the map dark during play and hides the weather controls. Switching back restores your outdoor choices.
- **Day weather** and **Night weather** each start at **Use climate**. Pick any [weather preset](#locations-and-weather) for that time. A location with an explicit setting takes priority. Moonbeams are available at night only.
- **Day cycle → Running** follows the shared clock. **Start time** applies when a new game or playtest begins here. **Default** keeps the usual 09:00 start for new games and early afternoon for playtests. Travel and saved games keep their own time.
- **Day cycle → Fixed** holds the chosen hour for lighting, sight, weather, timed units and the dial. It defaults to noon. The shared clock continues in the background, so time passes elsewhere.
- **Day length (min)** sets how many real minutes a full day and night take on the shared clock while playing this map. Choose 1 to 60 minutes in half-minute steps. The default is 8½ minutes.

The optional map record `options: cycle=fixed hour=17 dayMinutes=12 weather=light nightWeather=moonbeams` sets the hour on a 24-hour clock. Maps with default options omit this record. Climate and skybox keep their own records.

### Saving and loading

- **Location.** Maps live in `worlds/<name>.world` in the checkout or the [Reverie data folder](SYSTEMS.md#save-files). Names starting with `test_` save under `worlds/test/`. The destination list shows test maps only when editing one.
- **Stray test maps.** If an older test map is missing or opens without your edits, move `worlds/test_*.world` into `worlds/test/`. Compare the two if a copy already exists there.
- **Default map.** Without `--map` the game chooses `start` if bundled, otherwise the first shipping map alphabetically, otherwise an empty floor.
- **Rename map file** works on disk maps. It moves the file and updates incoming links without reformatting other maps or losing comments. **New Game**, saves, return doors and Crystalline Buds follow. [Dialogue recordings](SOUNDS.md#what-makes-a-sound) keep the old filename and appear under **Other maps**. The running build keeps any embedded copy under the old name.
- **Rename safety.** The editor refuses a filename if a checkpoint remembers both maps, even when the destination file is gone. This keeps their progress and return doors separate. The editor prepares all changes first and moves each linked file aside to check its original contents before publishing the replacement. The old map goes last. A failed write rolls back without overwriting a competing edit. An unrestorable backup stays beside its file with its name logged. A crash or power loss can leave the rename incomplete, with a file still under its temporary name. If a save can't be read from disk, the rename stops and keeps your draft. A save that reads but can't load is left untouched and its slot listed, and may still refer to the old filename.
- **Save As** switches to a separate copy with its own floor dimensions. Local links, including clipboard doors, point within the copy.
- **Shared Looks** save to `src/assets/looks.json` in a checkout or `looks.json` in app data. Checkout discovery searches upwards from the working directory, then the executable's, for `build.zig.zon` and `src/wardrobe.zig`. `applySavedFields` fills missing fields from embedded defaults. A legacy `hero.json` can supply the outfit. Save writes map and Look files independently. **New** and **Open** prompt for map edits and carry the Look draft forward.
- **Portraits and speakers** save to `portraits.json` in the same two places.

[Map store](../src/world_store.zig) · [Save slots](../src/save_slots.zig) · [Look store](../src/looks_store.zig) · [Portrait library](../src/portraits.zig)

## Placement

- Placement rerolls the ghost via `jitter.bounds`. An existing footprint covering most of a candidate blocks it.
- `Ground.seat` includes draft for floating props. Fish, jellyfish and floating debris need a liquid other than lava at the cursor, including on flooded ramps. Jellyfish also need enough depth for their bell, so shallows refuse them. Draining a pond or converting it to [lava](WATER.md#lava) keeps the placements: fish and jellyfish lose their swimming area and debris rests on the bed.
- Grounded crates and barrels block movement. Low planks and floating debris allow passage. The cover brush paints the bed.
- Editor arrows show trunk fall direction, boulder destinations, gate opening side and the hero's starting facing.

### Mushrooms

**Props → Mushrooms** has broadcaps, bellcaps and tablecaps, which block movement at the main stem. **Decor → Mushrooms** has clusters and puffballs. [Mushroom grove fixture](../worlds/test/test_mushrooms.world)

- Each of the five types has its own Look and Generator. Model defaults isolate one type and add seed variation.
- **Object → Generator** adjusts cap shape and width, stem shape and bend, and gill depth without moving the base. Puffballs use shape, size and spacing.
- **Look** edits cap, gill and stem surfaces, or the single puffball surface.

### Fungal snags

**Props → Trees → Fungal snag** is a dead trunk that fungus is taking over. It blocks movement and sight like a snag.

- **Generator** shares the snag's trunk, limb, crown and root choices. **Spread** sets how far mold and shelves have climbed, **Shelves** sizes the brackets and **Caps** sets the number of mushrooms at the foot, on the bark and at the break.
- **Look** edits wood, mold, shelves, caps, gills and stems separately from snags and mushrooms.
- Growth follows each posed trunk segment, so it stays attached when the snag leans. [Growth](../src/fungal_snag.zig)

### Plank bridges

Place a **Rope bridge** or **Wood bridge** under **Interactables → Crossings** and set **Yaw**, **Length** and **Width** in **Object**. Each end follows its bank, even across terraces.

- A red outline, hidden in play, marks an unusable span. Check for unwalkable landings, terrain through the boards or a grade that needs a longer span.
- Both are walkable at once from either end. Rails block both sides, gaps support feet and high decks allow passage underneath.
- Zero **Ricketiness** gives even, steady boards. More adds gaps, crooked planks and sway, most on rope bridges. **Seed** changes the board pattern.
- The map stores `rope_bridge` and `wood_bridge` with full length `w`, full width `d` and optional `ricketiness`. [Example](../worlds/test/test_plank_bridges.world)

### Drawbridges

Place a **Drawbridge** under **Interactables → Crossings** where its deck should land, then set **Yaw**, **Length** and **Width**. **Fell from this end** picks the bank where it stands raised. Two ringed posts on that bank hold its chains.

- Breaking a chain takes a weapon strike, arrow, spell or blast at its ring. With one broken the deck leans but holds. With both broken it falls and can be crossed from either end.
- The raised deck blocks movement and shots. The rings show past its sides, so an arrow can reach them from the far bank.
- Keep level ground under both posts, just behind the raised end. A red outline marks a span or post without footing.
- The map stores `drawbridge` with `w`, `d` and optional `fellFromFar=1`. [Example](../worlds/test/test_drawbridge.world) · [Geometry](../src/bridge.zig) · [Model](../src/drawbridge_art.zig)

### Remains

Choose a huddled, lying or pointing corpse under **Props → Remains** or a skeleton under **Interactables → Breakables**. Each has its own **Look** and preview. Both block movement and leave sight open. A strike can scatter the bones. Place a note or pickup separately beside the body or just beyond the hand so it stays when the bones scatter.

Turn the pointing hand with **Yaw**. It points along +Z at zero degrees. **Re-roll** varies the head and wear while keeping the direction and size. [Models and footprints](../src/remains.zig)

### Other props and fixtures

**Interactables → Breakables** holds grounded crates, barrels, loose planks, sacks, weapon racks, goods tables and skeletons. Loose planks use a prop slot and allow passage. Floating debris stays under **Decor → Debris**. The fixtures below are under **Interactables**.

| Object | Placement |
| --- | --- |
| **Trunk bridge**, **Snag bridge** (`trunk_bridge`, `snag_bridge`) | Place where it should land. **Fell from this end** sets the starting bank (`fellFromFar=1` for the yaw-facing end). From that bank, a melee strike or **Interact** with an attack-capable weapon fells it. A barrel blast can fell it from any side if it reaches the foot on the same level without cover in the way. It supports walking through the rebound. Steps toward deep water slide along the edge to the bank. [Geometry](../src/bridge.zig) |
| **Ladder** | Joins a cliff foot to the top of the same sheer face at any height. **Raise ladder** (`raised=1`) folds a telescoping iron one at the lip beside its wheel. Click it at the top in the editor. **Interact** from above drops it for good, across visits and checkpoints. Taller cliffs get more sections and a longer `Ladder.dropTime`. Climbing and routing wait for landing. [State](../src/terrain_features.zig) · [Art](../src/ground_art.zig) |
| Brazier, standing torch, wall torch | **Put out fire** and **Light fire** toggle `unlit=1`. An unlit fire gives no light until a burning arrow, Firebolt or Firebomb blast kindles it. Resting, dying and returning restore the placed state. |
| `frost_bowl`, `ricochet_stone` | The bowl chills passing arrows. The stone turns them: **Yaw** aims both faces and **Re-roll** keeps it. The bow sits left of the hero, so leave room for an off-center strike. [Arrow rules](SYSTEMS.md#fire-frost-and-barrels) · [Example](../worlds/test/test_arrow_puzzles.world) |
| `explosive_barrel` | Blocks movement until fire sets it off. A barrel blast sets off other barrels on the same level at distances up to and including `Blast.chain_reach`. Cover blocks the chain. [Blast rules](SYSTEMS.md#fire-frost-and-barrels) · [Example](../worlds/test/test_explosive_barrels.world) |
| `iron_gate` | Opens from opposite its yaw direction, as the arrow and latch show. **Reverse opening side** turns it. Once raised it allows travel both ways and stays raised. Legacy square stone gateways still load. |
| `hook_pole` | The [hookshot](SYSTEMS.md#hookshot) reaches `hookshot.reach` from hand to ring, so the pole stands near the far edge with level ground beside its foot. Returning needs another pole on the near side. The hookshot itself is `item=hookshot`. [Pole](../src/hook_pole.zig) · [Example](../worlds/test/test_hookshot.world) |
| Pickup, chest | Right-click for **Set items** or **Set contents**, or use **Object**. Green rows show the current bundle. A bar marks items in other pickups or chests across maps. Hover for a count and [item details](../src/item_facts.zig). Select an item name, use the arrows to browse matches, then **Go to placement** to select and center the object. **Apply and go to placement** applies quantity changes first. The editor checks the open draft and other saved maps, keeping test maps separate. Each stack counts once. Objects being edited are excluded. |

### Notes

In **Set items** or **Set contents**, choose **Note** below the items, enter any title and text, then **Done** and **Apply**. **Enter** in the text starts a new line. The minus on the Note cell removes it. A new pickup still holds its Cracked Fragment until you step that to zero.

A pickup or chest holds one note, with a title up to 64 bytes and text up to 2048. Plain letters take one byte and accented ones two or more. The player keeps found notes in **Tome → Items**. Rewording a note doesn't refill a pickup or chest already emptied in a save. [Notes](../src/notes.zig) · [Writer](../src/editor_note.zig)

### Travelers and camp

Luido, Wunda and the wolf are under **Units → Travelers**. Wagon, tent, campfire, lantern post and log seat are under **Props → Camp**. Find sacks, weapon racks and goods tables under **Interactables → Breakables** and the bedroll under **Decor → Camp**. [Luido's camp](../worlds/test/test_camp.world)

- They have no AI. To give one something to say, place a named location around them, bind a [conversation](#dialogue-and-triggers) to it and move the two together.
- By day the wolf stands and sits now and then, and at night mostly lies down. Luido sits on his stump at night, or all day with **Stance**. To hitch the wolf, place it between the wagon's shafts at the same yaw.
- **Generator** changes a build. Set build, dyes, stock or **Seed** for one placement in **Object**. [Goods](../src/goods.zig) · [Recipes](../src/generation.zig) · [Camp models](../src/camp.zig)
- Campfire, lantern post, wagon lamp and Wunda's staff use the shared flame and real lights. They cast shadows, stop at walls and count toward the map's fire limit. Tents and wagons block sight.
- **Props → Camp → Smoldering campfire** gives off a thin trail of smoke and a faint ember glow. The stones block movement but leave sight clear. The embers cannot be lit or extinguished and leave arrows unchanged. The glow counts toward the map's fire limit. Its own **Look** colors the stones, charred logs, ash and embers. Use **Generator** to change the stone ring and log count.

### Graves, wrecks and rituals

| Object | Where | Placement |
| --- | --- | --- |
| Large, small and crumbled tombstone | **Props → Graves** | Block movement. The front faces +Z at zero **Yaw**. **Generator** sets outline, carving, wear and moss. The crumbled one sets stump, fallen slab and rubble. [Models](../src/graves.zig) |
| Broken wagon | **Props → Debris** | Blocks movement. **Generator** sets the lost wheel, canopy, boards and load. [Model](../src/broken_wagon.zig) |
| Small snag | **Props → Trees** | A dead sapling with a thin trunk to walk around. Separate from the larger **Snag** and with its own **Look**. [Model](../src/small_snag.zig) |
| Candelabra, ritual stand | **Props → Ritual** | Block movement and leave sight open. The stand holds gold cups, candles, papers, a stone bowl and herbs. **Generator** sets how many of each. [Models](../src/candles.zig) |
| Candles, melting candles | **Decor → Candles** | Never block. Use **Lift** to set them on a table or ledge. |

Every wick carries the shared flame and each object casts one real light, which counts toward the map's fire limit. Candles are always lit. Arrows pass through the flame without catching and cannot put it out.

### Fog doors

Place **Interactables → Doors → Fog door** on level ground with clearance on both sides. Set **Yaw**, **Half width** (`w`) and **Height** (`top`). Right-click **Set boss**, choose a Mother Lantern or Fungal Warden by hover number and position or **None**, then **Apply**.

- Each map-local `boss` number links one boss to any number of doors. Deleting the boss clears links. Copying a door with its boss links the copies.
- Mist blocks movement, sight and attacks both ways. **Interact** protects the hero, burns included, through the crossing and briefly afterward.
- Crossing seals all doors linked to that boss until it dies. Timed bosses must spawn first. Resting or rising releases the seal for a retry. Defeating the boss clears its doors for the rest of the run. Unlinked doors never seal.
- **Look → Unsealed** and **Sealed** preview separate mist colors and textures without changing gameplay. Crystal close-ups hide doors and linked bosses.

```text
at: fog_door 0 0 90 w=1.7 top=2.4 boss=1
at: mother_lantern 8 0 boss=1
```

### Favorites

- Favorites keep seed, transform, shape, recipe, Look, contents and spawn time. They omit position, crystal and door names, destinations, boss links and boulder targets. Locations and the hero start are ineligible.
- Fish, jellyfish, rats, squirrels, crabs and birds vary by position. Terrain-facing objects and wall torches adapt to the new site.
- They save at once, outside map undo, in `src/assets/favorites.json` (checkout) or `favorites.json` (app data), pairing a name with an `at:` record body. Confirming **Remove** is permanent and keeps placed copies. [Favorites store](../src/editor_favorites.zig)

### Rocks

- Boulders, rocks and small rocks are angular by default. **Make round** stores `round=1` and **Make angular** removes it. A boulder linked to a location is always round, because it drops and rolls. [Rock meshes](../src/scenery.zig)
- **Flashes to break** counts phase 2 [Mother Lantern](MOTHER_LANTERN.md#the-fight-in-code) flashes that reach the boulder. `brittle=1` or `brittle=2` starts with a crown split. Broken rocks return when the hero rests or dies on that map. Leave some at zero for permanent cover.

### Cave formations

Every piece has its own **Look** and isolated preview. [Basalt and crystals](../worlds/test/test_formations.world) · [Cinder Hollow](../worlds/test/test_lava_cave.world) · [Code](../src/formations.zig)

| Palette | Behavior |
| --- | --- |
| **Props → Rocks** | **Stalagmite** and **Rock shelf** block movement. **New seed** changes their shape. |
| **Props → Basalt** | Columns, a single column, a row, a trio and low stubs, cut from one hexagonal grid. Turn in steps of 60° and keep scales equal so pieces lock. The seed varies only heights and shading. **Re-roll** and **Duplicate** keep turn, lean and size. |
| **Props → Crystals** | Spire, crown, cluster and ridge block movement. Spire and crown also block sight. The seed varies count, layout and color. Set the color range under **Variation**. |
| **Decor → Crystals** | **Crystal growth**, **Floor crystals** and **Wall crystals** allow passage and have no rest action. Aim at a cliff foot, wall or pier to snap wall crystals, then set **Lift**. |

### Foe AI

Hover over a placed foe to see its name, health, Fragments, AI and spawn time. Where a foe has a choice, use **Object → AI**. The [map fields](../src/placement.zig) allow `ai=` only on those foes.

| AI | Before combat | Map value |
| --- | --- | --- |
| Idle junkyard dog | Alternates between standing still and wandering close to home at the same elevation. This is the default. | `ai=idle_junkyard_dog` |
| Idle | Stays where placed until it spots the hero. Use this for an ambush behind cover. | `ai=idle` |
| Idle neutral | Holds its ground and lets the hero pass until struck. | `ai=idle_neutral` |

- Twinned Centipede, Mother Lantern and Fungal Warden are always **Idle**. The Great Twinned Toad is always **Idle neutral**. The editor shows the centipede above ground, but it starts buried in play.
- [**Mimic**](FOES.md#mimic) waits for **Open chest**. Point its latch at the approach. Reroll its seed to vary the rear tentacles.
- [**Murkwater Corruptor**](FOES.md#murkwater-corruptor) pulses in place even on dry ground. Its roots splash in **Murkwater shallows**.

### Spawn times

**Spawn time** in **Object** applies to foes, birds, rats, squirrels, crabs, fish, jellyfish, **Fireflies** and **Dragonfly**. Windows are **Dawn** (5–7), **Day** (7–17), **Dusk** (17–19), **Night** (19–5) and **Dusk and night** (17–5). Map records use `spawnTime=`, such as `at: pib 3 0 spawnTime=night`.

- For foes, birds, rats, squirrels, crabs, fish and jellyfish, **Any time** means placement at map load. Otherwise they appear during their window once the hero is out of range and stay after it closes. Resting or rising rearms timed foes.
- Each **Fireflies** placement anchors a small group, by default at **Dusk and night**, fading at the window's edges. **Scale** sets their roaming area, **Lift** the height and **Seed** their flight and pulses.
- Each **Dragonfly** placement anchors one dragonfly, by default in the **Day**, fading at the window's edges. It chooses the nearest cattail clump within reach, rests on its tallest seed head and sways with the reed. Elsewhere it rests on the ground or water. **Lift** raises or lowers the perch, the angle sets which way it faces at rest and **Seed** varies its flight. In play it darts between hovers, lifts away when the hero comes close and hides from rain and under cavern roofs. The editor shows it at rest. [Dragonflies](../src/dragonfly.zig) · [Perches](../src/dragonfly_perch.zig)

### Small animals

Place them from **Units → Wildlife**. None of them fight, block movement or drop anything.

- **Rat**, **Squirrel** and **Crab** poke around their spot and bolt when the hero comes close, then settle where they stop. Squirrels sit up between runs. Crabs run sideways with their claws raised. [Shared habits](../src/scamper.zig)
- Each **Jellyfish** placement is one jellyfish. It swims in pulses near its spot, never leaves its own water level and trails its tentacles over the bed in low water. **Look** edits the bell and the arms separately. [Jellyfish](../src/jellyfish.zig)

### Ambience

Scenery brings its own life, so none of this is placed or saved. Each 6 m tile keeps at most one source of each kind. [Haunts](../src/haunts.zig)

- **Bellcaps, broadcaps and tablecaps** shed gold spores, dimmer at night and in rain. Under open sky, dry daylight falls beside some of them in a faint slanted shaft. [Ambience](../src/ambience.zig)
- **Crystals** hold a few drifting motes in their own Look's color. Their facets glint as the lantern, fires or sun move across them, scaled by the Look's **Shininess**. [Surface shader](../src/surface.frag)

## Live edits and baking

- **Chunks.** Ground and water use the [same grid and loading rules](../src/chunk_stream.zig). Chunks measure 32 m on a side and line up with the world origin. Maps up to 256 m on both axes keep all chunks loaded. On larger maps the [renderer](../src/lighting.zig) loads chunks ahead of the camera target using background workers when available. Frame watch counts late chunks as `late_chunks`.
- **Cost.** An edit refreshes only the tiles it reaches, including painted ground, the ponds, ramps and ladders beside it, and the footings and rims standing on it. The result must match a full rebuild cell for cell. Clicks, drags and box selection read one compact [row per placement](../src/editor_roster.zig) instead of the placements. Opening a map, resizing its floor or switching maps rebuilds everything once. [Local refresh](../src/terrain_refresh.zig)
- **Placements.** A changed placement hides its baked range and draws a cached specimen, with `grove.liveMatrices` supplying live shadow transforms. After the gesture settles, a worker rebakes the affected kinds in the chunks they touch and the main thread swaps the result, keeping newer edits live. It copies only the placements in those chunks and shares the rest with the last bake. [Editor view](../src/editor_view.zig) · [Scenery chunks](../src/grove_chunks.zig)
- **Reuse.** Fixture-only edits reuse scenery, as do terrain edits that preserve placement heights, floating motion and plant fog anchors. The depth under a floating prop can change how far it bobs even when its seat stays level. Transform-only edits refresh collision and sight on built ground before the mesh bake. Geometry edits reuse material cuts while the loaded arena and the map's overrides match.
- **Serials.** Relief paint refreshes the drawn heights and ground serial while preserving the shape serial, settled water and collision surface. Terrain edits rebake only nearby ground chunks. Water reuses its mesh while the resolved wet cells, liquid types, heights and curved banks stay the same. `Arena.sightRevision` tracks ground serial, layout generation and trunk recipes. Editor bakes skip pursuit routing. [Arena loads and sight](../src/arena.zig)
- **Map texture.** Reuse it while ordered opaque blocks, landed boulders and gate lintels match. It repacks if light rows exceed its width or fires change bins, and within a bin only the brazier row updates. Ground textures and visible location lights update independently. Ground cover IDs map to `wardrobe.Part` names. [Upload](../src/lighting_upload.zig) · [Shader packing](../src/lighting_map.zig)
- **Footsteps** fold ground plants around their roots by a fixed distance, so tall stems bend through a smaller angle. Wind still moves them. [Foliage motion](../src/foliage.zig)
- **Playtest.** F5 and both **Play from here** actions flush edits, check the start against active trunk recipes and prepare routing. Maps with foes build waypoints on entry, others on first detour. Playtests use a separate character and draft map, and Esc restores selection, camera and undo. An invalid start keeps the editor open, and a blocked start at launch opens it for repair. **New Game** checks the saved start. [Editor session](../src/editor_session.zig) · [Startup](../src/main.zig)
- **Fight** on an enemy's **Object** or **Look** panel, or Enter in the isolated viewer, opens a temporary arena with the opponent alert. A selected foe keeps its appearance and the viewer uses draft defaults. Retry after death starts a fresh bout. Esc returns with the draft, selection, camera and undo intact.

[Ground](../src/terrain.zig) · [Corners](../src/terrain_corners.zig) · [Ramps and ladders](../src/terrain_features.zig) · [Movement](../src/terrain_movement.zig) · [Cliff mesh](../src/ground_art.zig)

## Materials and undo

- **Overrides.** Maps store explicit values (`leaves.red=120`, `crown=weeping`). **Use the default** clears a part. Step past the last Generator option to inherit that row. Mother Lantern shares shape but allows individual colors. **Crystalline Bud** opens shared defaults for buds that grow on death.
- **Terrain.** **Ground → Paint terrain** includes **Fungal dirt** (`fungal_dirt`) and **Dark fungal dirt** (`dark_fungal_dirt`), whose pale threads continue across shared edges. **Preview & edit tile** adjusts each material independently.
- **Isolation controls.** M or RT for the next model, Tab or RB for the next part or Generator, C or right stick click to switch panels. Drag, WASD or arrows orbit. LB switches the left stick between orbiting and adjusting values.
- **Texture.** Click a swatch or cycle with E or X. **Smoothness**, **Shade variance** and **Pixel size** tune the selected pattern.
- **Poses.** Hold **Lash** on the [Great Twinned Toad](GREAT_TWINNED_TOAD.md#static-model-in-the-editor) to expose both tongues. The [Fungal Warden](FUNGAL_WARDEN.md#editing-him) holds a pose from each attack.
- **Slots.** `wardrobe.Cuts` keeps each active part override in a stable slot. Material edits update `materialData` and roll back if slots run out. Stone carries its slot in vertex alpha because its UVs encode fog and variation. Falling bridge geometry bakes in wood and cut-face patterns.

[Materials](../src/wardrobe.zig) · [Recipes](../src/generation.zig) · [Look panel](../src/editor_look.zig)

## Crystal names

**Name crystal** in **Object** or the right-click menu. A blank name restores **Crystal**. The optional `crystalName=` field uses percent encoding, so `High Tide` becomes `High%20Tide`. The name shows when resting and under the area title in the save slot.

## Cave travel

- Place **Interactables → Doors → Cave door** at a cliff foot to recess it into the rock. A moved entrance turns to face its new cliff. Removing the cliff preserves it. **Add door vines** is separate from **Decor → Plants → Cliff vines**, which has its own Look.
- Right-click **Name door**, then **Set destination** on the source to choose a map and named door or **Hero start**. **This map** links locally. Records use `doorName=`, `destination=` (filename stem) and `targetDoor=`.
- Names are unique per map ignoring case and use letters, digits, hyphens and underscores. Renaming updates local links immediately and other maps on save. Clearing a name removes incoming links, and deleting a door removes local ones. Pasted **This map** links require a matching door name.
- An arrival door without a destination returns to the source entrance, as can an unlinked `cave_exit` after an arrival at **Hero start**. Unlinked, unnamed entrances use the Undercroft.
- Visited map state lasts for the session. A return to the map just left can reuse its waypoint graph when obstacle geometry still matches. [Travel and return links](../src/cave_travel.zig)

## Locations and weather

- **Draw.** With **Ground → Location**, drag a rectangle or click at least three corners and close on the first. Right-click takes back a point. Esc or undo discards the drawing. Select an outline to drag a corner, click an edge to insert one or right-click to remove it. Edges can't cross. Locations have no collision.
- **Format.** `path` lists up to 32 local X,Z pairs separated by colons, each axis from −1 to 1 about the center, scaled by half the width or depth. Omit it for a rectangle. The [example map](#map-format) cuts one corner out of a square. `locationName` lets scripts and boulders refer to it.
- **Weather.** **Object → Day weather** (`weather`) and **Night weather** (`nightWeather`) are independent, and **Moonbeams** is night only. Above ground, the last overlapping location with an explicit setting for that time wins. **Map default** lets earlier choices through. Weather fades across the outline while the map's own keeps advancing. Caves ignore these overrides.
- **Choices.** **Showers** runs a changing cycle and **Custom cycle** (`custom`) runs [your own](#weather-settings). **Light rain**, **Rain**, **Storm** and **Fog** last while the hero stays inside. **Clear** keeps the sky clear. **Sunbeams** slant down all day and vanish at night. **Swamp murk** mixes low green fog with murky god rays that dim at night. It suits [murkwater](WATER.md). **Fair**, **Clearing** and **Birds** repeat their outdoor phases. The Toad's clearing on the Coast uses `weather=light nightWeather=moonbeams`.
- **Acid rain** (`acid_rain`) has the same intensity as **Rain**, with yellow-green streaks and splashes and a hint of rising mist. Use it by day or night on a map or location. It has no effect on health, ailments or sight range.

Murkwater Basin uses `"atmosphere":"murkwater"` on its existing area border. Even in dry weather, mist pools near the ground and curls upward in pale green billows. It thins around the hero. Rain turns yellow-green and thickens the mist a little. The weather cycle continues across the border. Murkwater itself still [builds poison](WATER.md).

### Minecart ride

A location with `locationName=minecart` starts the [minecart ride](SYSTEMS.md#minecart-ride) as soon as the map loads. Its center becomes the middle track at the cart, and the track runs along X whatever the outline. The ride draws its own ground in place of the map's. Leave the surrounding floor clear and use a cave climate. [Example](../worlds/test/test_minecart.world)

### Weather settings

Select a location or open **Ground → Map options**, then choose **Weather settings** in **Object**. Edits apply to every selected location and undo like any other slider.

- **Day strength** and **Night strength** (`weatherStrength`, `nightStrength`) set **Light**, **Normal** or **Heavy** for showers, rain, acid rain, storms, fog, swamp murk, sunbeams and moonbeams. Heavy fog closes the gaps between its tufts without hiding the ground under them. A change in strength eases in while the hero stays inside.
- **Custom cycle** mixes **Fair**, **Light fog**, **Fog**, **Heavy fog**, **Light rain**, **Rain** and **Storm**. Each percentage is that spell's part of the whole cycle, so raising one lowers the rest. With every share at zero the weather stays fair. **Spell length** shortens or stretches every spell. Day and night share one cycle.
- **Preview** shows the day or night choice across the whole view and names the current spell. **Next spell** skips ahead in a cycle. A location on **Map default** previews the map's weather. Previewing never edits the map.

The same keys go on a location or the `options:` record: `weather=custom weatherCycle=length:150,fair:30,heavy_fog:60 nightWeather=fog nightStrength=heavy`. Default values are omitted.

[Location lookup](../src/arena.zig) · [Strengths and cycles](../src/weather_plan.zig) · [Weather page](../src/editor_weather.zig) · [Weather transitions](../src/weather.zig)

## Cave-ins

- Draw and name a [location](#locations-and-weather), select the boulders and choose **Drop on location**. `rollTo=x,z` rolls a linked boulder from its authored position to that point. Landed boulders block movement, strikes and sight.
- When pasting a linked boulder into another map, include its named location or use a map that already has it.
- A group normally drops on location entry. A trigger can take over with **Collapse linked boulders**, which waits for it to settle. Assign all of the trigger's condition targets and require only one state for each flag. Follow with **Turn toward boulders** or **Open dialogue**. **Hold hero** suppresses input while letting the hero clear a blocked landing. **Linked boulders settle** can start another sequence. [Example](../worlds/first_cave.world)

## Location lighting

- In **Object**, raise a location's **Light** from **Off**, then set **Tint** and **Edge fade**. **Roundness** brings the light toward an oval without shrinking trigger or boulder boundaries. Lights need no name, script or prop, and overlapping lights mix.
- **Light hours** is **Always** or **Night only**. **View day** and **View night** are previews only.
- **Night sight → Extended** gives daytime range inside the light, as in the Coast toad arena. It fades at the edges and respects walls, terrain and blindness.
- Fields: `light`, `lightFade` and `lightRound` as percentages, `lightTint` as a swatch index, `lightNight=1` and `lightSight=1`. Unlit locations keep their old behavior.

## Area borders

- **New area.** In **Ground → Area borders**, click three corners. The third closes the triangle and opens **Name area**. The surrounding area keeps its title.
- **Split.** Start on a map edge or Shift-click an existing border, click corners inside one area and finish on its boundary. Choose the side to name.
- **Edit.** Drag square handles to move points, click or drag a line to insert one and right-click to delete, keeping at least three. Endpoints slide along the divided edge and can't be deleted. Attached borders follow. A red handle marks a crossing and holds the last valid shape. Esc cancels. Right-click inside an area to rename it, and trigger references follow.
- **Format** (version 8 on). `area_title` names the whole floor and each additional area has one `area_border` record with X/Z coordinates. With `"side":"inside"`, the last corner connects back to the first and corners stay fixed when the floor resizes. For splits, the first side follows the drawn path and returns along the perimeter, and the second follows it in reverse. An optional `anchors` pair (`interior`, `x`, `z` or `corner`) preserves endpoints whose original attachment differs from the current floor.
- **Priority.** The innermost area supplies the title, including on its border. A split covers the same space as its parent, with the newer area winning the shared edge.
- **Titles** follow the hero's grounded position and appear once the hero has stayed on the new side for a moment. Crossing back cancels the wait. A title always plays to its end, and the next area waits for it. A new game shows its title on first movement. Checkpoint labels use the area at the saved respawn position. Script actions can still show a title.

[Area geometry](../src/areas.zig) · [Coast map](../worlds/start.world)

## Dialogue and triggers

- **Dialogue.** **Script → Dialogue** holds lines, [speakers and portraits](#speakers-and-portraits) and response links. Responses can set flags, end dialogue or carry conditions. If none can show, the line follows **Continue to**. **Preview** starts at the selected line with every flag clear. Line triggers can change flags and wait during the preview. Closing it discards those changes.
- **Events** are interaction at a named location (**Add trigger**), map load, the start of a new game, first movement in a new game, location entry and exit, chest opening, a dialogue line appearing, linked boulders settling and conditions becoming true. Conditions check flags and completed conversations.
- **Order.** Actions run in order. **Open dialogue** can start at any line, and later actions wait for it to close. Higher-priority rules start first. Repeating entry rules rearm on exit. **Dialogue line appears** runs flags and waits at once, and anything else after the dialogue closes.
- **Crossings.** **Enter a location** and **Exit a location** accept named areas and locations. Filter by crossing edge or require **Settle time** on the new side. Crossing back cancels the wait.
- **Shops.** **Open shop** has no stock yet. To open one from a response, set a flag, then add a repeating **Conditions become true** trigger that clears it and opens the shop. [Shop](../src/shop_view.zig)

| Trigger | Position used |
| --- | --- |
| Area crossings, location exits, filtered or delayed entries | Grounded hero position, including after stepping off a ladder |
| Any-edge, zero-delay entry into a placed location | Immediate hero position |
| Interaction / chest opening | Hero / chest position. Both accept areas. Nearby objects take priority over an Interact trigger. Climbing, crossing a fog door, cave travel, roots and a Mimic's grip prevent scripted interaction. |
| **Linked boulders settle** and boulder action targets | Placed locations only |

The coast intro uses **New game starts** with **Wake hero**. **Clear equipment** removes the loadout, armor, rings, arrows, spell scrolls and memorized spell and locks Tome equipment changes until each item is collected. **Collect chest contents** grants the loot from the triggering chest.

Scripts are stored as `dialog_line:`, `trigger:` and `script_flag:` records. `script_ids:` preserves allocation history so checkpoints can't transfer deleted records' progress to replacements. F5 runs the draft script. [Script records](../src/map_script.zig) · [Runtime](../src/script.zig) · [Dialogue fixture](../worlds/test/test_dialogue.world) · [Coast example](../worlds/start.world)

## Speakers and portraits

- **Portraits** poses, lights, filters and gives expressions to each figure or saved version. Figures without a face have no **Expression**. In the preview, left-drag turns the figure, right-drag moves it and the wheel zooms.
- **Save** changes the portrait on every line and speaker that uses it. **Save as new** adds a named version, such as `Pib (mad)`. Give each line its own version to change expression during a conversation.
- **Script → Speakers** pairs a name with a portrait for any line on any map, and changing the speaker updates them all. Override **Portrait** on one line to vary it. **Save speaker** turns a line's name and portrait into a reusable speaker. Thoughts written in code use the Wanderer's speaker.
- Portraits and speakers are shared between maps and take colors from the figure's Look. A line stores the saved record's ID with its own name and figure, and falls back to those if the record is deleted.
- Nikol's robbery line uses a reserved speaker ID outside the editor's allocation range. Older libraries keep their own speakers and use the line's built-in name and portrait for Nikol.

[Portraits workspace](../src/editor_portraits.zig) · [Portrait rendering](../src/hero_view.zig) · [Expressions](../src/expression.zig)

## Code guide

[World](../src/world.zig) owns a loaded map and resolves location references. For a single field or record, use [map settings](../src/map_settings.zig), [names](../src/map_names.zig), [items](../src/map_items.zig), [placements](../src/placement.zig), [grid data](../src/terrain_grid.zig) or [script records](../src/map_script.zig) directly. The [map format](../src/map_format.zig) handles text for [bundled maps](../src/map_bundle.zig) and [disk files](../src/world_store.zig). Follow a [menu command](../src/editor_commands.zig) to the relevant [placement](../src/editor_placement.zig) or [area and link](../src/editor_references.zig) operation.
