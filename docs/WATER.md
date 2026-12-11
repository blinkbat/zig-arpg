# Water

A pond has one level surface. Every edge-sharing neighbour must belong to the same pond or stand at or above its surface. Ponds that meet only at a corner drain independently. A pond touching the floor boundary drains. `Ground.buildSurface` applies this rule to loaded maps, including older saves with unsupported water.

## Editing

Click with **Water** to fill the basin to the highest whole level its rim holds. The tool refuses a basin that holds no water. Shift+click drains the connected pond. If a ground stroke, ramp move or floor resize opens the rim, `Editor.drainStranded` records the drainage in the same undo step. Undo restores both rim and water.

On a ramp, the shoreline can cross a single grid cell. The Water tool samples the height at the cursor. The exposed part can support a walker, and the submerged part can hold a fish placement.

Select **Ground → Water** to adjust the appearance of all ponds in the Object tab. Reflection, Transparency, Refraction, Ripple strength, and Fade height preview live. Fade height is the vertical distance from the waterline where reflected scenery finishes fading. Appearance edits share the Look undo history and save in `looks.json`.

## Rendering

The pond, basin floor, brown earth banks, shore foam and movement queries share a faceted shoreline. Adjacent diagonal facets meet across cells. At open corners and tight bends, grid position and available space set their proportions.

The renderer captures color and depth after drawing the ground, scenery, and visible submerged fish. It passes the inverse of the active view-projection matrix so the water shader can compare captured points to the pond's world-space height. Keep that inverse in sync with the projection used by the retro render target and by the water draw. [Capture and draw order](../src/lighting.zig)

For refraction, the shader measures the water above the visible object, up to the bed depth. That thickness controls tint, opacity and image shift. The shader checks the depth at the shifted pixel against the bend that would reach it. This prevents a deep bed sample from dragging a shallow hull or fish into a displaced copy. The original pixel supplies the fallback at disocclusions and capture edges. Floating hulls fade just below the waterline, where their submerged silhouettes would overlap their reflections.

For each visible water elevation, the renderer flips the scene about that pond plane and clips geometry below it. Only water at the matching elevation samples that mirror. The reflected scene uses the same placement meshes and floating motion as the main view. The mirror texture marks floating props in its alpha channel so their reflections can read at the gameplay camera angle. The mirror depth gives the source height above the waterline. Reflections fade from the waterline toward the tops of tall objects. The hero and foes draw after the water pass. Glints and sky color follow the ripple normals, and the surface reflects more strongly at grazing angles. The ripple trains also drive foam, shore ridges and caustics. [Mirror pass](../src/lighting.zig) · [Surface shader](../src/surface.frag)

Test reflections with a floating prop at a pond edge and a fish below the same surface. Vary the pond elevation and camera angle, and check that the mirrored image stays on the water side of the prop's waterline. [Shader checks](VERIFY.md#shader-checks)
