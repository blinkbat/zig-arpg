# Map editor design

Wanderer stores hand-placed objects and painted terrain in the same map. The editor draws a changed object immediately and rebuilds the static scene after the gesture settles. For controls, see the [editor guide](../README.md#editor).

## Map format

A `.world` file starts with its version. The floor width and depth are in metres, centred on the origin. Each `at:` record starts with a kind and position in the x/z plane. Yaw is in degrees and defaults to zero, facing +Z. Ramps, bridges and locations require `w` and `d` dimensions. Arches, piers and walls require those dimensions and `top` for height. Optional fields can set scale, lean, lift, seed and appearance for the kinds that support them. Lean pivots about the foot. Lift is measured from the ground under the object. Runtime IDs survive edits and undo and are omitted on save.

```text
version: 5
name: Example
floor: 54 54
start: 0 3.5 0
at: tree -11.2 6.4 212 1.04 lean=2.5 leanDir=140 seed=88213
at: arch 9.8 -2.8 0 1 w=1.68 d=0.46 top=3.03 missing=4
at: pib -11.5 2 90
```

The writer and parser share the kind-specific fields in `world.fieldsOf`. Unknown keys fail to load. The reader accepts legacy `leaves.*` tailoring on trunk bridges and `missing` on pre-version-4 walls and piers. Saving omits these fields. Trees, snags and flowers can override individual generator rows, such as `crown=weeping`. A chest names its contents with `item=`, for example `item=sword`. With no item specified, the chest holds a Cracked Soul. A crystal's seed varies its growth and gem, and its growth blocks movement like a chest. A placement can override material traits such as `leaves.red=120` on its model. Unset options and traits inherit the model defaults in `looks.json`. The optional `climate: showers` header enables the weather cycle.

The floor limits live in `world.zig`, the largest set by the grid's extent. The cell size, level range and rise per level live in `terrain.zig`. Each terrain row starts with its zero-based row index. A bare value fills one cell and `value*count` repeats it. Each supplied row must fill the grid width for its file version. Version 2 added `ground:` and `water:` rows, with `_` for dry cells. Version 3 added named `cover:` rows. Version 4 enlarged the centred grid. Version 5 adds named `border:` rows for the edge style painted on each cell. Omitted border rows inherit the soft terrain blend. Older rows load at their original world coordinates. Omitted rows default to level zero, dry ground and moss, so older maps retain their appearance. Ramps and ladders are placements. Pond containment and drainage follow the [water rules](WATER.md).

When opening a map by name, the editor prefers the copy on disk and loads the bundled copy if the file is missing. A malformed disk copy raises a load error.

## Placement

Leaning a ruin tilts the visible stones. Walking, sight, strikes and flight use upright geometry at the ruin’s yaw and lift.

The ghost shows the exact transform the next click will place. A successful placement rolls the next ghost. A refused click keeps the current roll. Each kind's yaw, lean and scale ranges live in `jitter.bounds`. Ruins take width, thickness and height to keep their stones a consistent size. Foes use yaw alone to preserve combat dimensions.

One existing footprint must cover most of the candidate's footprint to refuse placement (`jitter.zig`). This test is directional. Grass can sit beneath a canopy or inside an archway when its footprint clears the trunk or posts. A refused drag restores the selection. Shrinking the floor requires every placement origin and the hero start to fit. The editor and loader enforce the same placement limits. Some kinds share a limit, including braziers and torches. Foe placement reserves room for every possible slime split.

A fish placement marks the home of a school. The editor checks for water at the placement coordinates, including on partially flooded ramps. If the pond later drains, the placement stays on the map and spawns a school again when its home is underwater on load.

The cover brush targets the bed beneath water, so you can paint a submerged tile from the same view you use on dry ground.

**Props → Shipwreck** places a broken hull that blocks movement and strikes. **Props → Debris** places shadow-casting planks, crates and barrels. Grounded crates and barrels have solid footprints. Low planks and floating debris allow passage. Debris has no interaction prompt. The floating entries require water when placed, sit at their draft and bob in play, and settle onto the bed if the pond drains. Grounded entries sit on the terrain even underwater.

`trunk_bridge` and `snag_bridge` placements describe the landed span. Their `w` and `d` fields hold its full length and width. The trunk starts upright at the end opposite its yaw, or at the yaw-facing end when `fellFromFar=1`. The editor uses the same bank and deck checks as play. Changing the felling end saves with the map and takes one undo step. The deck supports the crossing as soon as it lands. The brief rebound is visual.

## Live edits and baking

Unedited objects draw from world-space batches. When an object changes, the editor hides its baked vertex range and draws a local specimen under the new transform. The specimen cache keys on kind, seed, shape, recipe, style and fitting. Moving, turning, leaning, scaling or lifting the object reuses that geometry.

Live trees and snags use separate transforms for trunk segments and crown attachments. The base ring stays horizontal on its collision footprint as the tree turns, leans or scales. The bake uses the same trunk pose.

Once edits settle (`editor_view.bake_delay`) and the gesture ends, a worker rebuilds any changed scenery batches. Fixture-only edits refresh the arena on the main thread and reuse existing scenery meshes. Terrain edits can skip a scenery bake when placement heights and plant fog anchors stay fixed. A scenery bake after a terrain shape change rebuilds every batch. The main thread uploads replacement meshes. Objects edited while the worker ran stay live across the swap. Moving a baked caster invalidates its old static shadow, and the live object casts into the actor layer. Fixture moves, terrain changes and completed bakes also invalidate static depth. The editor benchmark drags a tree and scrubs its yaw, then sculpts a ring of ground.

Editor loads refresh collision, sight blockers and shader map data. Right-click the map and choose **Play from here** to start at that point, or press **F5** to use the camera target. Both flush pending edits, validate the start and build the pursuit graph. If the point is unsuitable, the editor stays open. Returning restores the editor selection, camera and undo history.

Play validates the saved hero start on load. A map with a blocked start opens in the Editor so you can move the marker to open ground.

## Materials and undo

On the map, Look edits apply to selected objects of the lead selection's model. Isolating the model edits its shared defaults. Each distinct set of overrides for a part occupies a stable slot in `wardrobe.Cuts` while any object uses it. Material edits update the `materialData` texture. Stone carries the slot in vertex alpha because its UVs already encode fog and variation. An edit that exceeds `wardrobe.max_cuts` rolls back.

Generator edits change geometry. The editor keeps the old meshes visible until the worker finishes. Playtest and play apply the current trunk recipes to collision.

Trunk and snag bridges have Look controls for the outer wood and the cut faces. Their patterns are baked into the bridge vertices and follow the trunk as it falls. The snag's split top uses the same wood as its cut faces.

Map gestures and Look edits share one undo stack. Placement edits store the affected records, preserving their IDs and order. Save writes dirty map and model files independently. New and Open prompt for unsaved map changes and carry model edits forward.

## Cave travel

Place Open cave, Vine-covered cave or Cliff vines from the Ground palette. Point at the foot of a cliff to attach the preview to its face. The seed changes the rock profile or vine growth. Re-roll or use New seed for a different result. A cave whose cliff is removed stays in the map so it can be moved or restored.

Right-click a cave and use **Name door** or **Set destination**. Choose a destination map, then pick one of its named doors. **This map** links to a door on the map you are editing. **Hero start** arrives at the selected map's start marker. The `.world` fields are `doorName=`, `destination=` for the map filename stem, and `targetDoor=` for the door on that map. Names use ASCII letters, digits, hyphens and underscores. Door names are unique within a map and match regardless of case. When you arrive at a named door with no destination, it leads back to your source door. Unnamed caves without links still open the Undercroft, and existing `cave_exit` records support the old map-start return. A `climate: cave` header gives the map lantern-lit visibility.

The hero can cut vines with the sword. Standalone vines cover a cliff face, and the vines on a cave must be cleared before entering. Travel fades through black and preserves the state of each visited map for the current play session.

## Cave-ins

Choose **Ground → Location** and drag out a rectangle on the map. Use **Name location** from its right-click menu. Its `at: location` record stores the center, width and depth, and `locationName=`. Locations are editor outlines that do not block movement.

Place boulders where they should land. Select them and use **Drop on location** from a boulder's right-click menu to choose the named location. The linked boulders begin overhead and fall when the hero reaches the rectangle. At touchdown they block walking, strikes and sight. Their fall state stays with the map when traveling. Choose **None** to unlink a boulder.

A linked boulder with `rollTo=x,z` starts at its authored placement and rolls to those coordinates. To control a group from a script, select its named location in the **Collapse linked boulders** action. This starts the group and waits until every rock settles. The trigger can use a separate location for the approach. Follow with **Turn toward boulders** and **Open dialogue** to stage a reaction. **Hold hero** suspends gameplay input during the sequence and allows the hero to walk clear of a blocked landing. **Linked boulders settle** can also start a separate rule when a group lands.

## Dialogue and triggers

Open **Script → Dialogue** and add a conversation. Write the opening line, name the speaker and choose a portrait model. The portrait uses a close-up of the model with the current Looks. Add lines and point responses at their destinations, or let a response end the conversation. **Preview** starts at the selected line and lets you try the branches with the same controls as play.

To make a conversation playable, draw a **Ground → Location**, name it, and open **Script** with the location selected. **Add trigger** on a conversation creates an interaction rule linked to it. In **Triggers**, you can also start a rule when the map starts, the hero enters a location, or all its conditions become true. Rules can check flags and completed conversations. Actions run in order and can open a conversation, wait, or set and clear flags. A response can also set a flag. Higher priority runs first when events happen together. Repeating location entry rules rearm when the hero leaves the location.

**Clear equipment** strips the current traveler's loadout and memorized spell. The coast and first cave start fresh travelers unarmed while preserving saved gear. An **Open a chest at a location** trigger matches the chest's position. **Collect chest contents** takes the item from that chest in the same interaction and equips a sword when present.

Script edits participate in map save, undo and redo. **F5** runs the map with its current script. When traveling, each visited map keeps its trigger and dialogue progress for the play session. The map stores conversations, rules and flags as `dialog_line:`, `trigger:` and `script_flag:` records. [Example fixture](../worlds/test_dialogue.world)

**New game starts** and **First movement in a new game** run when Play starts a fresh adventure and when the hero takes their first step. Use **Wake hero** for the button-driven wake-up and **Show title** to display an authored title. [Coast map](../worlds/start.world)
