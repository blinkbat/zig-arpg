# Creature models and animation

Use the same standard for a common foe and a boss. At play zoom the player should recognize the creature at rest, tell its attacks apart before they have to react and see when the danger has passed. Follow [Amphis's hands](#toad-studies), [Neruj's feet](#neruj-in-stride) and [the Centipede's two heads](#bite-or-charge).

[Bosses](BOSSES.md#what-the-toad-teaches) · [Register a foe](FOES.md#adding-a-foe) · [Humanoids](HUMANOIDS.md) · [Toad rig and mesh](../src/great_twinned_toad.zig)

## Animation coverage

Before building, list the moves and state changes the player can see. For each one, name what the player can follow, what moves first and what settles last. Cover every applicable row for a new foe. On a revision, recheck the changed motion and every way into and out of it.

| Part of the encounter | What must be animated |
| --- | --- |
| At rest | Give the creature a resting rhythm and a characteristic break in it. Amphis breathes while each head blinks and gulps in its own time. Let a disguise or a buried ambush stay still. Show how it breaks cover. |
| Taking notice | Show the change of attention and how the body gets ready to move. Blend out idle motion. Follow the return to calm, including sleep and waking where present. |
| Getting around | Start, turn both ways, travel at each pace, stop and settle. Show what changes under load. Amphis turns in diagonal pairs, bounds on both feet and pushes farther for a dive. Check special travel such as digging, flight or retreat separately. |
| Each attack | Give each move a distinct preparation, commitment, strike or release, follow-through and recovery. Trace every hit in a combo. Show how a miss finishes and when a sustained threat ends. |
| Taking a hit | Distinguish a blow the foe works through from an interruption, a stun and getting back up. Preserve the aim of a continuing attack. When a swing is canceled, stop dealing damage and let the existing trail fade. |
| Changing state | Follow both sides of a reveal, grab, emergence, broken guard or phase change. Include the joins between moves. Neruj alternates five slaps, gathers both arms for the slam and can finish winded. |
| Dying | Carry the current pose into a loss of support, a final movement specific to that creature and a settled end or dispersal. Follow loose parts, light and shadow through the fade. |

**Count distinct actions the player can recognize.** A faster replay, a mirrored limb or a different particle color alone adds no new action. Reuse a gait when the weight transfer is the same. Keep the agreed moveset.

For example, a list that ends at *bite, charge* misses most of the [Centipede](FOES.md#twinned-centipede). Watch it erupt folded and unfold. Follow the wave of legs [through a bend and a reversal](../src/game_test.zig). Check a bite from either end, the charge, digging down and surfacing again. Kill it mid-dive and follow [both halves](../src/game_foe_test.zig) until they curl up and sink.

## Rules

### Shape

- Judge at play zoom first. The outline must tell the order of a movement even with the face covered and a joint hidden.
- Tilt tall enemies back. From the steep play camera a head carried too far forward hides the chest and hands. Set the rib cage back over the hips, lift the face and leave a gap between the head and the weapon. Keep a hunch in the upper spine and neck. Check front, profile and back before changing the attack.
- Compare the [lineup beside the hero](../concept-art/tall-bosses.png). Neruj leaves daylight between three legs, Mother Lantern frames her face with claws and Amphis spreads a low fan of toes. Draw rest, full reach and the catch from both sides. Preserve those gaps when the body turns.
- Join the masses. Place cross sections where form changes direction, thickness or material. Open a mouth by moving the lower rings and recessing the throat.
- Spend contrast where we look. Amphis has copper eyes in cool skin, plum pupils and a quiet belly. Give the eye a rim, a lid or a socket that reads when the reflection moves away. Keep color even in the deepest folds. Never use black. Let the material catch the light as the view turns. No painted or modeled glints.
- Group small irregularities near a fold or joint, vary them with a stable seed and leave stretches of skin bare.
- Give every small detail a moving parent. Check roots at the widest gape and lowest crouch.
- Cut scars and cracks into the surrounding facets. Nearly coplanar overlays flicker.
- For a small foe, try uneven lids, face direction or a rhythm change before adding detail.

### Motion

- Trace one movement through [`Foe.toadPose`](../src/foe.zig), [`Action`, `Pose` and `dress`](../src/great_twinned_toad.zig). Decide which parts inherit it.
- Mark the first support to lift, where the weight goes and what catches it. Exaggerate what the play camera can see.
- **Place the body first.** `Pose.rootFrame` sets position, facing and scale. `Action.spine` squashes, widens, pitches and twists. Heads inherit that frame.
- **Hold the supports.** Shoulders and hips follow the spine while hands and feet stay planted from the root frame. Check pad direction as well as joint position.
- **Overlap the effort.** Let the supporting limb take the load before the free limb swings. In a whip, lead with the trunk, let the tip catch up and give soft parts time to settle. Vary timing and travel together, or a faster hop keeps a slam's reach and recoil.
- **Check the rhythm.** Compare equal time steps. Look for a gathering of weight, a faster release and a catch that gives under the load. Watch two cycles across the loop seam. Stagger repeated parts along a body and vary idle phase between neighbors. Save simultaneous motion for a reason, like the Toad's warning blink.
- **Finish the action.** Choose what keeps moving afterward and whether it can still hurt.
- Layer reactions selectively. A hit must never drag a strike off its path, so the lash windup skips the squash and nod.
- Fit `Pose.onGround` to the surface and `fitPoint` to banks. Check walking footprint, hit zones and drawing separately, and fitted effects against the mesh.
- Use `Action.still` for editor poses and live actions for hand, thrashing side and mouth queries.

### Cost

- Keep foes of similar size at [comparable triangle counts](#triangle-counts-by-size), counting equipment and membranes. Keep extra triangles only where the difference shows.
- If a model costs much more than its peers, simplify hidden ends, repeated small parts and subdivisions inside flat faces first.
- Set a model's limit before building it.
- Keep the same faces, order and materials as a live mesh deforms. Hide a face by moving it. When parts appear or separate, track their attachment points across the change.
- Give metal its own part and list it in `polished` in [wardrobe.zig](../src/wardrobe.zig). High **Metalness** and **Shininess** mirror the sky. Bevel broad metal so its facets catch the light one at a time.

## Spend detail where it moves

- Keep contact, weight and attachments in the rig. Neruj's [head spring](../src/fungal_warden.zig) responds to footfalls and blows. Use the [Toad shader](../src/toad_motion.glsl) for small repeating surface motion. [`Figures.Built.update`](../src/art.zig) reuses a mesh whose pose and flags are unchanged. A clock in the pose forces a rebuild and upload on every tick.
- When extending [motion tags](GREAT_TWINNED_TOAD.md#code), check shader ranges, parity, preview scale and rotation, `travel` for bounds and `downward` for clearance. The shadow uses the shape before these offsets.
- Count vertices around each `head` call to isolate their cost. The resting Toad's heads take 6,356 of his 10,562 triangles.
- In [Frame watch](VERIFY.md#frame-watch), compare a settled idle with a lash in the [one-foe clearing](../worlds/test/test_great_twinned_toad.world) at midday, because the sleep pose changes around dawn and dusk. `foe_meshes` counts rebuilt slots and is omitted at zero.
- Drive spit and mouth light from the model's fitted mouth point. [Release test](../src/mother_lantern_test.zig)

## Review a change

Start with the [reference shots and fixtures](VERIFY.md#creature-shots). Watch at game speed first. Then step through the same action with the camera fixed. If the first recognizable difference between two attacks is the hit effect, change the preparation. If the body slides, freezes or snaps to rest between good poses, fix the transition.

1. **Can you read the action from the worst angle?** Put the hero on all four sides at play zoom. Compare rest, load, commitment, contact and recovery by day and night, then the profile and close-up. If the weapon disappears, move the pose before adding light.
2. **Where does the weight go?** Name a support and a moving landmark and assert their order on both sides, as in the [Toad](../src/great_twinned_toad.zig) and [Golem](../src/golem.zig). Check both extremes of the Look, a slope, a bank and shallows. Include idle travel in floor clearance.
3. **What happens between the chosen frames?** [Toad studies](../src/shot_bosses.zig) set progress directly. Use actual ticks for timing, as in `captureCentipedeAttacks`. Compare the last windup and first recovery vertices for a fixed mesh like the [Spitter](../src/spine_spitter.zig). When parts come and go, follow named joints like [Mother Lantern](../src/mother_lantern_test.zig). Interrupt a move and check where the [collapse begins](../src/larva.zig).
4. **Does the evidence hold up?** Test contact and a near miss, including the space crossed between ticks. Check [both heads on a slope](../src/twinned_centipede.zig), [ground and sight bounds through a full move](../src/toad_test.zig), and [color and shadow together](../src/bird.zig) partway through each fade.
5. **Does the finish survive motion?** Follow a lip, seam or growth through the deepest fold and full stretch. Reject detached roots, flicker and [material changes at full reach](BOSSES.md#code). Check the [trail](FOES.md#shape-and-combat) against the striking edge and the first dust, splash or light against the point of contact or release.

Record the moves checked, the hardest angle, the shot or frame pair that shows the result and the test that protects it. List missing coverage explicitly. A CPU pose check can establish clearance and timing. Leave lighting, materials and readability in play open until checked in the game captures.

### When two bodies move together

1. **Start before contact and keep both actors running.** Use one fixture and advance `Game.update` a tick at a time. Include the first free frame and the rest of recovery. Setting timers and placing the hero at each intended grip skips turning, collision, movement limits and the switch out of the hold.
2. **Follow the moving support.** Mark the hinge, jaw, palm or saddle and the rider’s pivot in world space after posing. During contact, place the rider from the support’s frame. For a throw, take the launch point from the last supported pose and aim for the opening at the catch. Finish turning before entry. Check which end enters first.
3. **Look for the first bad tick.** Read [consecutive CPU previews](VERIFY.md#frame-by-frame-grab-review) at play zoom and in profile. Compare the last good frame with its neighbors. A gradual separation points to different paths or a speed limit. A jump on one tick often means a state changed. Trace who clears the state and which pose runs next.
4. **Test the handoff.** Check the rendered crown, boots and equipment as well as the pivot. For a fixed mesh, compare corresponding vertices on every tick. For a changing mesh, compare named landmarks. Assert contact, clearance and continuity separately. Repeat with a miss and an interruption.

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
| Creeping Puffball | The round puffball rolls over a smaller host. The three eyes clear the underside and the tentacle tips curl up as each pad lifts. |
| Fungal Devourer | A small body carries a wide horned skull. Three sockets face up and amber crystals fan out behind it. The muzzle lifts to clear the claws. |
| Fungal Shambler | The three bells branch away from the exposed eye. The chest sits back over the hips and the neck still hooks forward. The claw clears the club foot. |
| Skeleton Warrior | The skull droops on the limp, with the sockets still visible above the shield. |
| Fungal Oaf and Ravager | The caps tip back to leave both fists visible in guard. |
| Quayside Scavenger | The bill hangs slightly to one side, clear of the breast. It comes around for a peck. |
| Fungal Warden | The neck shows below the cap. The eyes and crystal move together as the head lists. |

The Mud Golem's eye, the Corruptor's sacs, the Creeping Puffball's face, Mother Lantern's feelers and the Toad's eyes already read from above. Use them for comparison. Check a deliberate slump, a raised arm and a release separately. Keep foot plants, the strike and the projectile origin tied to the same rig.

## Triangle counts by size

Compare bodies at play zoom from several directions and pick the closest matches by how much screen they fill. Use several peers. Height alone misses the breadth of the Toad and the low, wide Slime, and a long weapon stretches a small body's bounds.

| Reference pose | Mesh height in world units | Triangles |
| --- | ---: | ---: |
| Spine Spitter | 1.14 | 608 |
| Sporeling | 1.03 | 808 |
| Pib | 1.40 | 782 |
| Mold Slime | 0.60 | 710 |
| Mimic, awake | 1.97 | 829 |
| Fire Imp | 1.84 | 854 |
| Larva | 0.57 | 876 |
| Regal Slime | 1.43 | 812 |
| Quayside Scavenger | 3.03 | 897 |
| Bandit with daggers | 1.79 | 934 |
| Fungal Oaf | 3.23 | 942 |
| Bandit with a crossbow | 2.04 | 956 |
| Mud Golem | 3.24 | 996 |
| [Nikol](../src/bandit.zig) | 3.37 | 1,000 |
| [Skeleton Warrior](../src/skeleton_warrior.zig) | 2.67 | 1,023 |
| Fungal Ravager | 2.28 | 1,056 |
| Twinned Centipede, surfaced | 0.54 | 1,328 |
| Caustic Bloat | 1.49 | 1,638 |
| Fungal Shambler | 3.61 | 1,840 |
| Fungal Devourer | 2.69 | 1,444 |
| Creeping Puffball | 3.10 | 1,942 |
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
| Large tombstone | 1.41 | 308 | 320 |
| Small tombstone | 0.71 | 256 | 280 |
| Crumbled tombstone | 0.58 | 475 | 480 |
| Broken wagon | 1.39 | 861 | 1,024 |
| Candles | 0.40 | 280 | 320 |
| Melting candles | 0.25 | 418 | 440 |
| Candelabra | 1.40 | 757 | 760 |
| Ritual stand, dressed | 1.08 | 764 | 780 |
| Sack | 0.60 | 192 | 200 |
| Log seat | 0.47 | 85 | 96 |
| Bedroll | 0.24 | 72 | 96 |

Luido, Wunda and the wolf are live models in [camper.zig](../src/camper.zig). The [wolf](../src/wolf.zig) follows dog anatomy: weight leaves a paw before it steps, sitting keeps the forelegs straight and drops the rump onto the hocks, lying puts the breastbone down between the forelegs, and getting up lifts the hindquarters first. Breathing slows as it sleeps.

## Toad studies

![A bound at play zoom, read across each row. The broad pale feet narrow and sweep behind the hips, then the hands reach out and take the weight.](../concept-art/great-twinned-toad-bound.png)

Frame one shows two fans of toes between thinner hands. In three the knees trail and the fans almost disappear. In five the hands reach nearest the hero. In [profile](TOAD_MOTION.md#one-leap-in-six-frames), the heels are still high when the hands land. The [hop and dive test](../src/great_twinned_toad.zig) checks that both palms get close to the floor while the webbing stays high. A test for the height of the belly alone would miss a feet-first landing.

![Uneven lids over copper irises, a slack plum mouth on each head and small clusters of warts against broad planes of teal and cream.](../concept-art/great-twinned-toad-face.png)

Uneven lids, bruised folds and sagging lips make him look ill even when still. Each head gulps and blinks in its own time, so the [synchronized double blink](../src/toad_test.zig) warns of a lash. At a smaller scale a [Larva](../src/larva.zig) gets a clear warning from a single bright seam opening between its wing cases.

Follow the same asymmetry through the [death sheet](../concept-art/toad-death.png). In frames 3–4 one head is down while the other braces. In 5–8 the higher head turns toward its twin and sinks before the tongue slips out. The [rig test](../src/great_twinned_toad.zig) checks the little arm's last twitch. Give the last movement to a part the player already knows.

## Neruj in stride

![Six play-camera frames of Neruj walking past the hero. Two successive footfalls kick up chips and leave dents.](../concept-art/neruj-strides.png)

Read across each row. These are crops from the recorded [strides clip](VERIFY.md#clips) at 3.0–4.0 seconds, a fifth of a second apart. Use this take for motion. The [lineup](../concept-art/tall-bosses.png) shows a different Look.

1. Follow the bent knee in frame 1 down to the burst of chips in 3. The other feet stay over their dents as the camera follows the hero. Measure a plant against the ground in world space.
2. In 4–6 the next foot sweeps past the supports and takes the load. Trace the crystal against the hips. The cap rolls while the trunk leans away from the lifted leg. A rigid tilt of the whole model loses that difference.
3. Check [Neruj's rig tests](../src/fungal_warden_test.zig) for lean on each leg, head travel, limb clearance and settling after a stop. Check the [stomp](FUNGAL_WARDEN.md#combat) separately. It has to read differently from a dangerous ordinary step before the foot falls.

**Watch the [slap combo at game speed](../concept-art/neruj-slaps.mp4).** From about 1.6 to 3.2 seconds the arms trade places faster with each swing. Watch the returning arm prepare its next strike while the other is still moving. Around 3.5 seconds both arms rise together. They hit the ground just after 4 seconds and the cap pitches forward. Keep the change of rhythm that separates the finisher from the five quick hits. The [slap test](../src/fungal_warden_test.zig) counts each contact against a stationary hero and checks that a fleeing hero escapes the slam.

## Bite or charge

![The Twinned Centipede bites in the top row and charges in the bottom row. Both start in the same pose beside the hero.](../concept-art/twinned-centipede-attacks.png)

Cover columns 3–6. In column 2 the bite draws back one head and spreads its pincers. The charge draws **both** heads together and tucks the orange legs. The far head alone gives away which move is coming. Give even a small foe this much difference before release.

Open the [matching detail sheet](../concept-art/twinned-centipede-attacks-detail.png). The lower row shows the middle rise, flatten and stretch out before the jaws shut. The upper row keeps the rear quiet as the front snaps and recoils. [The fixture](../src/shot_foes.zig) advances live ticks at unequal intervals. Compare poses across columns and measure speed in ticks.

The [rig tests](../src/twinned_centipede.zig) compare head separation and arch height, pincer spread and reach at either end, continuity into recovery and the return to rest. The [trail test](../src/art.zig) follows both tips through the strike and checks that the trails fade with the body. Test the feature the player can see, even when it is only a few pixels wide.
