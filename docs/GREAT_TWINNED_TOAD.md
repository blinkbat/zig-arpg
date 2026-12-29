# Amphis, Great Twinned Toad

A field miniboss with two toads grown into one body. Place him from **Units** or load [the practice clearing](../worlds/test/test_great_twinned_toad.world). Strike him to start the fight.

[Feeling and discovery](DISCOVERY.md) · [Fight design](BOSSES.md#what-the-toad-teaches) · [Leap study](TOAD_MOTION.md) · [Foes](FOES.md) · [Verification](VERIFY.md)

## Rules

- Sections marked **Agreed** record the owner's decisions. Ask before changing them.
- Twinning links him to the [Twinned Centipede](FOES.md#twinned-centipede). Leave the mutation's origin to the owner and keep it off screen.
- Never use black. Pupils and mouth interiors are deep plum.
- Never add painted or modeled glints. Reflections follow the light and camera across iris and pupil.
- Keep the top of the snout clear and the expression sickly.
- Tilt eyes and brows up toward the steep camera. Side-by-side heads, splayed arms and wide feet carry his silhouette. [Model and rig lessons](CREATURES.md)
- Attack logic, model and trails share the tongue curves and hand positions.
- Solid cover stops his attacks. Rebounds and tongue retraction are harmless.

## Behavior (Agreed)

- **Field boss.** He roams freely, turns slowly and resists displacement by pushes, blows and parries.
- **Temperament.** He sleeps at night and wakes in the morning. Awake or asleep, he lets the hero pass. Only a hit from the hero starts the fight.
- **Pursuit.** After the ordinary [leash](../src/foe_ai.zig) grace period he returns home and calms down. The wide boss bar fades when pursuit stops or the hero gets too far away and returns when combat resumes.

## Attacks (Agreed)

| Attack | What happens |
| --- | --- |
| Lash ×2 | Both mouths open and both tongues shoot out together, angled down and forward. |
| Jump | He leaps high and commits to a landing point before the dive. |
| Slaps | He swats in quick succession if the hero lingers close in front. |
| Backward fall | He drops onto a hero behind him, kicks on his back and struggles to roll upright. |
| Stream of flies | From half health, both mouths can spray flies in a sustained stream. |
| Double jump | From half health, a second, faster jump can follow the first. It deals less damage. |

## Not decided

He is on the [coast](../worlds/start.world), [stays dead once defeated](SYSTEMS.md#rest-death-and-saves), keeps wounds on return and awards Fragments without item drops. The owner still decides final placement, stagger and healing.

## Look (from David's sketch)

![Great Twinned Toad sketch: the toad, Lash x2 and Jump](../concept-art/great-twinned-toad.png)

- **Body:** one round, soft belly shared by two toads, sitting low. Smooth skin with small warts and crease marks. A few short lines mark where the two bodies grew together.
- **Heads:** the higher head sits farther back and has two eyes. The lower head has one large central eye. Uneven lids hang over narrow pupils, bruised folds bunch under the eyes and the slack lips droop more on one side. Stringy drool starts inside each mouth, spills over the lower lip and swings from a fixed root.
- **Scale and color:** miniboss scale beside the hero. Deep teal skin, a pale belly, uneven olive warts and copper eyes.
- **Finish:** wet, slippery skin and glossy eyes. Iris and pupil share the same curved cornea.
- **Back:** a ridged hump arcs from one head over to the other, joining them.
- **Arms:** two thin arms splay outward, each with a long-fingered hand and round pads. A smaller arm branches from the outside of his left upper arm just above the elbow, on the viewer's right from the front. It curves down to a dangling two-fingered hand.
- **Legs:** two thick legs, one per toad, with large webbed feet, pleated between the toes.
- **Mouths:** long, thick tongues ending in a round, slightly swollen tip.
- **In flight:** the hands sweep back as the bent legs extend behind him. The feet fold up beside the belly while the hands reach forward to catch his weight.

## Combat

| Move | Counterplay and timing |
| --- | --- |
| Twin lash | At mid-range all three eyes blink twice, jaws drop and tongues swell. One randomly chosen head aims closer. Both track until the snap. Stepping inside swat range during windup doesn't cancel it. From half health the tongues linger and turn slightly for less damage. Both tongues and both phases share one hit, which can be blocked or parried. |
| Dive slam | Tracks until before the peak. Only the landing hits, through guard and parry. The phase two leap aims afresh, commits later and lands faster and slightly wider. |
| Close quarters | One shoulder draws back, then three alternating swats, one hit each. A parry stops the flurry. |
| Backward fall | A short lean, then a sudden wide crash. Hands and feet sweep well beyond the landing in three alternating strokes, with both ends left open. Only a hero who escaped the landing can take one light, blockable follow-up. He rises facing the other way. |
| Stream of flies | Flies gather as he inhales and braces. The stream widens and rises above his heads. He nearly tracks a walking hero until they pass his flank. Each wave takes a share of maximum health, and dense swarms can kill through a shield. Bites weaken with distance and time, leave you free to move and stop before the last flies vanish. He then slumps for two breaths. If he dies mid-breath, bites stop at once. |

- **Movement.** Short bounds in pursuit and on the way home. Feet and belly sit at the surface in shallows, and the model bends on ramps and draws in at banks. Movement and combat follow the walkable bed.
- **Taking hits.** Melee reaches beyond his walking footprint. His body compresses and rebounds except during lash windup. Dark blue-green blood sprays from the struck side. Partial stun drains slowly and a full bar gives the usual window.
- **Ambient flies.** Three drift without trails and never bite.

## Death

Both throats swell. The single eye closes first and the arm beneath it slips out. The higher head pushes up on the other hand and turns toward its twin, then its throat gives out and the tongue slips onto the ground. The little arm twitches once after the heads settle. He fades on the [shared boss timer](FOES.md#death-and-visibility). Captures: `toad-death.png` and `toad-death-close.png`.

## Static model in the editor

- **Object** sets scale, orientation, lift and seed. **Generator** adjusts build, heads, eyes, warts, back ridges, arms, **Mini arm**, feet and tongues.
- Hold **Rest**, **Lash**, **Crouch**, **Jump** (includes altitude) or **Land**. Play replaces the held pose and keeps shape and materials.
- Eleven parts have separate color, texture and finish. Isolation changes shared defaults. The map keeps placement overrides.
- The [motion shader](../src/toad_motion.glsl) runs in both previews. [Capture studies](../src/shot_bosses.zig) show hero scale, hop, lash and slam at play zoom.

## Code

- [Attack logic](../src/toad_ai.zig) · [Model](../src/great_twinned_toad.zig) · [Tuning](../src/foe.zig) · [Combat fixtures](../src/toad_test.zig)
- Negative `Vertex.arm` values mark motion. The integer magnitude stores the seed phase and `Motion` index, and the fraction carries placement scale. `Vertex.stem` holds a displacement or the cornea's radius vector. [toad_motion.glsl](../src/toad_motion.glsl) reads the values and packing from `motion_glsl`. Keep pair kinds odd and single kinds even.
- The [surface shader](../src/surface.vert) samples light and shadows before idle motion, so he stays aligned with his shadow as he breathes.
- The [boss meter](../src/hud_meters.zig) uses the boss flag independently of anchoring.
- His [sleep pose](../src/art.zig) uses the `night` weight from `placement.SpawnTime` at `vision.hourOf(phase)`. Check [mesh reuse](CREATURES.md#spend-detail-where-it-moves) in steady daylight.
