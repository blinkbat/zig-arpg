# Foes

## Adding a foe

1. Add placeable kinds to `world.Kind` and their spawn variants to `arena.FoeKind`. `arena.foeKind` maps world kinds to spawns with a matching tag. Add a `game.FoeFamily` only for a separate model. `FoeFamily.of` maps multiple kinds to one family, as it does for slime variants.
2. Define simulation in `game.tuning`. Put reach, tell and contact in the blow definitions, and keep a family's named blows and moves together. `game.slotsFor` must reserve space for every split descendant.
3. Register the kind in the editor's **Units** palette and frame it in `hero_view.zig`. Register a `wardrobe.Model` and its parts to expose its Look controls. A shared pose may still have separate materials, as with the Regal Slime.
4. Define the model's `Pose`, `bounds` and `dress` in its own file. Register the pose in `art.FoePose` and select it in `art.Actors.prepare`. Set health-bar and lock-on heights in the model and expose them through `Foe.marks`. Picking and projectile contact derive height bounds from the same marks.
5. Wire death and any fast swing into the shared paths below. Add model tests, a capture for new visuals, a benchmark scenario for significant draw costs, and the player-facing encounter entry. [Foe kinds and spawns](../src/arena.zig) · [Simulation](../src/game.zig) · [Encounter table](../README.md#combat-and-exploration)

## Shape and combat

Use broad, flat paper facets. Derive variation from `Fitting` or `Foe.fate` so it stays stable across frames. Keep `dress` local to the provided meshes so workers can pose foes concurrently. Use `art.Actors.look` for hit flash and tell flags, and pass them through the drawing interface. Test that pose bounds enclose the mesh and that each pose respects its intended ground contact.

Match the tell, pose and collision. Share posed contact geometry with simulation when it determines a hit, as `Foe.spitterPose` does for the spine muzzle. Assert the striking point reaches the hit zone, as the golem tests do for its slam and sweep. Use the foe's configured `fluid` for impact particles and stains.

Every fast swing uses `art.appendTrail`. Add the matching family tag to `game.SwipeFamily`, define its fast phase in `art.foeSwing` and sample its striking edge in `art.foeEdges`. Check the trail follows the edge and fades at both ends. [Actor poses and effects](../src/art.zig)

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Use the current pose where needed to keep the transition continuous. Fade the marks, let idle movement settle, and use `corpseHold` and `corpseShown` for families that leave a body. The bloat ruptures into gas. Check ground contact, bounds and settling across multiple fates.

Slimes blubber and spit goo at full corpse opacity, then sink to the ground as they fade. Goo already in flight follows its own lifetime. Ground splashes leave irregular stains. The Spine Spitter leaves a narrow, fading streak along its crawl.

The Twinned Centipede's leading head traces alternating elliptical arcs, and the body follows joint by joint. It can switch which end leads when blocked or when its other head has a clear bite. A lunge commits along the current heading. Both pincer trails and contact follow the posed jaws. Place it from **Units** or load `test_twinned_centipede` to try the encounter.

Combine `corpseShown` with sight opacity for the body, swipe and shadow. Cull them at zero opacity and use the faded-foe layers for partly visible bodies. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range and fade with distance. Solid cover hides the glow. Check intermediate opacity during arrival and departure, including effects such as the Regal Slime's healing pulse. [Foe rendering](../src/lighting.zig) · [Verification](VERIFY.md)
