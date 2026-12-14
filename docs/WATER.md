# Water

A pond connects across shared grid edges at one surface height. Each outer edge needs neighboring ground at or above the waterline. Corner contact keeps ponds separate, and a body that reaches the floor boundary drains. `Ground.buildSurface` enforces containment on load, including legacy maps. [Ground and drainage](../src/terrain.zig)

## Editing

In **Ground**, use **Water** or **Murkwater** to fill the connected basin to the first waterline above the ground you click. The fill stops at terrain that reaches that waterline. If the basin leaks at that level, the fill is refused. Click a pond with the other tool to change its type at the same level. Shift+click drains it. If a ground stroke, ramp edit or resize breaks the rim, `Editor.drainStranded` drains it in the same undo step.

Both tools sample ramp height at the cursor. Dry portions support walking and wet portions can take fish. **Ground → Water** has **Reflection**, **Transparency**, **Refraction**, **Ripple strength** and **Fade height**. Fade height limits how far above the waterline reflected scenery stays visible. Murkwater uses **Reflection** and **Fade height** and stays opaque and still, with muted reflections and occasional bubble rings. Changes use Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

## Rendering

Pond, bed, banks, foam and movement share a faceted shoreline. Diagonal facets meet across cells and fit the available corner widths. [Ground mesh](../src/ground_art.zig)

Draw ground, scenery and visible submerged fish before copying backdrop color and depth for visible clear water. Match `worldFromClip` to the active retro target and water projection. Reconstruct world positions to derive water thickness for tint, opacity and refraction. When shifted depth would duplicate a foreground hull or fish, or at the capture edge, use the original pixel. Fade floating hulls just below the waterline.

With reflections enabled, render one mirror per visible pond elevation with the main scene's meshes and floating motion. Clip below its plane and sample only at that elevation. Shift reflections sideways to keep the vertical waterline fixed. Sample mirror color and depth at the same position, taper the shift at shore and screen edges, and leave room for it when cropping. Mirror alpha flags floating props and depth drives fade above the waterline. Draw the hero and foes after water. Wave and rain ripple normals drive refraction, glints and grazing reflections. Ripples shape shore foam and ridges. Water waves drive caustics. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

Vary pond height and camera angle with a floating prop and submerged fish at the edge. Check that the mirrored waterline stays fixed and refraction keeps the fish submerged. [Shader checks](VERIFY.md#shader-checks)
