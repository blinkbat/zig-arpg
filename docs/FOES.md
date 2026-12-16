# Foes

## Adding a foe

1. Register the spawn, family and split descendants in `foe_kind.zig` so the editor and arena reserve the same slots. For placeable foes, add matching `world.Kind` and `wardrobe.Model` tags and list the kind in `foe_kind.placeable` in palette order. The arena, **Units** palette and model viewer derive entries from these tags.
2. Define tuning and named blows in `foe.zig`, with reach, windup time and a contact zone for each blow. Use `foe_ai.zig` for pursuit and attack decisions. The game tick checks contact and applies damage and effects.
3. Register Look parts in `wardrobe.zig`. Shared poses can use distinct materials, as with the Regal Slime.
4. Define `Pose`, `bounds` and `dress` in the model file. Register the pose in `figure_pose.FoePose` and select it in `art.Actors.prepare`. Expose health-bar and lock-on heights through `Foe.marks`. Picking and projectile contact use the same marks for height bounds.
5. Register death and fast swings, add model tests, capture new visuals, benchmark significant draw costs and add a row to the README foe table describing what to watch for. [Spawn registry](../src/foe_kind.zig) · [Foe tuning](../src/foe.zig) · [Foe table](../README.md#combat-and-exploration)

## Shape and combat

Use broad, flat paper facets and derive stable variation from `Fitting` or `Foe.fate`. Keep `dress` local to its meshes for concurrent posing. Pass hit flash and tell flags from `art.Actors.look` through the drawing interface. Test mesh bounds and ground contact.

Match tells, poses and collision. Share posed contact geometry with simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones, as in the golem slam and sweep tests. Use the configured `fluid` for impact particles and stains.

Use `appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `foeSwing` and sample the striking edge in `foeEdges`. Verify the trail follows the edge and fades at both ends. [Trails](../src/effects_art.zig) · [Actor poses](../src/figure_pose.zig)

## Idle motion

Pibs shift their weight, glance around and try the knife while their feet stay planted. Mold and Regal Slimes flatten and occasionally ripple. The Regal Slime's crystal glows softly at rest. Caustic Bloats shut their eye and drift around their resting spot, then open the eye when they spot the hero. Mud Golems scan side to side with a tilted head. Spine Spitters tuck into their shells and extend as they wake. The animation blends out as foes become active.

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose where needed. Fade marks, settle idle motion and use `corpseHold` and `corpseShown` for bodies that remain. Test ground contact, bounds and settling across fates.

Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the additional fade on health bars and lock-on marks. Cull at zero and use faded-foe layers for partial visibility. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range until solid cover hides it. Check intermediate opacity in both directions, including effects such as the Regal Slime's healing pulse. [Faded-foe layers](../src/foe_layers.zig) · [Verification](VERIFY.md)

### Twinned Centipede

The leading head traces tight S-curves and the joints follow. It can switch ends when blocked or when the other head has a clear bite. A bite raises and holds open pincers before the snap, and a lunge lowers the shell and tucks the legs before committing to a heading. Contact follows the posed jaws while they close.

If reversing fails, it can steer off its usual arc. When it stays boxed in, it dives and rises on clear ground near its route. An escape dive deals no eruption damage and uses no healing charge.

It starts buried and erupts on approach. It burrows again when it finishes returning to its resting area. When hurt, it can dive from chase, recovery or stagger to heal a fixed amount and tunnel after the hero. Healing dives are capped per spawn, and their cooldown starts once it surfaces. Dust traces the burrow and marks the eruption radius on dry ground, and spray and ripples do so in shallows. Guard and parry fail against the eruption, while solid cover stops the hit. Sink controls drawing and `Foe.buried`, which disables contacts, marks and lock-on.

If slain mid-burrow, it rises before splitting. Each half crawls behind its own head, then curls, rolls onto its side and sinks as it fades. Place it from **Units** or load `test_twinned_centipede`.
