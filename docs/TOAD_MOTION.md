# How the Great Twinned Toad moves

[Character and encounter](GREAT_TWINNED_TOAD.md) · [Original sketch](../concept-art/great-twinned-toad.png) · [Practice clearing](../worlds/test/test_great_twinned_toad.world)

## Rules

- Both feet leave together. Both hands catch him first, while the heels are still high.
- Keep knees and heels bent at full push. Real toads straighten almost fully, but the bend gives his belly weight.
- **Turning.** Before a bound or on the way home, one foot lifts with the opposite hand while the other pair holds. Short alternating steps settle as he lines up or crouches.
- **Chase.** A short push starts a low bound. Feet sweep back together and tuck early. Hands plant just before the feet.
- **Dive.** A long push and high arc. The first leap commits before the peak. The faster second leap aims again and commits during the hang. Each landing hits once. Rebound is harmless.
- **Twin lash.** Wide feet anchor the chest as it draws back and surges forward. The heads track with different offsets until the snap. From half health the extended tongues wriggle and steer again, sharing one hit with the snap. They ripple and bunch at the lips on the harmless return.

## Checking a change

- Compare `hop-motion.png`, `slam-motion.png` and `lash-motion.png` at play zoom, and `slam-profile.png` for the order of the joints. [Shot fixture](../src/shot_bosses.zig)
- The [rig](../src/great_twinned_toad.zig) tests both sides for extension, foot direction, hand contact and planted feet.
- The [combat fixtures](../src/toad_test.zig) check the mesh against floor and sight bounds, tracking, misses and the dodge window.
- [Combat timing](../src/foe.zig) and [movement](../src/toad_ai.zig) drive the live encounter.

## One leap in six frames

![Great Twinned Toad in profile, in three rows of two frames. The legs unfold behind him, tuck beside his belly, then settle after his hands.](../concept-art/great-twinned-toad-motion.png)

Read left to right across each row.

| Frame | What moves | What to look for |
| --- | --- | --- |
| 1 · Load | Weight shifts back. Elbows turn out as both knees fold. | Webbing stays spread on the earth. The heads sink by different amounts. |
| 2 · Push | The chest rises and the hands sweep back as the hind legs open. | Air appears under the fingers first. The little arm clears the ground. |
| 3 · Extend | The knees move back and the webbed feet trail the hips. | The legs stay bent. The feet draw in behind the belly. |
| 4 · Gather | The knees swing around the flanks. The feet come up. Both hands reach past the mouths. | The back tips toward the hero while the heads keep sight of the landing. |
| 5 · Catch | The hands take the impact. The elbows give and the chest flattens. | Raised heels beside the belly while the fingers spread. |
| 6 · Settle | The rear webbing spreads and the belly rebounds. | The heads rock separately as he gets his weight back. |

![A pursuit bound at play zoom. The webbed feet point forward at the start, trail the hips in the middle and fold forward at the catch.](../concept-art/great-twinned-toad-bound.png)

## References

- [American and Fowler's toads, photo sequence](https://www.preprints.org/frontend/picture/ms_xml/manuscript/e6f4e883ec96610fcf129a43f62c8dbe/preprints-167608-g004.png) · [Figure 4 and caption](https://www.preprints.org/manuscript/202507.0990). Counting photos from the left in either row, compare frames 1–3 with photos 4–6 for takeoff and frames 4–6 with photos 1–3 for the catch.
- [Reilly and colleagues, *Conquering the world in leaps and bounds*](https://besjournals.onlinelibrary.wiley.com/doi/10.1111/1365-2435.12414). Use the single hop (Figure 1, Video S1) for the slam, where the hands absorb the impact and the hindquarters settle afterward. Use the continuous bound (Figure 2, Video S2) for pursuit, where the feet accept the load in time for another push.
- [Astley and Roberts, *The mechanics of elastic loading and recoil in anuran jumping*](https://blogs.uakron.edu/astleylab/wp-content/uploads/sites/1471/2018/10/Astley-Roberts-2014-The-Mechanics-of-Elastic-Loading-and-Recoil-In-Anuran-Jumping.pdf). Slow loading and a quick ankle release set the rhythm of the crouch and kick.
- [Noel and colleagues, *Frogs use a viscoelastic tongue and non-Newtonian saliva to catch prey*, Figure 1](https://hu.gatech.edu/wp-content/uploads/2017/02/Hu17-frog.pdf#page=2). The tongue changes shape between projection and retraction. The two aim points and the extra ripple are his own.
