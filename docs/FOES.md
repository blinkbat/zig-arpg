# Foes

Start with [Creature models and animation](CREATURES.md) for the play view, rig and motion studies. For a boss, read [Bosses](BOSSES.md) too.

## Adding a foe

1. Register the spawn, family and split descendants in `foe_kind.zig` so the editor and arena reserve the same slots. For placeable foes, add matching `world.Kind` and `wardrobe.Model` tags and list the kind in `foe_kind.placeable` in palette order. The arena, **Units** palette and model viewer derive entries from these tags.
2. Define tuning and named blows in `foe.zig`, with reach, windup time and a contact zone for each blow. Use `foe_ai.zig` for pursuit and attack decisions. The game tick checks contact and applies damage and effects. A foe with its own movement and contact, like the Twinned Centipede, gets its own module that returns hits and tremors for the game tick to apply. [Centipede behavior](../src/centipede_ai.zig)
3. Register Look parts in `wardrobe.zig`. Shared poses can use distinct materials, as with the Regal Slime.
4. Define `Pose`, `bounds` and `dress` in the model file. Register the pose in `figure_pose.FoePose` and select it in `art.Actors.prepare`. Expose health-bar and lock-on heights through `Foe.marks`. [Editor picking](../src/pick.zig) normally uses those marks, but an explicit Toad pose uses its pose bounds. [Projectiles](../src/projectile.zig) use each contact's height span when present and fall back to the marks.
5. Register death and fast swings, add model tests, [capture new visuals and benchmark significant draw costs](VERIFY.md#game-captures-and-timing) and add a row to the README foe table describing what to watch for. [Spawn registry](../src/foe_kind.zig) · [Foe tuning](../src/foe.zig) · [Foe table](../README.md#foe-guide)

## Shape and combat

Design each foe for the play view. The camera looks down steeply, so upright necks, horns and tails foreshorten and a head can hide the body under it. Spread the silhouette sideways, tilt faces and flat details up toward the camera, and keep thin parts thick enough to read at play zoom. Capture it from the play camera with the hero on all four sides and judge those images before the close-up. [Play camera](../src/play_camera.zig)

Use broad, flat paper facets and derive stable variation from `Fitting` or `Foe.fate`. Keep `dress` local to its meshes for concurrent posing. In [`FoePose.meshLook`](../src/figure_pose.zig), keep the flags from `art.Actors.look` that affect this mesh. The Toad uses the hit flash flag and carries each tell in the pose itself. Test mesh bounds and ground contact.

Match tells, poses and collision. Share posed contact geometry with simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones, as in the golem slam and sweep tests. Use the configured `fluid` for impact particles and stains.

Use `appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `foeSwing` and sample the striking edge in `foeEdges`. Verify the trail follows the edge and fades at both ends. [Trails](../src/effects_art.zig) · [Actor poses](../src/figure_pose.zig)

## Idle motion

Pibs shift their weight, glance around and try the knife while their feet stay planted. Mold and Regal Slimes flatten and occasionally ripple. The Regal Slime's crystal glows softly at rest. Caustic Bloats shut their eye and drift around their resting spot, then open the eye when they spot the hero. Mud Golems scan side to side with a tilted head. Spine Spitters tuck into their shells and extend as they wake. The animation blends out as foes become active.

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose where needed. Fade marks, settle idle motion and use `corpseHold` and `corpseShown` for bodies that remain. Test ground contact, bounds and settling across fates.

Mother Lantern and the Great Twinned Toad share [`boss_hold` and `boss_fade`](../src/foe.zig). Measure the hold from the killing blow. The final pose can settle and collision can end while the body is still visible. Check each event separately, then check the body and shadow halfway through the fade.

Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the additional fade on health bars and lock-on marks. Cull at zero and use faded-foe layers for partial visibility. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range until solid cover hides it. Check intermediate opacity in both directions, including effects such as the Regal Slime's healing pulse. [Faded-foe layers](../src/foe_layers.zig) · [Verification](VERIFY.md)

### Larva

Two glossy wing cases meet along a narrow seam on the larva’s back. Each has a fine, forked vein. The wings part to reveal a bright strip as the larva draws back to bite, then close as its jaws snap shut. [Larva poses](../src/larva.zig)

### Twinned Centipede

The leading head traces tight S-curves and the joints follow. It can switch ends when blocked or when the other head has a clear bite. A biting head pulls back, raises and spreads its pincers, then thrusts forward as they snap shut. To charge, the centipede draws both ends inward, arches its middle and tucks its legs. It pushes off along its committed heading, accelerates through the snap and slows into recovery. Contact follows the posed jaws.

If reversing fails, it can steer off its usual arc. When it stays boxed in, it dives and rises on clear ground near its route. An escape dive deals no eruption damage and uses no healing charge.

It starts buried and erupts on approach. It burrows again when it finishes returning to its resting area. When hurt, it can dive from chase, recovery or stagger to heal a fixed amount and tunnel after the hero. Healing dives are capped per spawn, and their cooldown starts once it surfaces. Dust traces the burrow and marks the eruption radius on dry ground, and spray and ripples do so in shallows. Guard and parry fail against the eruption, while solid cover stops the hit. Sink controls drawing and `Foe.buried`, which disables contacts, marks and lock-on.

If slain mid-burrow, it rises before splitting. Each half crawls behind its own head, then curls, rolls onto its side and sinks as it fades. Place it from **Units** or load [the practice map](../worlds/test_twinned_centipede.world).
