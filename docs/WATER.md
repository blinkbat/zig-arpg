# Water

A pond connects edge to edge at one height. Diagonal contact keeps ponds separate. A gap below the waterline or an edge at the floor boundary drains the entire pond. `Ground.buildSurface` enforces containment even on legacy loads. [Ground](../src/terrain.zig) · [Pond fill and drainage](../src/terrain_ponds.zig)

## Editing

In **Ground**, click with **Water**, **Murkwater** or **Lava** to fill a basin to the first waterline above the click. Leaky basins refuse the fill. Click a pond with another basin tool to change its kind without changing its level. Shift+click drains it. `Editor.drainStranded` includes drainage in the undo step for a stroke, ramp edit or resize that breaks the rim.

All three tools sample ramp height at the cursor. Dry portions support walking. Fish and floating props need clear water or murkwater. Fish stay on one water level and cannot swim across a waterfall. **Ground → Water** tunes clear water and murkwater across all maps. **Fade height** limits how far above the waterline reflected scenery stays visible, and **Transparency** controls how much of the bed shows through one level of clear water. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

Brush **Water shallows**, **Murkwater shallows** or **Lava shallows** onto level ground. Switch brushes to change kind or Shift-drag to erase. The walkable bed sits just below the waterline and needs no rim. Ramps take precedence. The ground menu hides pond commands here. Deep water still needs its own rim.

Paint to a drop for a waterfall. It takes the upper shallows’ color and stops at the lower waterline or ground without changing either. [Murkwater and poison](SYSTEMS.md#ailments)

## Lava

Deep lava blocks walking. Shallow lava drains health on contact and builds up Burning. Leaving stops contact damage. An active burn lasts until it wears off. Lava breaks swimming routes and charged lightning paths. Try the pool, fall and crossing in [Cinder Hollow](../worlds/test/test_lava_cave.world).

## Rendering

Pond, bed, banks, foam and movement share a faceted shoreline. Diagonal facets meet across cells and fit the available corner widths. [Ground mesh](../src/ground_art.zig)

Draw flowing water on the exposed cliff face with the ground. Keep the submerged face as cliff and reserve mirror planes for horizontal sheets.

1. Draw ground, scenery and visible submerged fish. Copy backdrop color and depth. Match `worldFromClip` to the retro target and water projection. Use reconstructed thickness for tint, opacity and refraction. Zero thickness clears the tint at banks and walls. Use the original pixel at capture edges or when refraction would duplicate a foreground hull or fish. Fade floating hulls just below the surface.
2. With reflections enabled, render one mirror per visible pond elevation using scene meshes and floating motion. Clip below the plane and sample only at its elevation. Shift color and depth together horizontally to anchor the waterline. Taper at shore and screen edges and allow for the shift when cropping. Alpha identifies floating props. Depth controls fade above water.
   In caverns, uncovered mirror pixels sample a low-detail stone tone at ceiling height. Water still catches lantern and crystal light.
3. Draw the hero and foes after water.

Lava uses the same surface and spill geometry. Slow-moving seams break through a dark crust, with a cooler rim and more exposed melt in the shallows. The surface stays opaque and skips water reflections, refraction, foam and rings. Visibility still controls how much warmth shows through the fog. When only lava is visible, skip the backdrop copy and draw all lava heights together. In mixed views, only heights with visible clear water or murkwater need mirrors.

Clear water and murkwater receive shore ridges, rain rings and wading rings. Rain, wading and popped bubbles share a ring shape. A wading ring keeps to the water sheet it started on. Wave and ring normals drive refraction, glints and grazing reflections, and the waves also drive caustics on submerged beds. Tune each kind in the water block of `surface.frag`. Murkwater gets its surface motion from the rings and bubbles. Keep it mostly opaque when deep and green through changes in light and weather. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

The shader scatters small bubbles across murkwater. The game spawns larger ones away from shore, which burst into a ring and a puff of gas. [Bubble spawning](../src/game_surroundings.zig) · [Bubble effects](../src/fx.zig)

Vary pond height and camera angle with a floating prop and submerged fish at the edge. Check that the mirrored waterline stays fixed and refraction keeps the fish submerged. [Shader checks](VERIFY.md#shader-checks)
