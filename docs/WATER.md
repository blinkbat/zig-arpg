# Water

A pond has one level surface. Every edge-sharing neighbour must belong to the same pond or stand at or above its surface. Ponds that meet only at a corner drain independently. A pond touching the floor boundary drains. `Ground.build` applies this rule to loaded maps, including older saves with unsupported water.

## Editing

Click with **Water** to fill the basin to the highest whole level its rim holds. The tool refuses a basin that holds no water. Shift+click drains the connected pond. If a ground stroke, ramp move or floor resize opens the rim, `Editor.drainStranded` records the drainage in the same undo step. Undo restores both rim and water.

On a ramp, the shoreline can cross a single grid cell. The Water tool samples the height at the cursor. The exposed part can support a walker, and the submerged part can hold a fish placement.

## Rendering

The pond, basin floor, brown earth banks, shore foam and movement queries share a faceted shoreline. Adjacent diagonal facets meet across cells. At open corners and tight bends, grid position and available space set their proportions.

The renderer draws the ground and visible fish, then captures scene color and depth. At each water pixel the shader measures the water above the visible object, up to the depth of the bed. That thickness controls tint, opacity and how far refraction shifts the image. A fish near the surface shifts and fades less than the bed below it. If the shifted sample hits something in front of the surface, the shader uses the original sample.

The water casts no shadow. Long ripple trains travel below their deep-water speed. Their changing heights drive the glints, foam, shore ridges and caustics. A minimum reflectance keeps the sky visible from above, and the brightest glints bypass highlight compression.
