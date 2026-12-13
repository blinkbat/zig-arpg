# Map editor design

A `.world` file stores terrain, placements and scripts. Use the README for the editor controls. [Editor guide](../README.md#editor)

## Map format

The file begins with its version. The floor is centered on the origin, and its width and depth are in metres. An `at:` record gives the kind and X/Z position, optionally followed by yaw and scale. Yaw is in degrees and defaults to +Z. Stick to the fields that the kind supports. Lift is relative to its ground seat and lean pivots about the foot.

```text
version: 5
name: Example
floor: 54 54
start: 0 3.5 0
at: tree -11.2 6.4 212 1.04 lean=2.5 leanDir=140 seed=88213
at: arch 9.8 -2.8 0 1 w=1.68 d=0.46 top=3.03 missing=4
at: pib -11.5 2 90
```

`world.fieldsOf` defines the fields shared by the writer, parser and Object gauges. Unknown keys and invalid values fail loading. Ramps, bridges and locations require `w` and `d`. Ruins also require `top`. The same dimension keys describe half-extents on ruins and ramps and full dimensions on bridges and locations. `item=sword` sets a chest's contents, and an omitted item defaults to a Cracked Soul. Runtime placement IDs survive editor gestures and undo. They are assigned again on load.

`ground:`, `water:`, `cover:` and `border:` rows start with a zero-based row index and fill the version's grid width. Write `value*count` for a run and `_` for a dry water cell. Version 2 added height and water, version 3 added cover, version 4 expanded the centered grid and version 5 added border styles. Version 6 adds murkwater to the water row. Use a plain level for clear water and `murk/-1` for murkwater at level -1. Older rows retain their world coordinates. Omitted rows inherit level, dry moss with a soft border. The parser accepts legacy trunk-bridge leaf overrides and pre-v4 pier and wall `missing` keys, and the writer drops them. `climate: showers` enables the weather cycle. As clouds build, outdoor light gradually becomes darker, cooler and less saturated. Winds shift during rain, and some showers build into downpours with brief, directional lightning flashes. [Parser and fields](../src/world.zig) · [Terrain rules](../src/terrain.zig) · [Pond containment](WATER.md)

Bright outdoor daylight can bring passing sunbeams with slowly rising dust motes. On maps with showers, rain can build or ease between wet spells, and fair skies may follow with birds or sunbeams. Light splashes follow raindrops onto ground and water. Banks of low fog sometimes drift outside during dry spells, most often at night and around dawn. [Weather](../src/weather.zig) · [Ground fog](../src/weather_fog.zig)

### Saving and loading

Maps save under `worlds/<name>.world` in the checkout or the Wanderer app-data folder. A by-name load reads the disk copy first and falls back to the bundled map on a missing file. A malformed disk copy raises an error. The build embeds maps in `worlds/` and separates `test_` fixtures from shipping maps. Play defaults to `start`, then the first bundled shipping map in name order, then an empty floor. Tests may write only `test_` map paths. [Map store](../src/world.zig) · [Naming and fixture rules](../src/map_files.zig)

Shared Look settings save to `src/assets/looks.json` in a checkout or `looks.json` in Wanderer app data. Checkout discovery walks up from the working directory and then the executable directory, looking for `build.zig.zon` and `src/wardrobe.zig`. Builds embed the checkout file as the defaults. `applySavedFields` fills missing saved fields from those defaults. An older `hero.json` can supply the hero outfit. An unreadable `looks.json` falls back to bundled art and blocks saving over the bad file. [Look store](../src/looks_store.zig)

## Placement

The ghost holds the transform the next click will place. A successful click rolls the next ghost and a refused click keeps the current one. `jitter.bounds` supplies kind-specific variation. The overlap test compares each existing footprint against the candidate. A single footprint must cover most of the candidate to refuse it. A refused drag restores the selection, and shrinking the floor requires every placement origin and the hero start to fit. The loader and editor share placement limits, with shared fixture slots and space reserved for possible slime splits. [Placement checks](../src/jitter.zig) · [Arena capacities](../src/arena.zig)

`Ground.seat` sets placement height, including draft for floating props. Fish and floating debris require water at the placement point, including on partly flooded ramps. If a pond drains, fish placements remain in the map and floating debris settles to the bed. Grounded debris stays seated on the terrain. The cover brush targets the bed beneath a pond. Grounded crates and barrels have solid footprints. Low planks and floating debris allow passage. Walking and sight use height sections of posed ruins, and strikes test the posed stones. Solid props update their collision bounds when tilted. Boulder sight uses a section at eye height.

Place `trunk_bridge` or `snag_bridge` in its landed position. Its `w` and `d` are the span's length and width, and `fellFromFar=1` places the upright trunk at the yaw-facing end. **Fell from this end** changes the starting bank. The editor and game share bank and deck checks, and the deck supports walking as soon as it lands. The rebound is visual. [Bridge geometry](../src/bridge.zig)

An `iron_gate` opens from the side opposite its yaw direction. Its editor arrow points from that side toward the gate, and **Reverse opening side** turns it 180 degrees. Inspecting the other side prompts the Wanderer's remark. The raised gate permits travel both ways and keeps its state on return visits and in crystal checkpoints. Existing maps can still load the old square stone gateway.

Editor arrows show the fall direction of trunk and snag bridges, the destination of rolling boulders and the hero's starting facing.

## Live edits and baking

Sculpted terrain uses faceted corners on cliff edges, including where terraces meet at different heights. The editor and game derive them from the saved levels, so existing maps pick them up on load. Terrain sampling and collision follow the same edges. Ladder landings and the cliff faces used by cave fixtures keep the shape they need for placement. [Terrain shape](../src/terrain.zig) · [Cliff mesh](../src/ground_art.zig)

A changed placement hides its baked range and draws a cached local specimen. `grove.liveMatrices` poses trunk segments and crown attachments so the base stays pinned to the same footprint in live and baked views. The worker rebakes affected batches after a gesture settles. Fixture-only edits can reuse the scenery. Terrain edits also reuse it when placement heights and plant fog anchors stay fixed. The main thread swaps the result and leaves edits made during the bake in the live tier. [Editor view](../src/editor_view.zig) · [Scenery batches](../src/grove.zig)

Transform edits that leave terrain intact refresh the editor's collision and sight layout on the built ground before the mesh bake. Editor bakes skip pursuit routing. A completed bake leaves newer edits in the live layout. Live shadow casters use the same matrices as their drawn meshes. Terrain caches use the ground build serial, and collision-aware sight also tracks layout and trunk recipes through `Arena.sightRevision`. Ground cover IDs map to `wardrobe.Part` names in the ground texture. [Arena loads and sight](../src/arena.zig) · [Lighting](../src/lighting.zig)

The shader map texture has a narrower set of inputs than CPU sight. On raised ground, a layout refresh can reuse the previous upload when the ordered opaque blocks, landed boulders and gate lintels match. The renderer still checks the fire data, and flat ground also packs trunks and eye-height sections. To verify this path, move a tree on raised ground and check that the sight revision advances while the shader data stays byte-identical. Move a pier in the same fixture to check that the texture is invalidated. [Editor layout refresh](../src/editor_view.zig) · [Shader map cache tests](../src/lighting.zig)

F5 and both **Play from here** actions flush pending edits, validate the start against the active trunk recipes and build the pursuit graph. An unsuitable point keeps the editor open. F5 starts a separate character on the edited map. Esc restores the selection, camera and undo history. **New Game** validates the adventure map's saved start. A blocked start at application startup opens the editor for repair. Starting and leaving a playtest keep the title's adventure map separate from the draft. [Editor session](../src/editor_session.zig) · [Startup](../src/main.zig)

## Materials and undo

**Look** edits selected objects of the lead model. Isolation edits its shared defaults. A placement stores only its explicit overrides, such as `leaves.red=120` or `crown=weeping`. **Use the default** clears a part's overrides, and stepping past the last generator option restores the shared recipe for that row. Generator edits rebuild changed geometry while the previous mesh stays visible. The tree viewer's **Inspect leaf spray** shows one branch. In isolation, M cycles models and Tab cycles parts and the Generator. C switches material panels, G enables arrow-key slider editing and E cycles patterns. [Generator recipes](../src/generation.zig) · [Look panel](../src/editor_look.zig)

`wardrobe.Cuts` gives each distinct part override a stable slot while it is in use. Material edits update `materialData`. Stone carries the slot in vertex alpha because its UVs encode fog and variation. If no slot is available, the edit rolls back. Bridge wood and cut-face patterns are baked into the falling geometry. [Materials](../src/wardrobe.zig)

Gestures and Look changes share one undo stack. Placement entries preserve the touched records and their order. Save writes map and shared Look files independently. New and Open prompt for unsaved map edits and carry the shared Look draft forward.

## Cave travel

Place **Cave door** at the foot of a cliff to recess the entrance into the rock. Use **Add door vines** or **Remove door vines** in the Object panel or right-click menu to change its cover. **Cliff vines** are a separate decoration. The seed changes the entrance or vegetation. Removing the cliff leaves the placement available to move or restore.

Right-click the entrance and choose **Name door**. Use **Set destination** on the source to pick a map and its named door or **Hero start**. **This map** links doors on the map being edited. The fields are `doorName=`, `destination=` for the map filename stem and `targetDoor=`. Door names use letters, digits, hyphens and underscores and must be unique in the map, ignoring case. Renaming a door updates its incoming links on the same map. Clearing its name or deleting it clears those links. **Save As** keeps links within the copied map.

An arrival door with no destination leads back to the source entrance. An unlinked, unnamed cave uses the Undercroft, where the legacy `cave_exit` also leads back to the source entrance. `climate: cave` sets lantern-lit visibility. Interact to inspect vines covering a door, then cut them with one sword hit to enter. Travel fades through black and keeps visited map state in memory for the session. [Travel and return links](../src/cave_travel.zig)

## Cave-ins

Draw and name a rectangle with **Ground → Location**. It stores dimensions and a `locationName=` and has no collision. Place boulders where they should land, select them, and use **Drop on location** to link the group to the rectangle. A linked boulder with `rollTo=x,z` rolls from its authored position to that point. Landed boulders block movement, strikes and sight.

A group normally drops when the hero enters its location. **Collapse linked boulders** can instead start the group from a trigger and wait for it to settle. **Turn toward boulders** and **Open dialogue** can follow. **Hold hero** suppresses gameplay input during the sequence and lets the hero move clear of a blocked landing. **Linked boulders settle** can start another trigger after the rocks land. [First cave example](../worlds/first_cave.world)

## Dialogue and triggers

Open **Script → Dialogue** to author lines, speaker names, portraits and response links. Responses can set flags or end the conversation. **Preview** runs from the selected line. **Add trigger** on a conversation can bind an interaction to a named location. Other events include map load, location entry, chest opening and conditions becoming true. Trigger conditions can check flags and completed conversations. Actions run in order, with higher-priority rules starting first for simultaneous events. Repeating entry rules rearm when the hero leaves.

Select a portrait and open **Portrait settings** to edit the upper and lower gradient colors, the key light's direction, and the key, fill and rim light strengths. Each line stores its own settings. **Preview** shows the result in dialogue, and **Reset portrait** restores the default lighting and gradient.

**New game starts** and **First movement in a new game** drive the coast intro through **Wake hero** and **Show title**. **Clear equipment** empties the traveler's loadout, removes arrows, clears the memorized spell and disables equipment changes in the Tome. Collecting a sword restores access to the sword. **Open a chest at a location** matches the chest position. **Collect chest contents** grants the contents of the chest that fired the trigger. Script changes save and undo with the map as `dialog_line:`, `trigger:` and `script_flag:` records. When needed, `script_ids:` preserves the allocation history so an older checkpoint cannot give a replacement record the progress of a deleted one. F5 runs the edited script without starting a new save-slot adventure. [Script runtime](../src/script.zig) · [Dialogue fixture](../worlds/test_dialogue.world) · [Coast example](../worlds/start.world)
