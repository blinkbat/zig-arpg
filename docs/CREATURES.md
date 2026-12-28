# Creature models and animation

Give the player something distinctive to follow. The [Great Twinned Toad](GREAT_TWINNED_TOAD.md) is the benchmark: feet show his weight, eyes tell you when the heads agree, breathing gives away exhaustion.

[Bosses](BOSSES.md#what-the-toad-teaches) · [Register a foe](FOES.md#adding-a-foe) · [Humanoids](HUMANOIDS.md) · [Toad rig and mesh](../src/great_twinned_toad.zig)

## Rules

### Shape

- Judge at play zoom first. The outline must tell the order of a movement even with the face covered and a joint hidden.
- Tilt tall enemies back. From the steep play camera a head carried too far forward hides the chest and hands. Set the rib cage back over the hips, lift the face and leave a gap between the head and the weapon. Keep a hunch in the upper spine and neck. Check front, profile and back before changing the attack.
- Draw rest, full reach and the catch from both sides. Scale detail to screen space.
- Join the masses. Place cross sections where form changes direction, thickness or material. Open a mouth by moving the lower rings and recessing the throat.
- Spend contrast where we look: warm eyes in cool skin, deep plum lips and pupils, quiet belly. An eye must still read when its reflection moves away.
- Group small irregularities near a fold or joint, vary them with a stable seed and leave stretches of skin bare.
- Give every small detail a moving parent. Check roots at the widest gape and lowest crouch.
- Cut scars and cracks into the surrounding facets. Nearly coplanar overlays flicker.
- For a small foe, try uneven lids, face direction or a rhythm change before adding detail.

### Motion

- Trace one movement through [`Foe.toadPose`](../src/foe.zig), `Action` and `Pose`, then `dress`, and decide which parts inherit it.
- Mark the first support to lift, where the weight goes and what catches it. Exaggerate what the play camera can see.
- **Place the body first.** `Pose.rootFrame` sets position, facing and scale. `Action.spine` squashes, widens, pitches and twists. Heads inherit that frame.
- **Hold the supports.** Shoulders and hips follow the spine while hands and feet stay planted from the root frame. Check pad direction as well as joint position.
- **Overlap the effort.** Vary timing and travel together, or a faster hop keeps a slam's reach and recoil.
- **Finish the action.** Choose what keeps moving afterward and whether it can still hurt.
- Layer reactions selectively. A hit must never drag a strike off its path, so the lash windup skips the squash and nod.
- Fit `Pose.onGround` to the surface and `fitPoint` to banks. Check walking footprint, hit zones and drawing separately, and fitted effects against the mesh.
- Use `Action.still` for editor poses and live actions for hand, thrashing side and mouth queries.

### Cost

- Keep foes of similar size at [comparable triangle counts](#triangle-counts-by-size), counting equipment and membranes. Keep extra triangles only where the difference shows.
- If a model costs much more than its peers, simplify hidden ends, repeated small parts and subdivisions inside flat faces first.
- Set a model's limit before building it.
- Keep the same faces, order and materials in every posture of a live model. Hide a face by moving it.
- Give metal its own part and list it in `polished` in [wardrobe.zig](../src/wardrobe.zig). High **Metalness** and **Shininess** mirror the sky. Bevel broad metal so its facets catch the light one at a time.

## Spend detail where it moves

- Keep gameplay motion in the rig and idle motion in the [shader](../src/toad_motion.glsl). [`Figures.Built.update`](../src/art.zig) reuses a mesh whose pose and flags are unchanged. A clock in the pose forces a rebuild and upload on every tick.
- When extending [motion tags](GREAT_TWINNED_TOAD.md#code), check shader ranges, parity, preview scale and rotation, `travel` for bounds and `downward` for clearance. The shadow uses the shape before these offsets.
- Count vertices around each `head` call to isolate their cost. The resting Toad's heads take 6,356 of his 10,562 triangles.
- In [Frame watch](VERIFY.md#frame-watch), compare a settled idle with a lash in the [one-foe clearing](../worlds/test/test_great_twinned_toad.world) at midday, because the sleep pose changes around dawn and dusk. `foe_meshes` counts rebuilt slots and is omitted at zero.
- Drive spit and mouth light from the model's fitted mouth point. [Release test](../src/mother_lantern_test.zig)

## Review a change

1. **Can you read the action from the worst angle?** Put the hero on all four sides at play zoom. Compare rest, load, commitment, contact and recovery by day and night, then the profile and close-up. If the weapon disappears, move the pose before adding light.
2. **Where does the weight go?** Name a support and a moving landmark and assert their order on both sides, as in the [Toad](../src/great_twinned_toad.zig) and [Golem](../src/golem.zig). Check both extremes of the Look, a slope, a bank and shallows. Include idle travel in floor clearance.
3. **What happens between the chosen frames?** [Toad studies](../src/shot_bosses.zig) set progress directly. Use actual ticks for timing, as in `captureCentipedeAttacks`. Compare the last windup and first recovery vertices for a fixed mesh like the [Spitter](../src/spine_spitter.zig). When parts come and go, follow named joints like [Mother Lantern](../src/mother_lantern_test.zig). Interrupt a move and check where the [collapse begins](../src/larva.zig).
4. **Does the evidence hold up?** Test contact and a near miss, including the space crossed between ticks. Check [both heads on a slope](../src/twinned_centipede.zig), [ground and sight bounds through a full move](../src/toad_test.zig), and [color and shadow together](../src/bird.zig) partway through each fade.

## Which code to reuse

| Need | Start here | Keep specific to the creature |
| --- | --- | --- |
| A local frame for a head, hand or attachment | [`paper.Frame.nested`](../src/paper.zig). Use `point` for a position and `vector` for a displacement. | Where the pivot belongs. The [hero's lamp](../src/hero.zig) swings from its hook. |
| Tapered, faceted flesh or shell | [`Figure`, `framed`, `Slice`, `loft` and `blob`](../src/creature_figure.zig) | Section path, widths, shade and wear, lip sag, web pleats, wing opening. |
| A planted limb | [`paper.twoBone`](../src/paper.zig) for fixed lengths, a reachable target and a bend direction away from the limb axis. See the [Golem](../src/golem.zig). | The Toad's knee, heel and web arcs. A [Rat](../src/rat.zig) shifts the high point of its back over the planted foot. |
| A strike, trail or effect | `Pose.tongue`, `slapEdge`, `thrashingSide` or `mouthPoint`. Compare [contact](../src/toad_ai.zig) with [trails and flies](../src/effects_art.zig). | Sweep the fast edge between ticks. A trail follows the tip, contact includes the shaft. Decide how many hits the movement earns. |

### Tall enemies at play zoom

Compare the [lineups](../src/shot_foes.zig) at the same zoom, with the hero for scale. Look along the floor from the feet to the head in profile, then check which parts overlap from the front. Use the upper body's resting pose to make space. Let the weight come forward again when the attack lands.

| Enemy | What should stay visible |
| --- | --- |
| Fungal Shambler | The three bells branch away from the exposed eye. The chest sits back over the hips and the neck still hooks forward. The claw clears the club foot. |
| Skeleton Warrior | The skull droops on the limp, with the sockets still visible above the shield. |
| Fungal Oaf and Ravager | The caps tip back to leave both fists visible in guard. |
| Quayside Scavenger | The bill hangs slightly to one side, clear of the breast. It comes around for a peck. |
| Fungal Warden | The neck shows below the cap. The eyes and crystal move together as the head lists. |

The Mud Golem's eye, the Corruptor's sacs, the Brain Mushroom's face, Mother Lantern's feelers and the Toad's eyes already read from above. Use them for comparison. Check a deliberate slump, a raised arm and a release separately. Keep foot plants, the strike and the projectile origin tied to the same rig.

## Triangle counts by size

Compare bodies at play zoom from several directions and pick the closest matches by how much screen they fill. Use several peers. Height alone misses the breadth of the Toad and the low, wide Slime, and a long weapon stretches a small body's bounds.

| Reference pose | Mesh height in world units | Triangles |
| --- | ---: | ---: |
| Spine Spitter | 1.14 | 608 |
| Sporeling | 1.03 | 808 |
| Pib | 1.40 | 782 |
| Mold Slime | 0.60 | 790 |
| Mimic, awake | 1.97 | 829 |
| Fire Imp | 1.84 | 854 |
| Larva | 0.57 | 876 |
| Regal Slime | 1.43 | 892 |
| Quayside Scavenger | 3.03 | 897 |
| Fungal Oaf | 3.23 | 942 |
| Mud Golem | 3.24 | 996 |
| [Skeleton Warrior](../src/skeleton_warrior.zig) | 2.67 | 1,023 |
| Fungal Ravager | 2.28 | 1,056 |
| Twinned Centipede, surfaced | 0.54 | 1,328 |
| Brain Mushroom | 2.11 | 1,469 |
| Fungal Shambler | 3.74 | 1,488 |
| Caustic Bloat | 1.49 | 1,638 |
| Murkwater Corruptor | 3.44 | 2,033 |
| Fungal Warden | 9.65 | 3,704 |
| Mother Lantern | 7.80 | 6,546 |
| Great Twinned Toad | 2.65 | 10,562 |

The Mimic has three rear tendrils on the default seed and 892 triangles with four. The Skeleton Warrior's mesh test caps the complete figure at 1,024.

**To measure on the CPU**, start with the [mesh cache test](../src/art.zig). Spawn each placeable foe at the origin with code defaults, call `initMotion`, put the Centipede on the surface and set the Mimic to `chase` (the closed chest alone is 0.68 units and 56 triangles). At time zero, take each pose from `Actors.init` and call [`FoePose.dress`](../src/figure_pose.zig) with both flags off. Divide the combined body and membrane vertices by three. Measure height across both meshes. Check the most detailed pose too if the mesh changes during a move. [Measure frame cost separately](VERIFY.md#game-captures-and-timing).

### Travelers and camp

Each limit is in `triangleLimit` in [camp.zig](../src/camp.zig), set from the foes closest in size. The mesh test steps through the generator choices to find the most detailed build and fails when it goes over. Spend triangles on the face, hat and hands, and leave out ends and undersides nothing can see.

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

Luido, Wunda and the wolf are live models in [camper.zig](../src/camper.zig). The [wolf](../src/wolf.zig) follows dog anatomy: weight leaves a paw before it steps, sitting keeps the forelegs straight and drops the rump onto the hocks, lying puts the breastbone down between the forelegs, and getting up lifts the hindquarters first. Breathing slows as it sleeps.

## Toad studies

![A bound at play zoom, read across each row. The broad pale feet narrow and sweep behind the hips, then the hands reach out and take the weight.](../concept-art/great-twinned-toad-bound.png)

Frame one shows two fans of toes between thinner hands. In three the knees trail and the fans almost disappear. In five the hands reach nearest the hero. In [profile](TOAD_MOTION.md#one-leap-in-six-frames), the heels are still high when the hands land. He keeps his legs bent at full push to give his belly weight.

![Uneven lids over copper irises, a slack plum mouth on each head and small clusters of warts against broad planes of teal and cream.](../concept-art/great-twinned-toad-face.png)

Uneven lids, bruised folds and sagging lips make him look ill even when still. Each head gulps and blinks in its own time, so the synchronized double blink warns of a lash. Other creatures get by on less: the [Centipede](../src/twinned_centipede.zig) draws both ends in and arches before a charge, and a [Larva](../src/larva.zig) needs only a seam opening between its wing cases.
