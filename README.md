# Wanderer

A silent, top-down 3D action RPG in Zig 0.14.1 and raylib. A new traveler carries life and mana flasks and finds their first sword in the cave. Explore moss-covered ruins or build a world in the map editor.

## Play

Open `zig-out/bin/wanderer.exe`, or run `.\run.cmd` to build and play. The executable embeds its fonts and shaders. The build wrapper finds Zig in the sibling `.zigtoolchain` directory or on PATH.

Choose **New Game** on the title screen and pick a save slot. A new game opens beside the shipwreck. Press any button to wake the hero, then take your first step to reveal **Mirevein Coast**. Sit at a crystal to save, and choose **Continue** on the title screen to resume from that checkpoint. Starting over in an occupied slot asks for confirmation and replaces its checkpoint at the first crystal rest. Press **Esc** or **Select** during play to open the game menu. Press **F2** or **Start** to open the Tome. Open **Debug** for coordinates, frame timing, the frame watch, time of day and retro filters. Use left or right on the **Retro Filters** row to preview a preset, or open it to adjust individual effects. Drag a slider with the mouse or select it and press left or right on the keyboard or D-pad. Shift or LB takes larger steps. Holding a direction glides after a short delay. Presets, **Reset to Default**, and **All Off** apply immediately. Depth Blur keeps the hero in focus, Bloom adds halos, and Vignette darkens the corners. The HUD and menus stay sharp. The game keeps your settings for the session.

| Action | Keyboard and mouse | Controller |
| --- | --- | --- |
| Move | WASD or arrow keys | Left stick |
| Aim independently | Point at the ground when using a mouse attack or guard | Right stick |
| Light strike / Quick shot / Cast | J or left click | RB / R1 |
| Heavy strike / Charged shot / Cast | K or Shift + left click | RT / R2 |
| Cycle right-hand slot | E | D-pad right |
| Cycle left-hand slot | F | D-pad left |
| Toggle lock-on | Tab or middle click | Click right stick |
| Switch locked target | Z / C or mouse wheel | Flick right stick |
| Guard / Use left-hand weapon | L or right mouse | LB / L1 |
| Parry | Tap U | Tap LT / L2 |
| Run | Hold Shift while moving | Hold B while moving |
| Dodge | Space | Press B |
| Drink selected flask | Q | X |
| Cycle flask | R | D-pad down |
| Interact: open a chest, pick up, rest, fell a trunk | Y | Y |
| Game menu | Esc | Select |
| Tome | F2 | Start |
| Progression while resting at a crystal | C | Click right stick |
| View controls | F1 | Select, then Controls |
| Toggle fullscreen | Alt + Enter | — |
| Advance the clock | T | D-pad up |
| Rise again after death | R | A |

### Visibility and combat

With the bow equipped, a quick shot releases after a short draw. Hold the heavy-attack control to keep a charged shot nocked or Firebolt ready through a wand or staff. An off-hand wand charges with the left-hand action. The hero moves more slowly while charging. Release the control to fire when ready. A tap fires as soon as the charge is ready. The bow twinkles at full draw, and its weapon slot shows the remaining arrows. Resting at a crystal and rising after death leave the quiver as it was.

For a bug screenshot, turn on **Debug → Coordinates** and point at a landmark such as a tree, boulder or ruin. The gold tag names its kind and the one-based number of its `at:` record in the current map. The readout includes the map name, placement X/Z and seed so the object can be found in the saved map. The grid follows the terrain and labels intersections in world X/Z. The pointer also reports ground elevation. The toggle lasts for the session, including the editor and F5 playtests.

World objects fade into sight and fade away as sight closes. Their visual effects follow the same transition. A dropped Cracked Soul gathers light as it appears. Collecting it awards the souls immediately while its glow and rising trails fade away.

Press **F2** or **Start** to open the Tome. See your attributes and resources under **Stats** and assign available gear under **Equipment**. Click a tab or switch pages with **Tab** or **RB**. Each hand has its own slots. Bows, poleaxes, spears and staves occupy both hands while active. The spear thrusts straight ahead. Hold the left-hand action to guard with a buckler, or tap it to use the equipped left-hand weapon.

While resting at a crystal, press **C** or **click the right stick** to open Progression. Use **Spells** to memorize Firebolt or **Passives** to spend souls on points and allocate nodes. You can refund a node if the remaining nodes stay connected to the root. Wand and staff cast the same spell. The staff hits harder, while the wand leaves a hand free. F5 playtests start with a separate character, and **F1** also opens the Tome there. [Character systems](docs/SYSTEMS.md)

The hero’s sight is short by lantern at night and widens with the sun toward noon. Unexplored ground fades to black beyond the light. Previously seen terrain stays dim blue. Gateposts, standing masonry, trunks, and snags cast fog that softens with distance behind them. Open doorways admit sight for the hero and enemies. Nearby braziers extend visibility where the hero has a clear view. Enemies and their cast shadows fade together at the edge of sight. Stone, trunks, and foliage in front of the hero darken over the hidden hero, or lighten where the cover is already dark. Doorways also admit movement beneath their arches, and blades meet individual stones at the height of the swing.

Lock-on selects the nearest visible living enemy in range. Flick the right stick toward another visible enemy to switch. The camera follows the hero during lock-on. Running spends stamina. After a recovery delay stamina returns, more slowly while guarding. An unaffordable action flashes the stamina bar amber and gives a short controller rumble. Movement strafes while attacks and guard face the selected foe. A moving dodge follows your movement direction.

Movement sets your facing when you have no independent aim. Watch a Pib's blade or a slime's swell. A raised sword or a glowing eye signals a committed attack. Tap parry just before impact to deflect the blow. Parries and hits fill the stun bar under a foe's health, and heavy strikes fill it faster. A full bar stuns the foe: stars circle its head and it cannot act, and it takes extra damage until the bar drains. Each stun leaves a foe harder to stun again. Built stun drains on its own unless you keep up the pressure. Holding guard spends stamina to block frontal hits. An empty guard breaks. Light and heavy attacks step forward, the heavy one farther. A short swoosh follows the sword tip during the cut. Pressing B launches a dodge immediately. Keep B held to run out of the landing. On a released stick the dodge carries straight, and blends into the direction held on landing. Its opening grants invulnerability, and its recovery leaves you exposed. Flasks restore health.

Windows XInput controllers support dual-motor rumble. Other mapped controllers use raylib for input.

A roll narrows the hero's footprint so they can slip through tight gaps. Foe bodies still stop the roll. Time the invulnerable part of the dodge to roll through swings, overhead blows, and projectiles.

## World and encounters

Play opens the coast in `worlds/start.world`. The nearby cave leads to the first sword. Terrain rises in whole steps. Walk off a ledge to drop, take a ramp, or walk into a ladder to climb. Climbing lowers your guard. Water blocks movement. All ground foes take ramps and drops, and Pibs also climb ladders. A full step separates combatants from each other's blows.

| Encounter | What to watch for |
| --- | --- |
| Pib | It winds up a sword slam. From mid range it can charge along a fixed heading, and a missed charge can leave it prone. |
| Mold slime | It swells before lunging and can poison on contact. A badly wounded slime can split. The smallest slimes stay whole. |
| Regal Slime | It scrunches under its glowing crystal crown, then sends out a pulse that heals itself and nearby slimes. It hops away from threats and lunges when cornered. |
| Caustic Bloat | It flies over cliffs and can rise beyond sword reach. A hit or its own close-range burst releases a lingering poison cloud. Other foes caught inside take damage too. |
| Mud Golem | It whacks, sweeps wide, and from mid range starts a leaping slam. The impact shakes the camera nearby. The slam breaks through guard and parry and hits other foes in its path. Step aside or dodge it. One parry is not enough to stun the golem. |
| Spine Spitter | This slow snail leaves a mucus trail and gapes before firing a fast spine. Its shell crumbles as it sinks into the ground. |

To escape a foe, leave its territory and pull clear of it. It heads home carrying its wounds. If it spots you along the way, it can turn back, chase you down, and attack again.

Pibs sometimes drop a Cracked Soul. Look for a white light with rising trails and press Y nearby to gain souls. The editor lists Cracked Soul under **Interactables**.

Stand in front of a chest and press Y to open it. The item stays inside until you press Y again to take it. A banner names the item you collected. Chests block movement and blades while allowing sight past them.

A blue crystal hovers over a cluster of crystal growing from the ground and casts blue light on nearby surfaces. Press Y beside it to sit cross-legged and rest: the crystal kindles, and while the view dips to black your health, stamina, mana and flasks refill, poison clears, and every foe returns to its post. Move, press Y or attack to stand. Death costs your souls and returns you to the last crystal you rested at, or the map's start; opened chests, gathered items and explored ground stay as you left them. The editor lists Crystal under **Interactables**.

Place a **Bush** beneath **Tree** in the Props palette for a low, spreading canopy. Both use the tree generator. **Trunk height** changes stem length, and **Bough height** moves the branch attachments up or down the stem. Set shared defaults in Look or override a selected plant in Object.

Press **Y** beside a standing bridge trunk on its felling bank while wielding a weapon. The hero draws a sword for the chop and returns to their equipped gear afterward. The trunk kicks up dust when it lands and becomes a crossing in both directions. Open shortcuts stay open after resting, death and returning from a cave during the same play session.

Under **Units**, place a bird to see it peck and take flight when approached, or a rat to see it forage and bolt when the hero comes close. Place **Fish** in a pond to add a school. The fish dart around the chosen spot at different depths. The overworld map `worlds/start.world` enables passing showers with `climate: showers`. Rain darkens the ground and ripples the water. Clearing skies bring daytime sunbeams and a passing flock.

## Editor

Open **Editor** from the title or pause menu to edit a map and its models.

### Placing objects

The left sidebar's **Units**, **Props**, **Decor**, **Ground** and **Interactables** tabs group the placeable kinds. **Props** includes ruins, rocks and **Debris**. Boulders block sight, movement, and strikes. Rocks, stumps, and grounded crates and barrels stop movement and strikes. Debris casts shadows, and its floating entries require water. **Decor** holds walk-through grass, tall grass, cattails, flowers, and small rocks. A selected chest's **Item** row on the Object tab picks what it holds.

Pick an entry and click the floor to place one. The ghost previews the next placement, including any random yaw, lean or scale its kind allows. It turns red where the candidate footprint is too heavily covered by an existing object. Under **Props**, **Standing torch** plants a wooden stake. Aim **Wall torch** near a wall or pier to snap its bracket to the face, then adjust its lift on the Object tab. Braziers and torches share a placement limit. **Hero start** moves the start marker. **Floor dimensions** opens the floor size controls on the Object tab.

### Shaping and painting terrain

Under **Props**, choose **Trunk bridge** or **Snag bridge**. Place it across the crossing in its landed position and adjust **Length**, **Width** and **Yaw** in **Object**. Put both ends on dry banks. A red outline marks an unusable span. Right-click the end where the trunk should stand and choose **Fell from this end**. The gold arrow marks that bank and points in the direction of the fall.

**Ground → Sculpt height** paints height levels on the terrain grid. The Object tab sets the level and the brush radius. Shift paints back to level 0, and each stroke is one undo. **Water** fills the basin you click to the highest level its rim holds, or refuses where no rim holds; Shift+click drains the pond. Water stands only where ground holds it on every side, so a change that breaks a rim drains that pond in the same undo step. **Ramp** turns its run across the step nearest the cursor and climbs from the ground past one end to the ground past the other; its sliders are half run and half width. **Ladder** faces the wall beside it.

**Ground → Paint terrain** opens the material swatches. Pick a material, choose Round, Square or Diamond, then click or drag the radius slider. The outline previews the brush on the map. Drag to paint and Shift+drag to restore moss. Each stroke is one undo. Pick a **Stroke border** to blend, fray, scallop or break up the edge where two materials meet. Repaint an existing material to change just its border. Borders save with the map and undo with the stroke. Picking a cover selects its brush and material. Choose **Preview & edit tile** to see that material on its own. Use the arrows beside the material name to switch tiles. Edits change the shared material wherever it appears.

Select **Ground → Water** to tune reflection, transparency, refraction, ripple strength, and vertical reflection fade for all ponds. The sliders preview live in the editor and save with the shared Look settings. [Water rendering](docs/WATER.md)

### Selection and shortcuts

Click an object to select it, Shift+click to add or remove it, or drag a box over empty floor. Shift+drag adds the box to the selection. Esc clears the selection. Drag the selection to move it. Over a selected object the wheel turns it; Shift+wheel scales, Alt+wheel leans, Ctrl+wheel turns the lean direction, and Ctrl with Shift or Alt takes fine steps. Elsewhere the wheel zooms. Hold the right mouse button to look around, pan with WASD or the arrow keys, and press F to focus the selection.

Ctrl+C copies the selected placements. Point at the destination on the floor and press Ctrl+V to paste their center there, preserving spacing, orientation, seeds and appearance. With two or more objects selected, the **Group transform** panel moves them in steps, rotates them about their center, or scales their spacing and resizable geometry together. Each paste or group adjustment takes one undo step.

A right-click without dragging opens a menu for what lies under the cursor: an object gets Delete, Duplicate, Re-roll, its New seed or Mirror, and Focus; the hero start gets Focus; the ground gets Fill basin or Drain pond, Paint ground and Flatten ground with the Ground brush, and Hero start here. **Del** deletes, **Ctrl+D** duplicates in place with fresh jitter, **R** re-rolls the selection's jitter, **Ctrl+Z / Ctrl+Y** undo and redo one gesture at a time, and **Ctrl+S** saves. **F5** playtests from the camera target; Esc returns to the editor with its selection and undo intact. **P** toggles the retro filters in the editor view.

The **Object** tab holds the selection's sliders: yaw, lean, lean direction, scale, lift and seed, with a **New seed** button. Ruins drop scale and add half length, half thickness, height and **Mirror**; arches also take missing stones. With several objects selected, a slider shifts each one by the same amount. Click the current map title in the sidebar to edit it. Use **Save As** to save under a new filename. Maps save to `worlds/<name>.world` under the checkout or, for a standalone copy, under the Wanderer app-data folder. Shrinking the floor requires every placement and the hero start to fit. Open and New ask whether to save pending map edits. **Back** and **Esc** ask before returning to the title menu, with Save and Discard options when edits are pending.

### Editing materials

The **Look** tab edits materials for the selected objects. In isolation, it edits the shared defaults for that model. Pick a part from the strip at the top. **Color** has hue shift, saturation, contrast, brightness, and RGB dye sliders. The gradient on each adjustment shows how it affects the current dye. **Reset adjustments** restores neutral color grading for that part and keeps its base dye. **Texture** offers patterns for every editable material, including Rough grass, Wood grain, Pebbles, and Twill. Shade variance controls how strongly the pattern shows, and smoothness and pixel size control its edges and scale. For bark, leaves, deadwood, grass blades, stone, brazier bowls, rocks, stumps and decor, **Variation** sets the minimum and maximum hue shift and brightness; each object's seed picks its point in that range. The color grid shows the combinations. Set both ends of each range to zero for a uniform dye. **Cliff** adds a **Strata** panel for its soil bands: band spacing, contrast and waviness, and grit.

In the Look tab, **C** switches material panels, **G** toggles arrow-key slider editing, and **E** cycles patterns. On the map, **Tab** cycles the selected model's parts. In isolation, **M** cycles models and **Tab** also visits the generator when the model has one. Look edits share the undo stack with map edits. **Ctrl+S** writes whatever is dirty: the map, [src/assets/looks.json](src/assets/looks.json) in a checkout, or both. Builds embed the saved models as their defaults. A standalone copy keeps personal edits in the Wanderer app-data folder and can read older `hero.json` outfits.

On the map, the Look tab colors the selected objects alone: a slider sets that trait for every selected object of the same model, a bar marks the traits they own, and **Use the default** clears a part. The map saves these on each object's `at:` record (`leaves.red=120`). Press **Edit &lt;Model&gt; defaults** or **I** to isolate the model on a plain backdrop and edit the look every other object of it wears. Drag or use the arrows to orbit. On the hero, click the animation name or press **Enter** to cycle through gameplay poses and actions. I or Esc returns to the map without moving the camera.

Under **Ground**, place an **Open cave** or **Vine-covered cave** at the foot of a cliff. Right-click a door and choose **Name door**. On the door you want to travel from, choose **Set destination**, then select a map and door. Choose **This map** to link doors on the current map. An arrival door with no destination takes you back to the door you came from. Use the interact control to travel and the sword to clear covering vines. The screen fades out, switches maps or doors, then fades back in.

For a cave-in, choose **Ground → Location** and drag a rectangle where the hero should trigger it. Right-click the rectangle and choose **Name location**. Place boulders where they should land, then select them, right-click a boulder, and choose **Drop on location**. Select the named location to suspend the boulders above their landing points. They fall when the hero reaches the rectangle and block passage once they land.

**Reset to Game View**, at the top of the editor sidebar, restores the gameplay camera angle and zoom at the spot you’re editing. If you’ve panned off the map, it returns to the hero start.

### Procedural models

Select **Tree**, **Snag**, **Grass**, or **Flowers**, press **Edit &lt;Model&gt; defaults** in the Look tab, then choose **Generator** in the part strip. Each row shows the active rule. Click the left or right half of a row to change it, or use up/down to select a rule and left/right to change its value.

| Model | Editable generation rules |
| --- | --- |
| Tree | Trunk bend, spiral/paired/whorled branching, crown silhouette, leaf shape, arrangement along the shoot, fullness, leaf size, trunk height, bough height, and seed variation |
| Snag | Trunk shape, limb direction, split crown or spikes, root shape, and seed variation |
| Grass | Sprig or clump, blade arrangement, blade width, bend, and seed variation |
| Flowers | Pointed, rounded, or notched petals and bloom size |

On a tree, isolate it and choose **Inspect leaf spray** (Enter) to see one branch alone. Try lobed leaves in opposite pairs, lance-shaped leaves on alternating nodes, or fan leaves in whorls. A recipe change rebakes that model across the map in the background while the old meshes keep drawing. Seed variation changes the specimens within a recipe.

Trees, snags, and flowers also list their generator rows on the Object tab. Changing a row applies it to selected placements of that model. Highlighted rows are saved with each placement. Step past the last option to use the shared Look default again.

## Foundation

The LTTP sibling supplied the Zig/raylib build, fixed-step approach, camera orientation, and native XInput loader. The hero adapts the Soulslike sibling's directional gait, sword strokes, dodge and reactions to the paper model. The game and the editor's Look tab use the same rig. The HUD uses Balthazar from Soulslike for labels and Source Sans 3 for readouts. Both font licenses are in `src/assets/`. The raylib audio module is disabled at build time.

| File | Responsibility |
| --- | --- |
| `src/main.zig` | Arguments and the game loop |
| `src/driver.zig` | Fixed-step input buffering and the day/night clock |
| `src/play_view.zig` | Play camera, scene and menu drawing, and frozen menu frames |
| `src/editor_session.zig` | The editor session: save, discard, leave and the F5 playtest |
| `src/script.zig`, `src/editor_script.zig`, `src/dialog_view.zig` | Map triggers, dialogue authoring and the in-game dialogue panel |
| `src/pick.zig` | Terrain rays and object bounds used by the editor and coordinate overlay |
| `src/shot.zig`, `src/bench.zig` | The hidden `--shot`, `--ground-examples` and `--bench` modes |
| `src/frame_watch.zig` | The Debug frame watch: per-stage frame timing, spike and judder captures, and its log |
| `src/workers.zig` | The shared worker pool that splits fog, cliff rays and foe meshes across threads |
| `src/controls.zig`, `src/xinput.zig` | Keyboard, mouse, analog input, controller discovery, and dual-motor rumble |
| `src/game.zig` | Fixed-tick combat, attack timing, stagger, stamina, enemy behavior, impulses, and contact resolution |
| `src/world.zig`, `src/map_files.zig` | The `.world` map format, shipping and test maps, and map saves |
| `src/arena.zig` | Arena ownership, staged map loads, collision, floor bounds and strike obstruction |
| `src/bridge.zig` | Felling banks, fall and rebound poses, baked bridge materials, and walking support |
| `src/cave.zig`, `src/cave_travel.zig` | Cliff entrances and vines, cave transitions, and parked map state |
| `src/calc.zig` | Easing ramps, unit-to-byte and random-range helpers, and ground-plane (XZ) distances and angles |
| `src/arena_navigation.zig` | Waypoints, pursuit routes and terrain path caches |
| `src/arena_buckets.zig` | Coarse grid of the blocks and trunks near a point or segment, for collision and pathing queries |
| `src/arena_sight.zig`, `src/arena_bits.zig` | Sight blocker selection and transmission over loaded geometry, and the word bitsets they share with navigation and terrain |
| `src/terrain.zig` | Ground levels, water, ramps and ladders, the stride and drop rules, and terrain pathfinding across levels |
| `src/grove.zig`, `src/wardrobe.zig` | Seeded vegetation meshes, editable model parts, and materials |
| `src/looks_store.zig` | Finding the checkout, and loading and saving `looks.json` over the bundled defaults |
| `src/melee.zig` | Shared sword and spear poses and strike contact geometry |
| `src/bow.zig` | Bow dimensions and the arrow mesh shared by held and fired arrows |
| `src/fx.zig` | Bounded particle and decal pools, ballistic blood, and bouncing sparks |
| `src/hero.zig`, `src/hero_motion.zig`, `src/hero_view.zig` | Paper hero geometry, bow posing and string, posed joints, cape springs, and 3D model viewer |
| `src/pib.zig` | Paper Pib geometry, overhead chop, lunge, and trip |
| `src/slime.zig` | Slime gel shell, veins and eye, plus the Regal Slime's crown and healing motes |
| `src/art.zig` | Procedural gates, ruins, braziers and figures, hero, slime and Pib poses, smoke, and sword trails |
| `src/ground_art.zig` | The baked ground mesh: tops, cliff walls, ponds and ladders, and the surface shader's land tags |
| `src/canvas.zig` | The pen that draws triangles immediately or bakes them into a vertex list |
| `src/lighting.zig`, `src/surface.vert`, `src/surface.frag` | Scene lighting and shadows, depth fog, and water reflection and refraction |
| `src/hud.zig` | Health, stamina, mana, flasks, souls, controls, and the death screen |
| `src/hud_art.zig` | Paper panels, native-pixel PNG frames, pixel icons, engraved text, and the shared font loader |
| `src/menu.zig`, `src/retro.zig`, `src/retro.frag` | Title and pause menus, filter selection, and scene post-processing |
| `src/menu_ring.zig` | The spinning ring graphic drawn through the filter in the menus |
| `src/debug_view.zig` | The Debug coordinates overlay: ground grid, landmark tags, and the pointer readout |
| `src/editor.zig` | Editor state, per-gesture undo, selection and placement |
| `src/editor_tool.zig` | The editor's mouse tool: picking, ground hits, drags, box selection, brush strokes and wheel edits |
| `src/editor_input.zig` | The editor's per-frame mouse and keyboard sample and its key chords |
| `src/editor_ui.zig` | Shared editor colors, panel layout and widgets |
| `src/editor_view.zig` | The editor's live tier: per-object local meshes, the background bake, overlays |
| `src/editor_panel.zig`, `src/editor_look.zig` | Palette, Object tab gauges, prompts, and the Look tab's material and generator panels |
| `src/jitter.zig` | Per-kind jitter ranges, footprints and the overlap refusal |
| `src/scenery.zig` | Low-poly meshes for rocks, stumps and decor, and the boxes solid props block with |
| `src/wreck.zig`, `src/debris_motion.glsl` | Broken hull and debris meshes, floating draft, and shared bobbing for the scene and shadow passes |
| `src/masonry.zig` | Ruin sites, stone profiles for arches, piers and walls, and their footprints at body height |
| `src/trunks.zig` | Tree records, trunk growth, and the octagonal trunk foot |
| `src/generation.zig` | Tree, snag, grass and flower recipes edited in the editor's Generator panel |
| `src/vision.zig` | Fog-of-war grid, sight from the hero and braziers, and day/night reach |
| `src/bloat.zig` | Caustic Bloat geometry and motion |
| `src/golem.zig` | Mud Golem geometry, hobbling gait, and its whack, sweep and slam |
| `src/spine_spitter.zig` | Spine Spitter geometry and combat poses |
| `src/chest.zig` | Chest size, lid timing and its plank-and-trim model |
| `src/crystal.zig` | Resting crystal: ground growth, hovering gem, halo and its blue light |
| `src/bird.zig` | Placed birds that peck and take flight, and the flyover flock's pose |
| `src/rat.zig` | Rat foraging, flight from the hero, and the animated fur-covered model |
| `src/fish.zig` | Placed schools of small fish that dart about their spot in a pond |
| `src/weather.zig` | The showers cycle: falling rain, sunbeams and passing flocks. `surface.frag` draws the ripples and ground spatter |
| `src/paper.zig` | Paper-figure primitives and the uploadable figure mesh |
| `src/foe_layer.*`, `src/hero.vert`, `src/hero.frag`, `src/hero_material.glsl`, `src/shadow.*` | Foe layering, the model viewer's hero shaders, the material library shared by the hero and surface shaders, and shadow shaders |
| `src/capture.zig`, `src/render_target.zig` | Screen and sheet capture for `--shot`; depth render targets, shader-source helpers, uniform tables and float-texture uploads |

Contributor notes are in [AGENTS.md](AGENTS.md). The editor design is in [MAP_EDITOR.md](docs/MAP_EDITOR.md), and the water rules in [WATER.md](docs/WATER.md).

## Verify

Run `.\check.cmd` while editing and `.\test.cmd -Doptimize=ReleaseFast` for the full suite. Pass `-Dtest-filter` to run selected tests in Debug. The verification guide covers the combined build, CPU-only shader checks, panel previews, captures, and frame timing. [Verification](docs/VERIFY.md)
