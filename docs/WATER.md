# Water

A pond connects across shared grid edges at one surface height. Each outer edge needs neighboring ground at or above the waterline. Corner contact keeps ponds separate, and a body that reaches the floor boundary drains. `Ground.buildSurface` enforces containment on load, including legacy maps. [Ground and drainage](../src/terrain.zig)

## Editing

In **Ground**, use **Water** or **Murkwater** to fill the connected basin to the first waterline above the ground you click. The fill stops at terrain that reaches that waterline. If the basin leaks at that level, the fill is refused. Click a pond with the other tool to change its type at the same level. Shift+click drains it. If a ground stroke, ramp edit or resize breaks the rim, `Editor.drainStranded` drains it in the same undo step.

Both tools sample ramp height at the cursor. Dry portions support walking and wet portions can take fish. Fish stay on one water level and cannot swim across a waterfall. **Ground → Water** tunes both kinds. **Fade height** limits how far above the waterline reflected scenery stays visible, and **Transparency** sets the opacity of a one-level clear pond. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

Use **Water shallows** or **Murkwater shallows** to brush shallow water onto level ground. A painted cell has a walkable bed a small step below its waterline and stays filled without a surrounding rim. Paint with either tool to change the kind, or Shift-drag to erase. The ground menu omits pond commands over painted shallows. Ramps take precedence where they cross painted cells. Deep water keeps its waterline below the rim, even beside shallows. Paint shallows up to a drop to make a waterfall. The flow takes the color of the upper shallows and ends at the lower waterline or ground. It leaves the basin level and the ground below unchanged. [Murkwater and poison](SYSTEMS.md#equipment-and-attributes)

## Rendering

Pond, bed, banks, foam and movement share a faceted shoreline. Diagonal facets meet across cells and fit the available corner widths. [Ground mesh](../src/ground_art.zig)

Draw flowing water on the exposed cliff face with the ground. Keep the submerged face as cliff and reserve mirror planes for horizontal sheets.

Draw ground, scenery and visible submerged fish before copying backdrop color and depth for either water kind. Match `worldFromClip` to the active retro target and water projection. Reconstruct world positions to derive water thickness for tint, opacity and refraction. The water tint becomes transparent at zero thickness, so shallows show their beds and meet banks and walls flush. When shifted depth would duplicate a foreground hull or fish, or at the capture edge, use the original pixel. Fade floating hulls just below the waterline.

With reflections enabled, render one mirror per visible pond elevation with the main scene's meshes and floating motion. Clip below its plane and sample only at that elevation. Shift reflections sideways to keep the vertical waterline fixed. Sample mirror color and depth at the same position, taper the shift at shore and screen edges, and leave room for it when cropping. Mirror alpha flags floating props and depth drives fade above the waterline. Draw the hero and foes after water.

Both kinds receive shore ridges, rain rings and wading rings. Rain, wading and popped bubbles share a ring shape. A wading ring keeps to the water sheet it started on. Wave and ring normals drive refraction, glints and grazing reflections, and the waves also drive caustics on submerged beds. Tune each kind in the water block of `surface.frag`. Murkwater gets its surface motion from the rings and bubbles. Keep it mostly opaque when deep and green through changes in light and weather. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

The shader scatters small bubbles across murkwater. The game spawns larger ones away from shore, which burst into a ring and a puff of gas. [Bubble spawning](../src/game.zig) · [Bubble effects](../src/fx.zig)

Vary pond height and camera angle with a floating prop and submerged fish at the edge. Check that the mirrored waterline stays fixed and refraction keeps the fish submerged. [Shader checks](VERIFY.md#shader-checks)
