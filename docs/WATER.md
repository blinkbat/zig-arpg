# Water

A pond connects edge to edge at one height. Diagonal contact keeps ponds separate. A level rim holds deep water where lower water sits against it, at or below the upper bed, and the pond pours over as a waterfall. Any other gap below the waterline or an edge at the floor boundary drains the entire pond. Draining the lower pond drains those above it too. `Ground.buildSurface` enforces containment even on legacy loads. [Ground](../src/terrain.zig) · [Pond fill and drainage](../src/terrain_ponds.zig)

## Editing

In **Ground**, click with **Water**, **Murkwater**, **Fungal soup** or **Lava** to fill a basin to the first waterline above the click. Leaky basins refuse the fill. Click a pond with another basin tool to change its kind without changing its level. Shift+click drains it. `Editor.drainStranded` includes drainage in the undo step for a stroke, ramp edit or resize that breaks the rim.

The tools sample ramp height at the cursor. Dry portions support walking. Fish and floating props need any liquid except lava. Fish stay on one water level and cannot swim across a waterfall. **Ground → Water** tunes clear water, murkwater and fungal soup across all maps. **Fade height** limits how far above the waterline reflected scenery stays visible, and **Transparency** controls how much of the bed shows through one level of clear water. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

Brush **Water shallows**, **Murkwater shallows**, **Fungal soup shallows** or **Lava shallows** onto level ground. Switch brushes to change kind or Shift-drag to erase. The walkable bed sits just below the waterline and needs no rim. Ramps take precedence. The ground menu hides pond commands here. Deep water still needs its own rim.

For a deep waterfall, fill the lowest basin first, then click each dry terrace above it. The terrace fills as its own pond and pours into the water below. To cover both with one pond, drain the lower water and fill again from the terrace. Any liquid can pour into any other.

Paint shallows to a drop for a thin spill. It takes the upper shallows’ color and stops at the lower waterline or ground without changing either. [Murkwater and poison](SYSTEMS.md#ailments)

## Lava

Deep lava blocks walking. Shallow lava drains health on contact and builds up Burning. Leaving stops contact damage. An active burn lasts until it wears off. Lava breaks swimming routes and charged lightning paths. Try the pool, fall and crossing in [Cinder Hollow](../worlds/test/test_lava_cave.world).

## Fungal soup

A thick, tawny orange broth made to sit quietly against fungal dirt. Deep soup blocks walking like other deep water. Wading in the shallows does no harm. Cream folds slowly through the broth, drops of golden fat drift on top and a paler skin gathers along the shore. The bed shows through the shallows. It bubbles like murkwater, with paler gas.

## Rendering

Pond, bed, banks, foam and movement share a faceted shoreline. Diagonal facets meet across cells and fit the available corner widths. [Ground mesh](../src/ground_art.zig)

Draw flowing water on the exposed cliff face with the ground. Keep the submerged face as cliff and reserve mirror planes for horizontal sheets.

Deep water leaves its lip as a separate mesh that arcs clear of the cliff, miters around corners and closes against the banks. `Vertex.anchor` carries the lip and receiving waterline to the shader. Strands stretch as they fall, foam builds toward the foot, and the sheets above and below race toward the lip and churn outward. Murkwater, soup and lava fall slower. Splashes and mist rise near the hero, or cinders for lava. Compare the `torrent-*.png` captures. [Fall mesh](../src/waterfall.zig) · [Splashes](../src/game_surroundings.zig)

1. Draw ground, scenery and visible submerged fish. Copy backdrop color and depth. Match `worldFromClip` to the retro target and water projection. Use reconstructed thickness for tint, opacity and refraction. Zero thickness clears the tint at banks and walls. Use the original pixel at capture edges or when refraction would duplicate a foreground hull or fish. Fade floating hulls just below the surface.
2. With reflections enabled, render one mirror per visible pond elevation using scene meshes and floating motion. Clip below the plane and sample only at its elevation. Shift color and depth together horizontally to anchor the waterline. Taper at shore and screen edges and allow for the shift when cropping. Alpha identifies floating props. Depth controls fade above water.
   In caverns, uncovered mirror pixels sample a low-detail stone tone at ceiling height. Water still catches lantern and crystal light.
3. Draw the hero and foes after water.

Lava uses the same surface and spill geometry. Slow-moving seams break through a dark crust, with a cooler rim and more exposed melt in the shallows. The surface stays opaque and skips water reflections, refraction, foam and rings. Visibility still controls how much warmth shows through the fog. When only lava is visible, skip the backdrop copy and draw all lava heights together. In mixed views, only heights with a visible liquid other than lava need mirrors.

Every liquid except lava receives shore ridges, rain rings and wading rings. Rain, wading and popped bubbles share a ring shape. A wading ring keeps to the water sheet it started on. Wave and ring normals drive refraction, glints and grazing reflections, and the waves also drive caustics on submerged beds. Tune each kind in the water block of `surface.frag`. Murkwater and fungal soup get their surface motion from the rings and bubbles. Keep both mostly opaque when deep. `keepHue` holds murkwater green and soup orange through changes in light and weather. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

The shader scatters small bubbles across murkwater and fungal soup. The game spawns larger ones away from shore, which burst into a ring and a puff of gas. [Bubble spawning](../src/game_surroundings.zig) · [Bubble effects](../src/fx.zig)

Vary pond height and camera angle with a floating prop and submerged fish at the edge. Check that the mirrored waterline stays fixed and refraction keeps the fish submerged. [Shader checks](VERIFY.md#shader-checks)
