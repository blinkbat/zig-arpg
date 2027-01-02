# Water

[Ground](../src/terrain.zig) · [Pond fill and drainage](../src/terrain_ponds.zig) · [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

## Rules

### Containment

- A pond connects edge to edge at one height. Diagonal contact keeps ponds separate.
- A level rim holds deep water where lower water sits against it, at or below the upper bed, and the pond pours over as a waterfall.
- Any other gap below the waterline, or an edge at the floor boundary, drains the entire pond. Draining a lower pond drains those above it.
- `Ground.buildSurface` enforces containment even on legacy loads. [`drainStranded`](../src/editor_transactions.zig) includes drainage in the undo step for a stroke, ramp edit or resize that breaks the rim.
- Shallows need no rim. Their walkable bed sits just below the waterline, on level ground. Ramps take precedence. If the eraser removes shallows that catch a waterfall, undo restores both the shallows and the pond above.
- Fish, jellyfish and floating props need any liquid except lava. Jellyfish also need depth. Both swimmers stay on one water level and cannot cross a waterfall.

### Drawing

- Preserve the [pass order](#rendering). Draw the hero and foes after water.
- Draw flowing water on the exposed cliff face with the ground. Keep the submerged face as cliff and reserve mirror planes for horizontal sheets.
- Pond, bed, banks, foam and movement share one faceted shoreline. Diagonal facets meet across cells and fit the corner widths.
- By default, murkwater and soup are mostly opaque when deep. Their shallows are clearer and show the bed (`shallowBody`). `keepHue` holds each to its own color, dyed or not, through changes in light and weather.
- Lava is opaque by default and skips water reflections, refraction, foam and rings.
- Tune each kind in the water block of `surface.frag`. Body colors and depth constants come from [`liquids.zig`](../src/liquids.zig). Splashes, gas and bubbles take the dye of the pool they left. Clear foam and spray stay white.
- To check a change, vary pond height and camera angle with a floating prop and submerged fish at the edge. The mirrored waterline must stay fixed and refraction must keep the fish submerged. [Shader checks](VERIFY.md#shader-checks)

## Editing

- **Fill.** In **Ground**, click with **Water**, **Murkwater**, **Fungal soup** or **Lava** to fill a basin to the first waterline above the click. Leaky basins refuse. Click a pond with another kind to convert it at the same level. Shift+click drains it.
- **Shallows.** Brush **Water shallows**, **Murkwater shallows**, **Fungal soup shallows** or **Lava shallows** onto level ground. Shift-drag erases. The ground menu hides pond commands here.
- **Deep waterfall.** Fill the lowest basin first, then click each dry terrace above it. To cover both with one pond, drain the lower water and fill again from the terrace. Any liquid can pour into any other.
- **Thin spill.** Paint shallows to a drop. It takes the upper color and stops at the lower waterline or ground without changing either.
- **Tuning.** Each liquid and each shallows brush in **Ground** has its own **Opacity**, **Brightness**, **Saturation**, **Hue**, **Red**, **Green** and **Blue**, shared by all maps. Spills take the shallows settings and waterfalls the deep ones, though waterfalls stay opaque. The swatch shows the resulting color, and **Reset color & opacity** restores the original. **Water** also tunes reflections, refraction and ripples for clear water, murkwater and soup. **Fade height** limits how far above the waterline reflected scenery shows. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)
- The tools sample ramp height at the cursor. Dry portions support walking.

## Liquids

Murkwater builds [poison](SYSTEMS.md#ailments) in the shallows. Deep liquid of any kind blocks walking.

### Lava

Shallow lava drains health on contact and builds Burning. Leaving stops contact damage, but an active burn runs out on its own. Lava breaks swimming routes. Slow seams break through a dark crust, with a cooler rim and more exposed melt in the shallows. Visibility still controls how much warmth shows through fog. [Cinder Hollow](../worlds/test/test_lava_cave.world)

### Fungal soup

A thick, tawny orange broth made to sit quietly against fungal dirt. Wading does no harm. Cream folds slowly through it, golden fat drifts on top and a paler skin gathers along the shore. The bed shows through the shallows. It bubbles like murkwater, with paler gas.

## Rendering

1. Draw ground, scenery and visible submerged fish and jellyfish. Copy backdrop color and depth. Match `worldFromClip` to the retro target and water projection. Use reconstructed thickness for tint, opacity and refraction. Zero thickness clears the tint at banks and walls. Use the original pixel at capture edges or when refraction would duplicate a foreground hull or fish. Fade floating hulls just below the surface.
2. With reflections enabled, render one mirror per visible pond elevation using scene meshes and floating motion. Clip below the plane and sample only at its elevation. Shift color and depth together horizontally to anchor the waterline. Taper at shore and screen edges and allow for the shift when cropping. Alpha identifies floating props. Depth controls fade above water. In caverns, uncovered mirror pixels sample a low-detail stone tone at ceiling height, and water still catches lantern and crystal light.
3. Draw the hero and foes.

**Lava** uses the same surface and spill geometry. When only lava is visible, draw all lava heights together and copy the backdrop only if an **Opacity** below 100% lets the bed show. In mixed views, only heights with another visible liquid need mirrors.

**Falls.** Deep water leaves its lip as a separate mesh that arcs clear of the cliff, miters around corners and closes against the banks. `Vertex.anchor` carries the lip and receiving waterline to the shader. Murkwater, soup and lava fall slower. Splashes and mist rise near the hero, or cinders for lava. Compare the `torrent-*.png` captures. [Fall mesh](../src/waterfall.zig) · [Splashes](../src/game_surroundings.zig)

**Rings and waves.** Every liquid except lava receives shore ridges, rain rings and wading rings. Rain, wading and popped bubbles share a ring shape. A wading ring keeps to the sheet it started on. Wave and ring normals drive refraction, glints and grazing reflections, and waves drive caustics on submerged beds. Murkwater and soup move only through rings and bubbles.

**Bubbles.** The shader scatters small ones across murkwater and soup. The game [spawns](../src/game_surroundings.zig) larger ones away from shore that burst into a ring and a [puff of gas](../src/fx.zig).

**Chunks.** The sheet follows the [ground grid and chunk loading rules](MAP_EDITOR.md#live-edits-and-baking). Take heights, kinds and shore values from the world, never from the chunk, so a pond matches across an edge. An edit rebuilds only the chunks whose water it changes. [Water sheet](../src/water_art.zig)

[Fall and spill faces](../src/ground_art.zig)
