# Water

A pond connects across shared grid edges at one surface height. Each outer edge needs neighboring ground at or above the waterline. Corner contact keeps ponds separate, and a body that reaches the floor boundary drains. `Ground.buildSurface` enforces containment on load, including legacy maps. [Ground and drainage](../src/terrain.zig)

## Editing

In **Ground**, use **Water** or **Murkwater** to fill the connected basin to the first waterline above the ground you click. The fill stops at terrain that reaches that waterline. If the basin leaks at that level, the fill is refused. Click a pond with the other tool to change its type at the same level. Shift+click drains it. If a ground stroke, ramp edit or resize breaks the rim, `Editor.drainStranded` drains it in the same undo step.

Both tools sample ramp height at the cursor. Dry portions support walking and wet portions can take fish. **Ground → Water** has **Reflection**, **Transparency**, **Refraction**, **Ripple strength** and **Fade height**. Reflection and refraction apply to both kinds. Fade height limits how far above the waterline reflected scenery stays visible. **Transparency** sets the opacity of a one-level clear pond. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

Use **Water shallows** or **Murkwater shallows** to brush shallow water onto level ground. A painted cell has a walkable bed a small step below its waterline and stays filled without a surrounding rim. Paint with either tool to change the kind, or Shift-drag to erase. Ramps take precedence where they cross painted cells. The bed's lip takes the ground cover. Wading kicks up a low spray around each planted foot and leaves widening ripples with bright, uneven crests. The ripples stop at the water's edge. Standing in murkwater builds up poison.

## Rendering

Pond, bed, banks, foam and movement share a faceted shoreline. Diagonal facets meet across cells and fit the available corner widths. [Ground mesh](../src/ground_art.zig)

Draw ground, scenery and visible submerged fish before copying backdrop color and depth for either water kind. Match `worldFromClip` to the active retro target and water projection. Reconstruct world positions to derive water thickness for tint, opacity and refraction. The water tint becomes transparent at zero thickness, so shallows show their beds and meet banks and walls flush. When shifted depth would duplicate a foreground hull or fish, or at the capture edge, use the original pixel. Fade floating hulls just below the waterline.

With reflections enabled, render one mirror per visible pond elevation with the main scene's meshes and floating motion. Clip below its plane and sample only at that elevation. Shift reflections sideways to keep the vertical waterline fixed. Sample mirror color and depth at the same position, taper the shift at shore and screen edges, and leave room for it when cropping. Mirror alpha flags floating props and depth drives fade above the waterline. Draw the hero and foes after water.

Both kinds receive shore ridges, rain rings and wading rings. Rain, wading and popped bubbles share a ring shape. A wading ring keeps to the water sheet it started on. Wave and ring normals drive refraction, glints and grazing reflections. The wave model also drives caustics on submerged beds. The water tuning block in `surface.frag` sets how quickly each kind clears in thin water, how much opacity it retains by the shore, its wave strength and its reflection strength. Murkwater gets its surface motion from the rings and bubbles. Deep murkwater is mostly opaque, and drifting patches darken it and mute its reflections. The murkwater tint stays green through changes in light and weather. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

Small bubbles vary procedurally across murkwater. Larger bubbles swell into translucent domes away from shore, then burst into a ring and a puff of scum-green gas. The gas wafts upward and spreads before fading. [Bubble spawning](../src/game.zig) · [Bubble effects](../src/fx.zig)

Vary pond height and camera angle with a floating prop and submerged fish at the edge. Check that the mirrored waterline stays fixed and refraction keeps the fish submerged. [Shader checks](VERIFY.md#shader-checks)
