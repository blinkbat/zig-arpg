# Creature models and animation

**Give the player something distinctive to follow.** The [Great Twinned Toad’s](GREAT_TWINNED_TOAD.md) feet show his weight, his eyes tell you when the heads agree and his breathing gives away exhaustion.

[What makes the fight work](BOSSES.md#what-the-toad-teaches) · [Register a foe](FOES.md#adding-a-foe) · [Rig and mesh](../src/great_twinned_toad.zig)

## Watch the feet first

![A bound at play zoom, read across each row. The broad pale feet narrow and sweep behind the hips, then the hands reach out and take the weight.](../concept-art/great-twinned-toad-bound.png)

Cover the faces. In frame one, two fans of toes sit between thinner hands. In three, the knees trail the hips and the fans almost disappear. In five, the hands reach nearest the hero. The outline tells the order even when the body hides a joint. In [profile](TOAD_MOTION.md#one-leap-in-six-frames), the heels are still high when the hands land.

Mark the first support to lift, where the weight goes and what catches it. Exaggerate changes visible from the play camera. The Toad keeps his legs bent at full push to give his belly weight.

Draw rest, full reach and the catch from both sides. The Toad's ridges join his heads from behind. The [Centipede](../src/twinned_centipede.zig) draws both ends in and arches before a charge. A [Larva](../src/larva.zig) needs only a seam opening between wing cases. Scale detail to screen space while preserving the change of shape.

## Give the face a history

![Uneven lids over copper irises, a slack plum mouth on each head and small clusters of warts against broad planes of teal and cream.](../concept-art/great-twinned-toad-face.png)

The [sketch](../concept-art/great-twinned-toad.png) sets the higher head farther back. The lower one looks out through one large eye. Uneven lids, bruised folds and sagging lips make him look ill even when still. Each head gulps and blinks in its own time. The synchronized double blink warns of a lash because we've seen them disagree.

- **Join the masses.** Follow the pale lower jaws into the belly. In `skinOf`, successive rings widen, shift and sag. The mouth opens by moving the lower rings and recessing the throat. In `leg`, thick muscle tapers through the heel into a thin, pleated fan. Place cross sections where the form changes direction, thickness or material.
- **Spend contrast where we look.** Warm eyes sit inside cool skin. Deep plum separates the lips and cuts the pupils. The broad belly stays quiet enough to show compression. Group small irregularities near a fold or joint, vary their size with a stable seed and leave stretches of skin bare. Check that an eye still reads when its reflection moves away.
- **Give small details a parent.** The little arm branches from the moving upper arm. The drool starts inside the moving mouth, crosses the lip and swings most at the tip. Try the widest gape and the lowest crouch. A floating root breaks the illusion sooner than a missing detail.

## Rig the effort

For bipedal fighters, follow [Humanoid locomotion and weapon use](HUMANOIDS.md). Check foot plants and weapon reach through a full cycle before adding secondary movement.

Follow one movement through [`Foe.toadPose`](../src/foe.zig), [`Action` and `Pose`](../src/great_twinned_toad.zig), then `dress`. Decide which parts inherit each movement.

1. **Place the body.** `Pose.rootFrame` sets position, facing and scale. Pivot the backward fall around the belly to stay over collision. `Action.spine` squashes, widens, pitches and twists. Heads inherit that frame and add tilt and opposing nods.
2. **Hold the supports.** Shoulders and hips follow the spine. `Arm.pose` and `HindLeg.pose` use the root frame so the chest can surge past planted feet. Rotate the hand at the wrist and toes and webbing at the ankle. Check pad direction as well as joint position.
3. **Overlap the effort.** `Action.hop` and `Action.attack` overlap push, kick, fold, reach and plant. Hands reach while heels still move forward. Vary timing and travel together or a faster hop will retain a slam's reach and recoil.
4. **Finish the action.** Tongues thin on extension and bunch on return. After blowing flies, the Toad slumps and takes two breaths. Choose what keeps moving and whether it can still hurt.

Layer reactions selectively. A blow usually compresses the Toad and he springs back without sliding away. During the lash windup, `Foe.toadPose` skips that extra squash and nod so a hit can't drag the mouths off the strike path.

### Which code to reuse

| Need | Start here | Keep specific to the creature |
| --- | --- | --- |
| A local frame for a head, hand or attachment | [`paper.Frame.nested`](../src/paper.zig) composes the origin and axes. Use `point` for a position and `vector` for a displacement. | Decide where the pivot belongs. The [hero's lamp](../src/hero.zig) swings from its hook independently of the sword hand. |
| Tapered, faceted flesh or shell | [`Figure`, `framed`, `Slice`, `loft` and `blob`](../src/creature_figure.zig) already serve the Lantern, Toad, Larva, Fire Imp, Sporeling and Skeleton Warrior. | Choose the section path, widths, shade and wear. Keep lip sag, web pleats and the Larva's wing opening with their models. |
| A planted limb | Use [`paper.twoBone`](../src/paper.zig) for fixed lengths with a reachable target and a bend direction away from the limb axis. See the [Golem](../src/golem.zig) and hero. | Author the Toad's knee, heel and web arcs separately. Even a [Rat](../src/rat.zig) can show weight by shifting the high point of its back over the planted foot. |
| A strike, trail or effect | Read `Pose.tongue`, `slapEdge`, `thrashingSide` or `mouthPoint` from the pose. Compare [contact](../src/toad_ai.zig) with [trails and flies](../src/effects_art.zig). | Sweep the fast edge between ticks. A trail follows the tongue tip, contact includes the shaft, and the fly stream shares width and density with damage. Decide how many hits the whole movement earns. |

Check walking footprint, hit zones and drawing separately. The Toad’s melee target extends beyond his footprint. Combat follows the bed in shallows. `Pose.onGround` seats the drawing at the surface and `fitPoint` adapts it to banks. Check fitted effects and trails against the mesh. Use `Action.still` for editor poses and live actions for hand, thrashing side and mouth queries.

## Triangle counts by size

Keep foes of similar size at comparable triangle counts. Before building or revising a foe, compare its body at play zoom with existing foes from several directions. Pick the closest matches by how much of the screen they occupy. A long weapon or a wide stance can stretch the bounds of a small body. Count the weapon in the total.

| Reference pose | Mesh height in world units | Triangles |
| --- | ---: | ---: |
| Spine Spitter | 1.14 | 608 |
| Sporeling | 1.03 | 808 |
| Pib | 1.40 | 782 |
| Mold Slime | 0.60 | 790 |
| Fire Imp | 1.84 | 854 |
| Larva | 0.57 | 876 |
| Regal Slime | 1.43 | 892 |
| Fungal Brawler, chanterelle head | 2.62 | 996 |
| Mud Golem | 3.24 | 996 |
| [Skeleton Warrior](../src/skeleton_warrior.zig) | 2.22 | 1,023 |
| Mimic, awake | 1.97 | 829 |
| Twinned Centipede, surfaced | 0.54 | 1,328 |
| Caustic Bloat | 1.49 | 1,638 |
| Murkwater Corruptor | 3.44 | 2,033 |
| Fungal Warden | 9.65 | 3,704 |
| Mother Lantern | 7.80 | 6,546 |
| Great Twinned Toad | 2.65 | 10,562 |

Use several peers to set a target. Height alone misses the breadth of the Toad and the low, wide Slime. If a model costs substantially more than its peers, simplify hidden ends, repeated small parts and subdivisions inside flat faces first. Check the silhouette, face and pose again at play zoom. Keep extra triangles only where the difference shows and record the comparison when reviewing the model.

The awake Mimic is close to the Fire Imp in size and triangle count. Its rear tendrils use triangular sections along the full bend. The default seed gives it three rear tendrils. With four it reaches 892 triangles, including the chest and both striking arms.

The Skeleton Warrior’s skull stands about 20% above the idle hero’s hat. The axe rises slightly higher. Its open rib cage, separate jaw, axe and shield bring the total close to the Mud Golem’s. Its mesh test checks the complete figure against a budget of 1,024 triangles.

Cut scars and cracks into the surrounding facets. On the warrior’s skull, the dark triangles share the brow and crown edges with the bone. Layering nearly coplanar faces over the skull caused the crack to flicker as the head turned.

To reproduce these CPU measurements, start with the [mesh cache test](../src/art.zig). Spawn each placeable foe at the origin with code defaults, call `initMotion` and put the Centipede on the surface. Set the Mimic to `chase` so the count includes its tentacles. The disguised chest alone measures 0.68 units and 56 triangles.

At time zero, take each pose from `Actors.init` and call [`FoePose.dress`](../src/figure_pose.zig) with both flags off. Divide the combined body and membrane vertex count by three. Measure height from the lowest to the highest vertex across both meshes. Check the most detailed pose too if the mesh changes during a move. [Measure frame cost separately](VERIFY.md#game-captures-and-timing).

### Travelers and camp

NPCs, pack animals and camp props follow the same rule. Each has a limit in `triangleLimit` in [camp.zig](../src/camp.zig), set from the foes closest to it in size. The mesh test steps through the generator choices to find the most detailed build of each model and fails when it goes over.

| Model | Mesh height in world units | Triangles | Limit |
| --- | ---: | ---: | ---: |
| Luido, with his stump | 1.50 | 780 | 800 |
| Wunda | 2.24 | 794 | 800 |
| Wolf, with harness | 1.71 | 845 | 900 |
| Wagon, loaded | 2.22 | 1,024 | 1,024 |
| Tent | 1.96 | 350 | 360 |
| Campfire, with pot | 1.46 | 275 | 280 |
| Goods table, stocked | 1.03 | 283 | 320 |
| Weapon rack, full | 1.71 | 271 | 320 |
| Lantern post | 1.79 | 198 | 200 |
| Sack | 0.60 | 192 | 200 |
| Log seat | 0.47 | 85 | 96 |
| Bedroll | 0.24 | 72 | 96 |

Luido, Wunda and the wolf are live models in [camper.zig](../src/camper.zig), posed each frame while they are near the view. Their faces keep the same count, order and materials in every posture, so the mesh keeps its texture coordinates. Hide a face by moving it, never by leaving it out.

The wolf's rests follow dog anatomy. Weight leaves a paw before the paw steps. Sitting keeps the forelegs straight and drops the rump onto the hocks. Lying puts the breastbone down between the forelegs, and getting up lifts the hindquarters first. Breathing slows as it sleeps. Timings and joint positions are in [wolf.zig](../src/wolf.zig).

Give a new model a limit before building it. Spend the triangles on the face, hat and hands. Leave out ends and undersides that nothing can see.

Give metal its own part and list it in `polished` in [wardrobe.zig](../src/wardrobe.zig). High **Metalness** and **Shininess** mirror the sky and catch the light, using the same reflection as the hero’s sword. Bevel broad metal so its facets catch the light one at a time.

## Spend detail where it moves

The resting Toad’s heads account for **6,356 of 10,562 triangles**. Count vertices around each `head` call to isolate their cost. For a small foe try uneven lids, face direction or a rhythm change first.

Keep gameplay motion in the rig. The [idle shader](../src/toad_motion.glsl) can breathe, blink and swing a drop while [`Figures.Built.update`](../src/art.zig) reuses a mesh whose pose and flags are unchanged. Putting a clock in that pose would force a rebuild and upload each time it ticks. The [figure upload test](../src/art.zig) checks reuse and retries on the CPU.

In [Frame watch](VERIFY.md#frame-watch), compare a settled idle with a lash in the [one-foe clearing](../worlds/test/test_great_twinned_toad.world). Use midday because the [sleep pose](../src/art.zig) changes around dawn and dusk. `foe_meshes` counts rebuilt foe slots across the frame. A logged frame omits the field at zero.

When extending [motion tags](GREAT_TWINNED_TOAD.md#code), check shader ranges as well as parity, preview scale and rotation, `travel` for bounds and `downward` for clearance. The shadow uses the shape before these small offsets.

Mother Lantern's spit and mouth light use the same fitted mouth point as the model. [The release test](../src/mother_lantern_test.zig) checks all three neck lengths with a heavy head.

## Review a change

1. **Can you read the action from the worst angle?** Put the hero on all four sides at play zoom. Compare rest, load, commitment, contact and recovery in daylight and at night. Inspect the profile and close-up afterward. If the weapon disappears, move the pose out from behind the body before adding light.
2. **Where does the weight go?** Name a support and a moving landmark. Assert their order on both sides. Compare the [Toad's hands and raised heels](../src/great_twinned_toad.zig) with the [Golem's planted ankle slip](../src/golem.zig). Check both extremes of the Look, a slope, a bank and shallows. Include idle travel in floor clearance.
3. **What happens between the chosen frames?** [Toad studies](../src/shot_bosses.zig) set progress directly. Use actual ticks for timing, as in `captureCentipedeAttacks`. Compare the last windup and first recovery vertices for a fixed mesh like the [Spitter](../src/spine_spitter.zig). When parts appear or disappear, follow named joints through the change like [Mother Lantern](../src/mother_lantern_test.zig). Interrupt a move and check where the [collapse begins](../src/larva.zig).
4. **Does the evidence hold up?** Test contact and a near miss, including the space crossed between ticks. Check [both heads on a slope](../src/twinned_centipede.zig), [ground and sight bounds through a full move](../src/toad_test.zig), and [color and shadow together](../src/bird.zig) partway through each fade. Then review [the player's choice](BOSSES.md#what-the-toad-teaches).
