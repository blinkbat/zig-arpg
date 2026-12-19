# Great Twinned Toad

A field miniboss with two toads grown into one body. Place him from **Units** or load [the practice clearing](../worlds/test_great_twinned_toad.world). Strike him to start the fight.

Sections marked **Agreed** record the owner's decisions, so ask before changing them.

Read first: [Feeling and discovery](DISCOVERY.md), [Bosses](BOSSES.md), [Foes](FOES.md) and [Verification](VERIFY.md).

## Concept (Agreed)

There are mutations in the world, and twinning is one of them. The toad belongs to the same family of doubled creatures as the [Twinned Centipede](FOES.md#twinned-centipede). The source of the mutation is the owner's to reveal. Do not explain it on screen.

## Behavior (Agreed)

- **Field boss.** He lives out in the world and moves freely. He turns slowly and holds his ground against pushes, weapon blows and parries.
- **Calm until attacked.** He ignores a hero who walks past. Only a hit from the hero makes him hostile.
- **Sleeps at night.** He sleeps through the game's night hours and wakes in the morning. A hero can walk past him or start the fight with the first hit.
- **Leash like a foe.** He pursues the way an ordinary foe does: he has a home, the [leash](../src/foe_ai.zig) and its grace period, and he heads home when the hero stays outside it. Once home he is calm again.
- **Boss bar.** He uses the wide boss bar while he pursues. It fades out when he stops pursuing or when the hero gets far away from him, and it returns if the fight resumes.

## Attacks (Agreed)

| Attack | What happens |
| --- | --- |
| Lash ×2 | Both mouths open and both tongues shoot out together, angled down and forward. |
| Jump | He leaps high and commits to a landing point before the dive. |
| Slaps | He swats in quick succession if the hero lingers close in front. |
| Backward fall | He drops onto a hero behind him, kicks on his back and struggles to roll upright. |
| Stream of flies | From half health, both mouths can spray flies in a sustained stream. |
| Double jump | From half health, a second, faster jump can follow the first. It deals less damage. |

## Combat

See [What the Toad teaches](BOSSES.md#what-the-toad-teaches) for the fight design and [How the Great Twinned Toad moves](TOAD_MOTION.md) for the six poses of a leap, the real toad photographs and the studies behind the animation.

He pursues in short bounds. He dips, kicks off, draws his feet under him and catches his weight on landing. The heads move out of step with each other. When the hero stays out of reach he bounds home.

His feet and belly sit at the waterline in both kinds of shallows. The model bends uphill on ramps and draws in at steep banks. His movement and combat still follow the walkable bed.

**Twin lash.** He starts a lash at mid-range, beyond the reach of his hands. All three eyes blink twice together as both jaws drop and the tongues swell. One head aims more closely than the other. Which one changes at random with each attack. Both follow the hero until the snap, keeping their separate offsets. Stepping inside the swat range during the windup can still put the hero in the path of a tongue.

From half health the tongues stay out after the snap. They wriggle and turn slightly toward a hero who stays in front. Brushing a tongue then hurts less than taking the snap. The pair can hit only once across both parts of the attack. The hero can guard or parry either part. The tongues bunch up, ripple and spring back harmlessly.

**Dive slam.** He sinks low, launches and follows the hero for part of the rise. His aim locks before the peak. Only the landing hits. Guard and parry fail against the slam. In the second phase he can spring straight back up, aim again and commit closer to impact. The second landing needs a later roll. After the last landing he flattens and rebounds.

**Close quarters.** He plants his feet, draws one shoulder back and lifts an open hand. Then he twists into three alternating swats. Each sweep can hit once. A parry stops the flurry.

**Backward fall.** He leans back and crashes down belly up, arms and webbed feet splayed wide. While he lies on his back, his hands and feet sweep outward three times, alternating sides. Both ends stay open. A hero who escaped the landing can take one light, blockable hit from the struggle. A hero caught under him is safe from the follow-up. He then tucks his limbs in and rolls onto his side to get up facing the other way.

**Stream of flies.** Flies gather in both mouths as he draws breath. He spreads his feet and drops his knees and belly to brace himself. Both mouths spray a mix of small, medium and large flies. The swarm spreads sideways and rises above his heads as it travels. Flies skimming the ground have darker wings than those above them.

He swings after a hero in front of him, nearly keeping pace with one walking across the far end of the stream. He stops tracking when the hero slips around his flank or the stream starts to fade. Each wave takes a share of maximum health, so staying in the dense stream can kill a healthy hero through a raised shield. Bites weaken as the swarm thins with distance and as his breath runs out. The faintest flies are harmless.

The bites leave the hero free to move. Circling behind him early leaves time to attack. Once the flies clear he slumps onto his hands, takes two short breaths and pushes upright before he can attack again.

Three small flies drift around him throughout the fight. They have no trails and never bite.

**Taking hits.** Melee swings can catch his outer body beyond the narrower footprint he uses to move. His body compresses and springs back except during lash windup, when the tongue tell stays steady. Blood sprays from the struck side and spatters the ground. Heavy blows throw a wider fan. Partial stun buildup drains slowly once the hero stops attacking. Filling the bar still gives the usual stun window.

Solid cover stops his attacks. The [attack logic](../src/toad_ai.zig), [model](../src/great_twinned_toad.zig) and trails share the tongue curves and hand positions. [Combat fixtures](../src/toad_test.zig) check aim, dodge windows, reach, defense, stage changes and foot clearance. [Tuning](../src/foe.zig) keeps timing and damage together.

## Death

Both throats swell. The single eye closes first and the arm beneath it slips out. The higher head pushes up on the other hand and turns toward its twin. Its throat gives out, its jaw falls open and the tongue slips onto the ground. The little arm twitches once after the heads have settled.

His body stays where it fell, then fades on the [shared boss timer](FOES.md#death-and-visibility). The play view and close study are in `toad-death.png` and `toad-death-close.png` in the capture set.

## Look (from David's sketch)

![Great Twinned Toad sketch: the toad, Lash x2 and Jump](../concept-art/great-twinned-toad.png)

- **Body:** one round, soft belly shared by two toads, sitting low. Smooth skin with small warts and crease marks. A few short lines mark where the two bodies grew together.
- **Heads:** the higher head sits farther back and has two eyes. The lower head has one large central eye. Keep the expression sickly. Uneven lids hang over narrow pupils, bruised folds bunch under the eyes and the slack lips droop more on one side. Stringy drool starts inside each mouth, spills over the lower lip and swings from a fixed root. Keep the top of the snout clear.
- **Scale and color:** keep him at miniboss scale beside the hero. Use deep teal skin, a pale belly, uneven olive warts and copper eyes. Never use black. Keep the pupils and mouth interiors deep plum.
- **Finish:** wet, slippery skin and glossy eyes. The copper iris and plum pupil share the same curved cornea. Reflections follow the light and camera across both materials. Never add painted or modeled glints.
- **Back:** a ridged hump arcs from one head over to the other, joining them.
- **Arms:** two thin arms splay outward, each with a long-fingered hand and round pads. A smaller arm branches from the outside of his left upper arm just above the elbow, on the viewer’s right from the front. It curves down to a dangling two-fingered hand. **Mini arm** in the Generator adjusts its size independently.
- **Legs:** two thick legs, one per toad, with large webbed feet. The webs fan wide with pleats between the toes.
- **Mouths:** the tongues are long and thick, and end in a round, slightly swollen tip.
- **In flight.** The hands sweep back as the bent legs extend behind him. The feet fold up beside the belly while the hands reach forward to catch his weight.

The camera looks down steeply, so the side-by-side heads, splayed arms and wide feet carry his silhouette. Tilt the eyes and brows up toward the camera. [Model and rig lessons](CREATURES.md)

## Static model in the editor

Place **Great Twinned Toad** from **Units**. Use **Object** for scale, orientation, lift and seed. **Object → Generator** changes the build, heads, eyes, warts, back ridges, arms, feet and tongues. Pick **Rest**, **Lash**, **Crouch**, **Jump** or **Land** to hold a pose. Jump includes the height above the ground. Lash exposes both tongues for material edits.

Edit the colors, textures and finish of eleven parts independently. Isolation changes the shared defaults. A selected placement keeps its own overrides on the map. The pose holds in the editor. In play, the same placement uses the live combat rig and keeps its shape and materials.

In **Rest**, his belly breathes, the heads bob, blink and gulp at different times, and the little arm twitches. Drool sways in all five poses. The [motion shader](../src/toad_motion.glsl) runs on the placed model and in the isolated preview. The action study in [shot.zig](../src/shot.zig) stages the hero for scale. It also captures the hop, lash and slam at play zoom.

## Not decided

He is on the [coast](../worlds/start.world), uses normal foe respawn rules, keeps wounds on return and currently awards no souls or drops. The owner still decides final placement, rewards, stagger, healing and persistence.

## Code

The model uses negative `Vertex.arm` values for motion. The integer magnitude stores the seed phase and the `Motion` index. The fraction carries placement scale. `Vertex.stem` holds a displacement or the radius vector of the cornea. [toad_motion.glsl](../src/toad_motion.glsl) reads the `Motion` values and packing from `motion_glsl`. Pair kinds stay odd and single kinds even. The world and preview use the same motion. The [surface shader](../src/surface.vert) samples light and shadows before applying idle motion so the toad stays aligned with his shadow as he breathes.

- The [boss meter](../src/hud.zig) uses the boss flag independently of anchoring. The toad can move and the meter fades as he retreats or gets too far away.
- His [sleep pose](../src/art.zig) uses the `night` weight from `world.SpawnTime` at `vision.hourOf(phase)`. He stays present as he falls asleep. Check [mesh reuse](CREATURES.md#spend-detail-where-it-moves) in steady daylight.
