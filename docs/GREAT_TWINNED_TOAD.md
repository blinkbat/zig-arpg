# Amphis, Great Twinned Toad

A field miniboss with two toads grown into one body. Place him from **Units** or load [the practice clearing](../worlds/test/test_great_twinned_toad.world). Strike him to start the fight.

Sections marked **Agreed** record the owner's decisions, so ask before changing them.

[Feeling and discovery](DISCOVERY.md) · [Bosses](BOSSES.md) · [Foes](FOES.md) · [Verification](VERIFY.md)

## Concept (Agreed)

Twinning links him to the [Twinned Centipede](FOES.md#twinned-centipede). Leave the mutation’s origin to the owner. Keep it off screen.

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

## Combat

[Fight design](BOSSES.md#what-the-toad-teaches) · [Six-frame leap and photographic references](TOAD_MOTION.md)

He pursues and returns home in short bounds. His heads move out of step as he dips, kicks off, tucks his feet and lands.

His feet and belly sit at the surface in shallows. The model bends uphill on ramps and draws in at steep banks. His movement and combat still follow the walkable bed.

**Twin lash.** At mid-range, all three eyes blink twice together. Jaws drop and tongues swell. One randomly chosen head aims closer. Both track with separate offsets until the snap. If you step inside swat range during windup, both tongues still shoot past their lips and can catch you on the way out.

From half health the tongues linger, wriggle and turn slightly toward a hero in front. This deals less damage than the snap. Both tongues and both phases share one blockable, parryable hit. Retraction is harmless.

**Dive slam.** He crouches, launches and tracks until before the peak. Only landing hits, through guard and parry. In phase two he can spring back up after a short recoil. He aims afresh, commits later and lands faster with a slightly wider impact. He flattens and rebounds after the last landing.

**Close quarters.** He plants his feet, draws one shoulder back and lifts an open hand. Then he twists into three alternating swats. Each sweep can hit once. A parry stops the flurry.

**Backward fall.** A short lean warns of a sudden, wide crash onto his back. His hands and webbed feet sweep well beyond the landing area in three alternating strokes. Both ends stay open during the thrashing. Only a hero who escaped the landing can take one light, blockable follow-up. He tucks and rolls upright facing the other way.

**Stream of flies.** Flies gather as he inhales. He braces wide and low. Both mouths spray three sizes of flies in a widening stream that rises above his heads. Low flies have darker wings.

He nearly tracks a walking hero across the far end until they pass his flank or the stream fades. Each wave takes a share of maximum health. Dense swarms can kill through a shield. Bites weaken with distance and time, leave you free to move and stop before the last flies vanish.

Circle behind early for time to attack. He slumps onto his hands, takes two breaths and pushes upright before attacking again. If he dies mid-breath, bites stop immediately. Flies around his mouths fade and those already in flight drift away as they fade. Three ambient flies drift without trails and never bite.

**Taking hits.** Melee reaches beyond his walking footprint. His body compresses and rebounds except during lash windup. Dark blue-green blood sprays from the struck side, wider for heavy hits, and spatters the ground. Partial stun drains slowly. A full bar gives the usual stun window.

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

Set scale, orientation, lift and seed in **Object**. **Generator** adjusts build, heads, eyes, warts, back ridges, arms, feet and tongues. Hold **Rest**, **Lash**, **Crouch**, **Jump** or **Land**. Jump includes altitude. Lash exposes both tongues.

Edit color, texture and finish independently on eleven parts. Isolation changes shared defaults. The map keeps placement overrides. Play replaces the held pose with the combat rig, preserving shape and materials.

The [motion shader](../src/toad_motion.glsl) runs in both previews. Drool sways in every pose. At rest the belly breathes, the heads bob, blink and gulp independently, and the small arm twitches. [Capture studies](../src/shot_bosses.zig) show hero scale, hop, lash and slam at play zoom.

## Not decided

He is on the [coast](../worlds/start.world), uses normal foe respawn rules, keeps wounds on return and awards Fragments without item drops. The owner still decides final placement, stagger, healing and persistence.

## Code

The model uses negative `Vertex.arm` values for motion. The integer magnitude stores the seed phase and the `Motion` index. The fraction carries placement scale. `Vertex.stem` holds a displacement or the radius vector of the cornea. [toad_motion.glsl](../src/toad_motion.glsl) reads the `Motion` values and packing from `motion_glsl`. Pair kinds stay odd and single kinds even. The world and preview use the same motion. The [surface shader](../src/surface.vert) samples light and shadows before applying idle motion so the toad stays aligned with his shadow as he breathes.

- The [boss meter](../src/hud_meters.zig) uses the boss flag independently of anchoring. The toad can move and the meter fades as he retreats or gets too far away.
- His [sleep pose](../src/art.zig) uses the `night` weight from `placement.SpawnTime` at `vision.hourOf(phase)`. He stays present as he falls asleep. Check [mesh reuse](CREATURES.md#spend-detail-where-it-moves) in steady daylight.
