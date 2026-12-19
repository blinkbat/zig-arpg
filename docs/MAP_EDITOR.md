# Map editor design

A `.world` file stores terrain, placements, areas and scripts. [Editor controls](../README.md#editor)

## Editor interaction

Pause the pointer over a tool or field for a short explanation. Tips cover placement rules, the scope of Look edits and the effects of Script choices. Hover over an unlabeled color tab to identify the part. Dragging, typing in a text dialog and playtesting hide the tips.

The palette shows what the next click will place. **Object** describes the selection, which can stay selected while another tool is armed. Choosing a brush, water, area borders or floor dimensions clears the selection and opens **Object**. The hints over the map follow the active tool. Move over the selection to see which transforms the wheel can change.

Choose **Ground → Eraser** and drag to restore the base ground texture and inherited borders, remove both kinds of shallows and clear scenery whose placement point falls inside the brush. The brush removes plants, ordinary rocks, loose debris and standalone cliff vines. It keeps heights, deep water, structures, wildlife, enemies, items and interactive objects, including linked and breakable boulders. Undo restores the whole stroke.

A drag box also selects the terrain cells it covers, outlined on the ground. Copy and paste carry their height, water, cover and border, even when the box contains no objects. A paste snaps to the cell grid and undoes in one step. Pasting unchanged terrain alone keeps your redo history. Right-click the selection and choose **Objects only** to drop the terrain from it.

Click anywhere in a pencil field to edit text or in a chevron field to choose a value. A thick border and caret show where typing goes. Paired arrows step through options. In **Script**, switches apply immediately and can be undone.

In **Open map**, choosing a row opens the file. In **Set destination**, **Drop on location** and **Script**, the list opens at the current value. The green row follows navigation and a side mark identifies the current value. Canceling a list keeps that value. Destination and location choices update a draft until you select **Apply**. Canceling **Rename map file** returns to the unfinished map title.

In **Script**, type part of a name in **Filter** and choose a row to apply it. Home and End move to the first and last rows when the filter is empty. With text in the filter they move the caret. The asterisk beside **Map Script** marks unsaved map changes. Save results appear in the footer. [Editor controls](../README.md#editor) · [UI review checklist](VERIFY.md#editor-ui)

## Map format

Start with the format version. Floor dimensions are in metres, centered at the origin. Each `at:` record gives a kind and X/Z, then optional yaw in degrees. Kinds that pass `Kind.scaled` also take an optional scale after the yaw, and the rest fail to load with one. The default facing is +Z. Lift is relative to the ground seat and lean pivots at the foot.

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
```

`world.fieldsOf` defines the fields shared by the writer, parser and Object gauges. Unknown keys or invalid values fail loading. Ruins and ramps use half-extents for `w` and `d`, while bridges and locations use full dimensions. Ramps, bridges and locations require both keys, and ruins require them plus `top`. Pickups and chests use `item=sword` for a single item or `item=bow,arrows*12` for a bundle. With no `item` field, the prop holds one Cracked Soul. Ground loot uses the `cracked_soul` placement kind. Runtime placement IDs survive gestures and undo and are reassigned on load.

`ground:`, `water:`, `cover:` and `border:` rows start with a zero-based index and fill the version's grid width. Use `value*count` for runs and `_` for dry water cells. Clear water uses a plain level, `murk/-1` is murkwater at level −1, and `shallow` and `murk-shallow` are permanently filled at the local ground level. Omitted rows default to level, dry moss. Unspecified borders inherit nearby styles and fall back to soft. [Parser and fields](../src/world.zig) · [Terrain rules](../src/terrain.zig) · [Pond containment](WATER.md)

Versions 2 to 8 added, in order, height and water, cover, the wider centered grid, border styles, murkwater, shallows and area borders. Version 9 adds [location outlines and local weather](#locations-and-weather). Older rows keep their world coordinates. The parser accepts legacy trunk-bridge leaf overrides and pre-v4 pier and wall `missing` keys. The writer drops them.

`climate: showers` enables changing weather and `climate: cave` sets lantern-lit visibility. [Weather](../src/weather.zig) · [Ground fog](../src/weather_fog.zig)

### Saving and loading

Maps save under `worlds/<name>.world` in the checkout or Wanderer app data. By-name loads prefer the disk copy and fall back to the bundled map only when the file is missing. The build separates bundled `test_` fixtures from shipping maps. Tests may write only `test_` map paths. Play defaults to `start`, the first bundled shipping map in name order, or an empty floor, in that order. [Map store](../src/world.zig) · [Naming and fixture rules](../src/map_files.zig)

For a map saved on disk, open the map title and choose **Rename map file**. **Rename and save** moves the file and updates incoming links in other maps, preserving their comments and formatting. If you rename the map selected for **New Game**, the running game follows its new filename. Saves follow the rename too, including their return doors and crystal buds. An embedded copy under the old filename stays available in the running build. **Save As** creates a separate map and keeps its local links pointing within the copy, including doors on the clipboard. The editor switches to the new filename and floor dimensions after the copy is saved.

Shared Look settings save to `src/assets/looks.json` in a checkout or `looks.json` in app data. Checkout discovery searches upwards from the working directory, then the executable directory, for `build.zig.zon` and `src/wardrobe.zig`. `applySavedFields` fills missing fields from embedded checkout defaults. A legacy `hero.json` can supply the outfit. An unreadable `looks.json` uses bundled defaults and blocks saving over the file. [Look store](../src/looks_store.zig)

## Placement

Successful placement rolls a new ghost through `jitter.bounds`. A refused click keeps the ghost, and a refused drag restores the selection. Overlap rejects a candidate when one existing footprint covers most of it. Shrinking the floor requires every placement origin, the hero start and the area borders to fit. Loader and editor share placement limits, including fixture slots and slots for split descendants. [Placement checks](../src/jitter.zig) · [Arena capacities](../src/arena.zig)

`Ground.seat` includes draft for floating props. Fish and floating debris require water at the cursor, including on flooded ramps. Draining a pond preserves fish records and seats floating debris on the bed. The cover brush paints the bed. Grounded crates and barrels block movement. Low planks and floating debris allow passage. Ruin movement and sight use posed height sections, while strikes test posed stones. Tilt updates solid collision bounds, and sight samples boulders at eye height.

### Mushrooms

Under **Props → Mushrooms**, broadcaps, bellcaps and tablecaps block movement at the main stem. **Decor → Mushrooms** holds mushroom clusters, puffballs and shelf fungus. Each of the six types has its own Look and Generator. Open the [Mushroom grove fixture](../worlds/test_mushrooms.world) to see them together.

- Select a placement and open **Object → Generator** to change cap shape and width, stem shape and bend, and gill depth. The base stays put. Puffballs have shape, size and spacing controls.
- Open **Look** to change the color, texture and finish of the caps, gills or stem. Puffballs have one surface. A mixed selection changes only mushrooms of the lead type.
- Open the model defaults to edit that type in isolation. Its **Generator** also controls seed variation. Shared settings save in `looks.json`. Placement overrides save with the map. A bellcap can have a pointed cap and a stout stem without changing any tablecaps.
- Older maps keep their `fungusCap`, `fungusGills` and `fungusStalk` overrides. Older shared materials carry over to each type until it has its own saved settings.

### Other props and fixtures

Crates and barrels are under **Props → Debris**. Planks and floating debris are under **Decor → Debris**.

Place `trunk_bridge` or `snag_bridge` in its landed position. Its `w` and `d` are span length and width. `fellFromFar=1` puts the upright trunk at the yaw-facing end. **Fell from this end** changes the starting bank. Players can fell the trunk from that bank with a melee strike or **Interact** while holding a weapon that can attack. The editor and game share bank and deck checks. The deck supports walking on landing, including during the visual rebound. A step toward deep water slides along the tapered edge until the player can step onto the bank. [Bridge geometry](../src/bridge.zig)

A ladder with `raised=1` hangs `Ladder.hang_rise` above its foot, out of reach from below. **Interact** at the top drops it, and it slides down over `Ladder.drop_time`. Until it lands, neither the hero nor foes can climb or route over it. **Raise ladder** and **Lower ladder** in **Object** or the right-click menu toggle the field. A dropped ladder stays down on return visits and in checkpoints. Raised ladders bake into their own ground sheet at the foot and draw lifted through the model transform. [Ladder state](../src/terrain.zig) · [Ladder art](../src/ground_art.zig)

An `iron_gate` opens from opposite its yaw direction. The editor arrow and the latch show the opening side. **Reverse opening side** turns it 180 degrees. The pointed grille slides up between the fixed posts. A raised gate allows travel both ways and stays raised on return visits and in checkpoints. Legacy square stone gateways still load.

Other editor arrows show bridge fall direction, boulder destinations and the hero's starting facing.

Right-click a placed pickup for **Set items** or a chest for **Set contents**, or use the **Object** panel. One prop can mix Cracked Souls, equipment and Arrows.

### Fog doors

Place **Interactables → Fog door** across a level opening. Select the door and open **Look** to edit its **Mist** color and texture. In isolation, edits change the shared default for fog doors. Leave room to step through on both sides. Turn it with **Yaw**, and size it with **Half width** (`w`) and **Height** (`top`). Right-click it, choose **Set boss**, then pick a Mother Lantern by her position and select **Apply**. Choose **None** to unlink it. Deleting a boss clears her links. Copying a door and its boss together links the new pair.

The mist blocks sight, movement and attacks in both directions. **Interact** walks through from either side. The hero is protected during the crossing and briefly afterward, even from lingering burns. Crossing seals all doors linked to that boss until she dies. The mist then fades and leaves the opening clear. When foes return after resting or rising, the mist returns too. The crystal close-up hides every fog door and the bosses linked to them. An unlinked door never seals. For a timed boss, the door waits for her to spawn before offering passage.

The door and the boss share a map-local `boss` number. Each number identifies one boss and can appear on several doors. For example,

```text
at: fog_door 0 0 90 w=1.7 top=2.4 boss=1
at: mother_lantern 8 0 boss=1
```

### Favorites

A favorite keeps an object's seed, transform, shape, recipe, own look, contents and spawn time, and each placed copy matches it. Fish, rats and birds also vary with where they land. Crystal names, door names and destinations, fog door boss links, boulder targets and the position stay with the original. Terrain-facing kinds and wall torches still turn and mount where they land. Locations and the hero start can't be favorites.

**Remove** asks for confirmation. Removing a favorite is permanent and leaves placed copies intact. Adding, renaming and removing save at once to `src/assets/favorites.json` in a checkout or `favorites.json` in app data, separately from the map and its undo stack. Each entry pairs a name with the body of an `at:` record without its prefix. An unreadable file leaves the tab empty and blocks saving over it. [Favorites store](../src/editor_favorites.zig)

### Rocks

Boulders, rocks and small rocks come in two shapes. The default is angular, broad at the foot and slanted on top. **Make round** stores `round=1`. **Make angular** removes that field. A boulder linked to a location is always round, because it drops and rolls. [Rock meshes](../src/scenery.zig)

**Flashes to break** sets how many phase 2 flashes from [Mother Lantern](MOTHER_LANTERN.md#the-fight-in-code) a boulder can take before breaking (`brittle=1` or `brittle=2`). Only flashes that reach it count. Zero means never. Brittle boulders start with a split across the crown. A two-flash boulder gains another branch on the first hit. Broken boulders come back when foes do. Keep some boulders at zero so the hero never runs out of cover.

### Spawn times

Each **Fireflies** placement anchors a small group. **Scale** adjusts their roaming area, **Lift** sets the height above the ground or water, and **Seed** varies their flight and pulses. They default to **Dusk and night** and fade at the edges of their window.

**Spawn time** in **Object** also applies to foes, birds, rats and fish. **Any time** places units when the map loads. For other settings, the unit appears once its window opens and the hero is out of range. It stays active after the window closes. Resting or rising rearms timed foes along with the usual foe reset.

The clock windows are **Dawn** (5–7), **Day** (7–17), **Dusk** (17–19), **Night** (19–5) and **Dusk and night** (17–5). Map records use `spawnTime=`, such as `at: pib 3 0 spawnTime=night`. Omitted values use the placement's default.

## Live edits and baking

Editor and game derive faceted cliff corners and terrace joins from saved levels. Sampling and collision follow those edges. Ladder landings and cave fixture faces retain their placement shapes. [Terrain shape](../src/terrain.zig) · [Cliff mesh](../src/ground_art.zig)

A changed placement hides its baked range and draws a cached specimen. `grove.liveMatrices` keeps trunk feet pinned and supplies live shadow transforms. After the gesture settles, a worker rebakes affected batches. The main thread swaps the result and keeps newer edits live. Fixture-only edits reuse scenery, as do terrain edits that preserve placement heights and plant fog anchors. [Editor view](../src/editor_view.zig) · [Scenery batches](../src/grove.zig)

Boughs and snag prongs start with a closed ring centered on the posed trunk. Each ring shares its joint’s wind motion, so twig bases follow their parent bough and leaves follow their attachment points along the stem.

Footsteps fold ground plants around their roots. Each point can travel only a fixed distance under pressure, so tall stems bend through a smaller angle than short blades. Wind still moves them independently. [Foliage motion](../src/foliage.zig)

Transform-only edits refresh collision and sight on built ground before the mesh bake. Geometry edits reuse the material cuts while the loaded arena and the map's material overrides match. Editor bakes skip pursuit routing. Terrain caches use the ground build serial. `Arena.sightRevision` tracks ground serial, layout generation and trunk recipes. Ground cover IDs map to `wardrobe.Part` names in the ground texture. [Arena loads and sight](../src/arena.zig) · [Lighting](../src/lighting.zig)

When the ordered opaque blocks, landed boulders and gate lintels still match, the editor can carry the cached map texture through a transform or terrain stroke. The [renderer](../src/lighting.zig) still repacks it if light rows outgrow its width or fires change spatial bins. A fire that moves within the same bins needs only a brazier row update. Ground textures and visible location lights update separately. For sight in play, the shader map includes trunks and blockers that cross eye height above the base floor, even when their roots or bases sit elsewhere. [Editor layout refresh](../src/editor_view.zig) · [Shader map packing](../src/lighting_map.zig)

F5 and both **Play from here** actions flush edits, validate the start against active trunk recipes and prepare terrain routing. Maps with foes build obstacle waypoints on entry. Foe-free maps build them if a route needs a detour. Invalid starts keep the editor open. Playtests use a separate character and draft map. Esc restores selection, camera and undo. **New Game** validates the adventure map's saved start. A blocked start at application startup opens the editor for repair. [Editor session](../src/editor_session.zig) · [Startup](../src/main.zig)

## Materials and undo

**Look** edits selected objects of the lead model. Isolation edits shared defaults. Placements store explicit overrides such as `leaves.red=120` or `crown=weeping`. **Use the default** clears a part's overrides. Step past the last generator option to restore the shared recipe for that row. Mother Lantern has a Generator for her shared shape, and each placement can still override her part colors. A model with more parts than fit in tabs steps through them in one row. In isolation, M cycles models, Tab cycles parts and the Generator, C or right stick click switches material panels, and LB enables slider editing with the left stick. During material editing, WASD and the arrows still pan the map or orbit the isolated model. Script and modal prompts have their own controls. [Generator recipes](../src/generation.zig) · [Look panel](../src/editor_look.zig)

Under **Units**, [Great Twinned Toad](GREAT_TWINNED_TOAD.md#static-model-in-the-editor) places a field boss. In **Object → Generator**, pick a preview pose and adjust the shape. Select **Lash** to see both tongues. During play he stays calm until struck.

Select a chest, pickup, crystal, iron gate, cave door, ladder or bridge to edit its Look. Under **Interactables**, **Crystal bud** opens shared defaults for buds that grow on death. Adjust the crystal, stalk and petals, or motes in the preview.

In **Texture**, click a swatch or cycle patterns with E or the controller's X button. **Smoothness**, **Shade variance** and **Pixel size** tune the selected pattern.

`wardrobe.Cuts` keeps each active part override in a stable slot. Material edits update `materialData` and roll back if slots run out. Stone carries its slot in vertex alpha because its UVs encode fog and variation. Falling bridge geometry bakes in wood and cut-face patterns. [Materials](../src/wardrobe.zig)

Gestures and Look edits share one undo stack. Placement undo preserves touched records and their order. Save writes map and shared Look files independently. **New** and **Open** prompt for map edits and carry the shared Look draft forward.

## Crystal names

Select a crystal and choose **Name crystal** in **Object** or the right-click menu. Apply a blank name to restore **Crystal**. Names can include spaces and punctuation. The map stores the optional `crystalName=` field with percent encoding, so `High Tide` becomes `High%20Tide`. The name appears when resting and under the area title in the save slot.

## Cave travel

Place **Cave door** at a cliff foot to recess it into the rock. Dragging or a group transform turns a moved cliff entrance to face its new cliff. Use **Add door vines** or **Remove door vines** from **Object** or the right-click menu. **Cliff vines** are a separate decoration. The seed varies the entrance or vegetation. Removing the cliff preserves the placement.

Right-click for **Name door**, then use **Set destination** on the source to pick a map and named door or **Hero start**. **This map** links within the current map. Records use `doorName=`, `destination=` (filename stem) and `targetDoor=`. Names accept letters, digits, hyphens and underscores and are unique per map, ignoring case. A door rename updates local incoming links immediately and saves updates to other maps when you save the renamed door. Clearing a name removes its incoming links. Deleting a door removes its local incoming links. A pasted door keeps its **This map** link only if the map has a door with that name.

An arrival door without a destination returns to the source entrance. Unlinked, unnamed entrances use the Undercroft. When an arrival goes to **Hero start**, an unlinked `cave_exit` can return to the source entrance. Visited map state lasts for the session. A return to the map just left can reuse its waypoint graph when obstacle geometry still matches. [Travel and return links](../src/cave_travel.zig)

## Locations and weather

With **Ground → Location**, drag a rectangle or click at least three corners and click the first point to close. Right-click to undo a point while drawing. Esc cancels. Select an outline to drag a corner, click an edge to insert a point or right-click a corner to remove it. Keep the edges from crossing. Locations have no collision.

The [example map](#map-format) cuts one corner out of an eight-metre square. `path` lists up to 32 local X,Z pairs separated by colons. Each axis runs from −1 to 1 about the placement center, scaled by half the width or depth. Omit `path` for a rectangle. Name the location with `locationName` to reference it in a script or link a boulder.

Use **Object → Day weather** (`weather`) and **Night weather** (`nightWeather`) independently. **Moonbeams** is night only. Above ground, the last overlapping location with an explicit setting for that time wins. **Map default** lets earlier choices through. Weather fades as the hero crosses the outline, and the underlying map weather keeps advancing. Caves ignore these overrides. [Location lookup](../src/arena.zig) · [Weather transitions](../src/weather.zig)

**Showers** runs a changing weather cycle. **Light rain**, **Rain**, **Storm** and **Fog** last while the hero stays inside. **Clear** keeps the sky clear. **Fair**, **Clearing** and **Birds** repeat their outdoor phases. On the Coast, the Great Twinned Toad’s clearing uses `weather=light nightWeather=moonbeams`. A separate night light on the same polygon gives the ground a soft blue tint.

## Cave-ins

Draw and name a [location](#locations-and-weather). Place and select the boulders, then use **Drop on location** to link them to it. When pasting a linked boulder into another map, include its named location in the selection or use a map that already has the location. `rollTo=x,z` rolls a linked boulder from its authored position to that point. Landed boulders block movement, strikes and sight.

A group normally drops on location entry. A trigger can take over that group with **Collapse linked boulders**, which starts the fall and waits for it to settle. Assign all of the trigger's condition targets and require only one state for each flag. Follow with **Turn toward boulders** or **Open dialogue**. **Hold hero** suppresses gameplay input while letting the hero clear a blocked landing. **Linked boulders settle** can trigger another sequence after landing. [First cave example](../worlds/first_cave.world)

## Location lighting

Draw or select a [location](#locations-and-weather). In **Object**, raise **Light** from **Off**. Click a **Tint** swatch and drag **Edge fade** to soften the transition into the surrounding scene. **Roundness** softens the light toward an oval inside the outline. Triggers and boulders still use the full outline. A light can stand alone without a name, script or visible prop.

Choose **Always** or **Night only** under **Light hours**. **View day** and **View night** preview lighting only. They leave the weather, saved schedule and playtest clock alone. Try a warm center with a larger, dimmer Moonlight oval around it. Overlapping lights mix. Under **Night sight**, choose **Normal** for the usual sight range or **Extended** to see farther into the lit part of the location, up to daytime range. The Coast toad arena uses **Extended** with its blue light. The extra sight fades with the light at the edges and still respects walls, terrain and blindness.

Locations store `light`, `lightFade` and `lightRound` as percentages, `lightTint` as a swatch index, `lightNight=1` for night only and `lightSight=1` for extended sight. Unlit locations keep their old behavior.

## Area borders

Open **Ground → Area borders**. Click a map edge or Shift-click an existing border to start, click inside one area to add corners, then click its boundary to finish. Right-click while drawing to remove the last point. Click the side you want to name and enter its title. The other side keeps its title. Right-click inside an area to rename it or give a blank map its first area title. Renaming updates the map's trigger references.

Every point on a border has a square handle. Drag a handle to move the point, click a line to add one, or press on the line and drag to add and place it together. Right-click a point to delete it. A border's two ends slide along the edge they divide and can't be deleted. Borders that meet the one being edited stay attached. A handle turns red and the border holds its last valid shape while the pointer is somewhere the borders would cross. Esc cancels the drag, and each change is one undo step.

From version 8 onward, the map stores a starting `area_title` for the whole floor and one `area_border` record per split. Each path lists X/Z coordinates. The first side follows the drawn path and returns along the polygon perimeter. The second follows the path in reverse. Every split covers the same space as its parent, with the newer area taking priority on the shared edge. Floor-edge endpoints follow an edge when the floor resizes. An optional `anchors` pair preserves endpoints whose original attachment differs from the current floor, with values `interior`, `x`, `z` or `corner`. Script actions can still show a title, including on maps with area borders.

Area titles follow the hero's grounded position. A new game shows the starting area's title on first movement. On a crossing, the destination title appears after the hero stays on that side for a moment. New checkpoint labels use the area at the hero's saved respawn position. [Area geometry](../src/areas.zig) · [Coast map](../worlds/start.world)

## Dialogue and triggers

Use **Script → Dialogue** for lines, speakers, portraits and response links. Responses can set flags or end dialogue. **Preview** starts at the selected line. **Add trigger** can bind a conversation to interaction at a named location. Events also include map load, location entry, chest opening and conditions becoming true. Conditions can check flags and completed conversations. Actions run in order. On simultaneous events, higher-priority rules start first. Repeating entry rules rearm on exit.

Use **Enter a location** or **Exit a location** with a named area or named location. Choose an edge to limit the direction of travel and a **Settle time** to require the hero to stay on the new side before the trigger fires. Crossing back before that time cancels the transition. Area crossings, location exits and location entries with an edge or settle time use the hero's grounded position, so ladder crossings count when the hero steps off. An entry into a placed location with any edge and zero settle time fires as soon as the hero is inside. Interaction uses the hero's current position and chest opening uses the chest's position. Both can reference areas. **Linked boulders settle** and boulder action targets require placed locations.

The coast intro uses **New game starts** with **Wake hero**. **Clear equipment** removes the loadout, arrows and memorized spell and locks Tome equipment changes. Collecting equipment unlocks that item in the Tome. **Open a chest at a location** matches the chest position, and **Collect chest contents** grants the loot from the triggering chest.

Scripts are stored as `dialog_line:`, `trigger:` and `script_flag:` records. `script_ids:` preserves allocation history so checkpoints cannot transfer deleted records' progress to replacements. F5 runs the draft script in a playtest. [Script runtime](../src/script.zig) · [Dialogue fixture](../worlds/test_dialogue.world) · [Coast example](../worlds/start.world)
