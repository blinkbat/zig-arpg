# Water

A pond has a level surface. Along each shared grid edge, the neighboring cell must join the same body at the same surface height or hold it with ground at or above the waterline. Corner contact alone keeps ponds independent. A body reaching the floor boundary drains. `Ground.buildSurface` enforces containment on load, including legacy maps. [Ground and drainage](../src/terrain.zig)

## Editing

In **Ground**, select **Water** or **Murkwater** and click to fill a basin to the highest discrete level it can hold. Click an existing pond with the other tool to change its type at the same level. Shift+click drains the selected pond. A ground stroke, ramp change or floor resize that breaks the rim drains the pond through `Editor.drainStranded` in the same undo step.

Both tools sample ramp height at the cursor. Dry portions can support walking and wet portions can take fish placements. In **Ground → Water**, adjust **Reflection**, **Transparency**, **Refraction**, **Ripple strength** and **Fade height** for clear ponds. Fade height sets how far above the waterline reflected scenery remains visible. Murkwater is opaque and still, with muted reflections and occasional bubbles that pop into fading rings. **Reflection** and **Fade height** also apply to murkwater. These changes share Look undo and save in `looks.json`. [Look storage](MAP_EDITOR.md#saving-and-loading)

## Rendering

The pond, bed, earth banks, foam and movement use the same faceted shoreline. Adjacent diagonal facets meet across cells, with corner widths constrained by the available space. [Ground mesh](../src/ground_art.zig)

Draw the ground, scenery and visible submerged fish before copying color and depth to the backdrop. Keep `worldFromClip` synchronized with the projection used by the active retro target and the water draw. The shader reconstructs world positions to compute thickness above the seen surface and uses that thickness for tint, opacity and refracted displacement. A depth check rejects shifted samples that would duplicate foreground hulls or fish. At rejected samples and capture edges, use the original pixel. Floating hulls fade just below their waterline.

Render a mirror for each visible pond elevation, clip below its plane and sample it only for water at that elevation. Use the main scene's placement meshes and floating motion. Broad waves shift the reflected image slightly sideways, preserving its vertical alignment with the waterline. Sample mirror color and depth at the same position, taper the shift at the shore and screen edges, and allow for it when cropping the mirror. Mirror alpha distinguishes floating props and mirror depth drives reflection fade above the waterline. Draw the hero and foes after the water pass. Wave and rain ripple normals drive refraction, glints and grazing reflections. The same ripple trains shape shore foam, ridges and caustics. [Water passes](../src/lighting.zig) · [Surface shader](../src/surface.frag)

Check a floating prop and submerged fish at a pond edge, varying the pond height and camera angle. Assert the mirrored waterline stays fixed and check that refraction keeps the fish on the submerged side. [Shader checks](VERIFY.md#shader-checks)
