# How the Great Twinned Toad moves

**Both feet leave together. Both hands catch him first.** At play zoom the webbed feet go from pointing at the hero to trailing the hips. The hands make the opposite trip.

[Character and encounter](GREAT_TWINNED_TOAD.md) · [Original sketch](../concept-art/great-twinned-toad.png) · [Practice clearing](../worlds/test/test_great_twinned_toad.world)

## One leap in six frames

![Great Twinned Toad in profile, in three rows of two frames. The legs unfold behind him, tuck beside his belly, then settle after his hands.](../concept-art/great-twinned-toad-motion.png)

Read left to right across each row. The camera follows the body. Count the [photographs](https://www.preprints.org/frontend/picture/ms_xml/manuscript/e6f4e883ec96610fcf129a43f62c8dbe/preprints-167608-g004.png) from the left in either row.

| Frame | What moves | What to look for |
| --- | --- | --- |
| 1 · Load | His weight shifts back. Elbows turn out as both knees fold. | The webbing stays spread on the earth. The heads sink by different amounts. |
| 2 · Push | His chest rises and his hands sweep back as the hind legs open. | Air appears under the fingers first. The little arm swings clear of the ground. |
| 3 · Extend | The knees move back and the webbed feet trail the hips. | Look for a bend through the legs even at full push. The feet draw in behind the belly. |
| 4 · Gather | The knees swing around the flanks. The feet come up. Both hands reach past the mouths. | His back tips down toward the hero while the heads keep sight of the landing. |
| 5 · Catch | His hands take the impact. The elbows give and his chest flattens. | Look for the raised heels beside the belly while the fingers spread on the ground. |
| 6 · Settle | The rear webbing spreads on the ground and the belly rebounds. | The heads rock separately as he gets his weight back under him. |

Compare frames 1–3 with photos 4–6 for takeoff and frames 4–6 with photos 1–3 for the catch. Real toads straighten almost fully at toe-off. Bent knees and heels give the Twinned Toad's belly weight.

## What changes between moves

**Turning.** Before a bound or on the return home, one foot lifts with the opposite hand while the other pair holds. Short alternating steps settle as he lines up or crouches.

**Chase.** A short push starts a low bound. Feet sweep back together and tuck early. Knees come forward as hands reach down and plant just before the feet.

![A pursuit bound at play zoom. The webbed feet point forward at the start, trail the hips in the middle and fold forward at the catch.](../concept-art/great-twinned-toad-bound.png)

**Dive.** The long push and high arc expose the unfolding legs. The first leap commits before the peak, the faster second leap during the hang after aiming again. Each landing hits once. Rebound is harmless.

**Twin lash.** Wide feet anchor the chest as it draws back and surges forward. The heads track with different offsets until the snap. From half health the extended tongues wriggle and steer again, sharing one hit with the snap. They ripple and bunch at the lips on the harmless return.

## References to keep beside the rig

- [American and Fowler's toads, photo sequence](https://www.preprints.org/frontend/picture/ms_xml/manuscript/e6f4e883ec96610fcf129a43f62c8dbe/preprints-167608-g004.png) · [Figure 4 and caption](https://www.preprints.org/manuscript/202507.0990). This review preprint reproduces the cycle from Reilly and colleagues. Start at the far right for toe-off, then wrap back to the far left for flight. Look at how far the toes trail the hips, then how high they stay when the hands touch.
- [Reilly and colleagues, *Conquering the world in leaps and bounds*](https://besjournals.onlinelibrary.wiley.com/doi/10.1111/1365-2435.12414). Compare Figure 1 and Video S1 with Figure 2 and Video S2. In a single hop, the hands absorb the first impact and the hindquarters settle afterward. In a continuous bound the feet accept the load in time for another push. Use the first for the slam and the second for pursuit.
- [Astley and Roberts, *The mechanics of elastic loading and recoil in anuran jumping*](https://blogs.uakron.edu/astleylab/wp-content/uploads/sites/1471/2018/10/Astley-Roberts-2014-The-Mechanics-of-Elastic-Loading-and-Recoil-In-Anuran-Jumping.pdf). Follow the joint traces around takeoff. The slower loading phase and quick ankle release inform the rhythm of the crouch and kick.
- [Noel and colleagues, *Frogs use a viscoelastic tongue and non-Newtonian saliva to catch prey*, Figure 1](https://hu.gatech.edu/wp-content/uploads/2017/02/Hu17-frog.pdf#page=2). Watch the tongue change shape between projection and retraction. The two independent aim points and the extra ripple are specific to this creature.

## Checking a change

Use the [shot fixture](../src/shot_bosses.zig) to compare `hop-motion.png`, `slam-motion.png` and `lash-motion.png` at play zoom. Check `slam-profile.png` for the order of the joints. The [rig](../src/great_twinned_toad.zig) tests both sides for extension, foot direction, hand contact and planted feet. The [combat fixtures](../src/toad_test.zig) check the mesh against the floor and sight bounds through the motion, as well as tracking, misses and the dodge window. [Combat timing](../src/foe.zig) and [movement](../src/toad_ai.zig) drive the live encounter.
