# Creature models and animation

The [Great Twinned Toad](GREAT_TWINNED_TOAD.md) is our reference. **Give the player something distinctive to follow, then let it explain the movement.** His feet tell you how much he weighs. His eyes tell you when the two heads have agreed to do something. His breathing tells you when he's spent. Each of those features earns its place in the model several times over.

[What makes the fight work](BOSSES.md#what-the-toad-teaches) · [Register a foe](FOES.md#adding-a-foe) · [Rig and mesh](../src/great_twinned_toad.zig)

## Watch the feet first

![A bound at play zoom, read across each row. The broad pale feet narrow and sweep behind the hips, then the hands reach out and take the weight.](../concept-art/great-twinned-toad-bound.png)

Cover the faces. In the first frame you can still pick out two fans of toes between two much thinner hands. In the third, the knees have gone behind the hips and the fans have almost disappeared. In the fifth, the hands reach nearest the hero. The outline tells you the order even where the body hides a joint. Now check the [same idea in profile](TOAD_MOTION.md#one-leap-in-six-frames) on the heavier dive. The heels are still high when the hands land.

Start with a reference sequence and mark which support leaves first, where the weight goes and what catches it. Exaggerate the change of direction that survives the play camera. The Toad keeps a bend in his legs at full push. Straightening them like the animal in the photographs would lose some of the weight of that great belly.

For a new creature, draw the resting outline, the furthest reach and the instant it has to catch itself. Look from behind as well as in front. The Toad's arched ridges tie the two heads together from the back. The [Centipede](../src/twinned_centipede.zig) draws both ends in and arches its middle before a charge. A [Larva](../src/larva.zig) can do it with one seam opening between its wing cases. **Scale the number of details to the space on screen. Keep the change of shape.**

## Give the face a history

![Uneven lids over copper irises, a slack plum mouth on each head and small clusters of warts against broad planes of teal and cream.](../concept-art/great-twinned-toad-face.png)

The [sketch](../concept-art/great-twinned-toad.png) gives him two heads. The higher one sits farther back. The lower one looks out through one large eye. The lids hang at different angles, the folds underneath look bruised and the lips sag unevenly. He already looks ill with the animation stopped. At rest each head gulps and blinks in its own time. For the lash, all three eyes blink twice together. The warning works because we've seen them disagree.

- **Join the masses.** Follow the pale lower jaws into the belly. In `skinOf`, successive rings widen, shift and sag. The mouth opens by moving the lower rings and recessing the throat. In `leg`, thick muscle tapers through the heel into a thin, pleated fan. Place cross sections where the form changes direction, thickness or material.
- **Spend contrast where we look.** Warm eyes sit inside cool skin. Deep plum separates the lips and cuts the pupils. The broad belly stays quiet enough to show compression. Group small irregularities near a fold or joint, vary their size with a stable seed and leave stretches of skin bare. Check that an eye still reads when its reflection moves away.
- **Give small details a parent.** The little arm branches from the moving upper arm. The drool starts inside the moving mouth, crosses the lip and swings most at the tip. Try the widest gape and the lowest crouch. A floating root breaks the illusion sooner than a missing detail.

## Rig the effort

Follow one movement through [`Foe.toadPose`](../src/foe.zig), [`Action` and `Pose`](../src/great_twinned_toad.zig), then `dress`. Decide which parts inherit each movement.

1. **Place the body.** `Pose.rootFrame` sets position, facing and scale. The backward fall pivots about the belly so it stays over the collision body. `Action.spine` squashes, widens, pitches and twists the torso. The heads inherit that frame and add their own tilt and opposing nods.
2. **Hold the supports.** Shoulders and hips take their positions from the spine. `Arm.pose` and `HindLeg.pose` work in the root frame so the chest can surge forward during a lash without dragging the planted webbing. The wrist turns the whole hand. The ankle frame turns the toes and webbing together. Check the direction of the pads as well as the position of the joint.
3. **Overlap the effort.** In `Action.hop` and `Action.attack`, the push, kick, fold, reach and plant have separate, overlapping windows. The hands are already reaching while the heels are still coming forward. Reuse the joints for a short bound and a high dive. Change how far they travel and when they take the load. Speeding up the dive alone would leave a pursuit hop with a full slam's reach and recoil.
4. **Finish the action.** A tongue thins as it stretches and bunches on return. The Toad braces wide to blow flies, slumps and takes two breaths. Pick a part that will still be moving after the main force ends. Decide explicitly whether it can still hurt.

Layer reactions selectively. A blow usually compresses the Toad and he springs back without sliding away. During the lash windup, `Foe.toadPose` skips that extra squash and nod so a hit can't drag the mouths off the strike path.

### Which code to reuse

| Need | Start here | Keep specific to the creature |
| --- | --- | --- |
| A local frame for a head, hand or attachment | [`paper.Frame.nested`](../src/paper.zig) composes the origin and axes. Use `point` for a position and `vector` for a displacement. | Decide where the pivot belongs. The [hero's lamp](../src/hero.zig) swings from its hook independently of the sword hand. |
| Tapered, faceted flesh or shell | [Mother Lantern's `Figure`, `framed`, `Slice`, `loft` and `blob`](../src/mother_lantern.zig) already serve the Toad and Larva. | Choose the section path, widths, shade and wear. Keep lip sag, web pleats and the Larva's wing opening with their models. |
| A planted limb | Use [`paper.twoBone`](../src/paper.zig) for fixed lengths with a reachable target and a bend direction away from the limb axis. See the [Golem](../src/golem.zig) and hero. | Author the Toad's knee, heel and web arcs separately. Even a [Rat](../src/rat.zig) can show weight by shifting the high point of its back over the planted foot. |
| A strike, trail or effect | Read `Pose.tongue`, `slapEdge`, `thrashingSide` or `mouthPoint` from the pose. Compare [contact](../src/toad_ai.zig) with [trails and flies](../src/effects_art.zig). | Sweep the fast edge between ticks. A trail follows the tongue tip, contact includes the shaft, and the fly stream shares width and density with damage. Decide how many hits the whole movement earns. |

Keep the distinction between where a creature can **walk**, where it can **be hit** and where it **appears**. The Toad's melee target extends beyond his walking footprint. Combat follows the bed in shallows. `Pose.onGround` seats the drawing at the surface and `fitPoint` adapts it to banks. Check the fitted effect origins and trails alongside the mesh. Test the gameplay contacts separately. In the editor, a held pose comes from `Action.still`. Use a live action to query the hand, thrashing side or mouth.

## Spend detail where it moves

In a CPU count of the default resting mesh, the two calls to `head` accounted for **6,356 of 10,562 triangles**. The two heads alone were nearly as much geometry as all of Mother Lantern (6,556). A whole Spine Spitter used 608. For a small foe, first borrow the uneven lids, the direction the face points or the change in rhythm. Check what survives at its real size before adding another ring of facets.

To repeat the comparison, use `Foe.spawn` at the origin with code defaults, sample the resting poses at time zero and call [`FoePose.dress`](../src/figure_pose.zig) with both flags off. Sum body and membrane vertex counts and divide by three. Measure the change around each `head` call for its share. These counts describe geometry only. For frame cost see [verification](VERIFY.md#game-captures-and-timing).

Keep gameplay motion in the rig. The [idle shader](../src/toad_motion.glsl) can breathe, blink and swing a drop while [`Figures.Built.update`](../src/art.zig) reuses a mesh whose pose and flags are unchanged. Putting a clock in that pose would force a rebuild and upload each time it ticks. The [figure upload test](../src/art.zig) checks reuse and retries on the CPU.

In [Frame watch](VERIFY.md#frame-watch), compare a settled idle with a lash in the [one-foe clearing](../worlds/test_great_twinned_toad.world). Use midday because the [sleep pose](../src/art.zig) changes around dawn and dusk. `foe_meshes` counts rebuilt foe slots across the frame. A logged frame omits the field at zero.

When extending [motion tags](GREAT_TWINNED_TOAD.md#code), check shader ranges as well as parity, preview scale and rotation, `travel` for bounds and `downward` for clearance. The shadow uses the shape before these small offsets.

## Where to apply this next

These are opportunities for future model passes.

| Opportunity | What to try and how to judge it |
| --- | --- |
| [Mother Lantern's spit](../src/mother_lantern_ai.zig) leaves `m.rig.mouth()`. Her drawn head and mouth light use [`Pose.rigged()`](../src/mother_lantern.zig), which applies the Look's neck length. | Use a common fitted mouth position for release and light. Check short, long and craning necks at the instant of release, following the [Spine Spitter's muzzle test](../src/spine_spitter.zig). |
| [Slime](../src/slime.zig) draws a fixed glint quad. [Golem](../src/golem.zig) draws a white fan over the iris. | Borrow the Toad's continuous cornea across iris and pupil in [`litMaterial`](../src/hero_material.glsl). Turn the camera and light independently. Preserve the Slime's tell and lid, and the Golem's glow, wince and visibility through darkness. |

## Review a change

1. **Can you read the action from the worst angle?** Put the hero on all four sides at play zoom. Compare rest, load, commitment, contact and recovery in daylight and at night. Inspect the profile and close-up afterward. If the weapon disappears, move the pose out from behind the body before adding light.
2. **Where does the weight go?** Name a support and a moving landmark. Assert their order on both sides. Compare the [Toad's hands and raised heels](../src/great_twinned_toad.zig) with the [Golem's planted ankle slip](../src/golem.zig). Check both extremes of the Look, a slope, a bank and shallows. Include idle travel in floor clearance.
3. **What happens between the chosen frames?** [Toad studies](../src/shot.zig) set progress directly. Use actual ticks for timing, as in `captureCentipedeAttacks`. Compare the last windup and first recovery vertices for a fixed mesh like the [Spitter](../src/spine_spitter.zig). When parts appear or disappear, follow named joints through the change like [Mother Lantern](../src/mother_lantern_test.zig). Interrupt a move and check where the [collapse begins](../src/larva.zig).
4. **Does the evidence hold up?** Test contact and a near miss, including the space crossed between ticks. Check [both heads on a slope](../src/twinned_centipede.zig), [ground and sight bounds through a full move](../src/toad_test.zig), and [color and shadow together](../src/bird.zig) partway through each fade. Then review [the player's choice](BOSSES.md#what-the-toad-teaches).
