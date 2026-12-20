# Foes

Start with [Creature models and animation](CREATURES.md) for the play view, rig and motion studies. For a boss, read [Bosses](BOSSES.md) too.

## Adding a foe

1. Register spawn, family and split descendants in [`foe_kind.zig`](../src/foe_kind.zig) for shared slot accounting. Placeable foes need matching `world.Kind` and `wardrobe.Model` tags plus a `foe_kind.placeable` entry in palette order for the arena, **Units** and viewer.
2. Set reach, windup and contact zones in [`foe.zig`](../src/foe.zig). Put pursuit and attack choices in `foe_ai.zig`. The game tick checks contact and applies damage and effects. Custom movement modules like the [Centipede’s](../src/centipede_ai.zig) return hits and tremors to the tick.
3. Register Look parts in `wardrobe.zig`. Shared poses can have distinct materials, as with the Regal Slime.
4. Define `Pose`, `bounds` and `dress`. Register in `figure_pose.FoePose` and `art.Actors.prepare`. `Foe.marks` supplies health-bar and lock heights. [Picking](../src/pick.zig) uses these marks unless a Toad pose supplies bounds. [Projectiles](../src/projectile.zig) fall back to marks when contacts lack height spans.
5. Register death and fast swings, test the model, [capture visuals and benchmark significant draw costs](VERIFY.md#game-captures-and-timing), then add tells to the [foe table](../README.md#foe-guide).

## Shape and combat

The steep [play camera](../src/play_camera.zig) foreshortens upright parts. Spread the silhouette, tilt faces and flat details up and thicken narrow parts until readable. Judge play zoom with the hero on all four sides before checking close-ups.

Use broad, flat paper facets and derive stable variation from `Fitting` or `Foe.fate`. Keep `dress` local to its meshes for concurrent posing. In [`FoePose.meshLook`](../src/figure_pose.zig), keep the flags from `art.Actors.look` that affect this mesh. The Toad uses the hit flash flag and carries each tell in the pose itself. Test mesh bounds and ground contact.

Match tells, poses and collision. Share posed contact geometry with simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones, as in the golem slam and sweep tests. Use the configured `fluid` for impact particles and stains.

Use `appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `foeSwing` and sample the striking edge in `foeEdges`. Verify the trail follows the edge and fades at both ends. [Trails](../src/effects_art.zig) · [Actor poses](../src/figure_pose.zig)

## Idle motion

[Placement AI](MAP_EDITOR.md#foe-ai) sets the wait behavior. **Idle junkyard dog** alternates pauses and short walks near home using separate randomness from combat. Obstacles and elevation changes end a walk. Detection interrupts either phase. Regal Slimes stop to heal. **Idle** holds ambushes in place, as in the first cave. **Idle neutral** requires a hit even on return, as for the Toad. [Wandering and pursuit](../src/foe_ai.zig)

Pibs shift their weight, glance around and try the knife while their feet stay planted. Mold and Regal Slimes flatten and occasionally ripple. The Regal Slime's crystal glows softly at rest. Caustic Bloats shut their eye and drift around their resting spot, then open the eye when they spot the hero. Mud Golems scan side to side with a tilted head. Spine Spitters tuck into their shells and extend as they wake. The animation blends out as foes become active.

At night, idle Pibs and Spine Spitters stop wandering. Pibs sit with ears and knife lowered. Spitters withdraw fully. Approaching within sight at close range wakes them unless **Idle neutral** requires a hit. Dawn restores detection and wandering. Nightfall leaves combat alone.

Hero hits start pursuit beyond detection range, wake sleepers and turn returning foes around. This includes arrows, Firebolt and Arc. Territory limits still apply.

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose where needed. Fade marks, settle idle motion and use `corpseHold` and `corpseShown` for bodies that remain. Test ground contact, bounds and settling across fates.

Mother Lantern and the Great Twinned Toad share [`boss_hold` and `boss_fade`](../src/foe.zig). Measure the hold from the killing blow. The final pose can settle and collision can end while the body is still visible. Check each event separately, then check the body and shadow halfway through the fade.

Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the additional fade on health bars and lock-on marks. Cull at zero and use faded-foe layers for partial visibility. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range until solid cover hides it. Check intermediate opacity in both directions, including effects such as the Regal Slime's healing pulse. [Faded-foe layers](../src/foe_layers.zig) · [Verification](VERIFY.md)

### Larva

Two glossy wing cases meet along a narrow seam on the larva’s back. Each has a fine, forked vein. The wings part to reveal a bright strip as the larva draws back to bite, then close as its jaws snap shut. [Larva poses](../src/larva.zig)

### Twinned Centipede

The leading head traces S-curves and the joints follow. Blockage or a clear bite at the other end can reverse the lead. For a bite, the head withdraws, raises and spreads its pincers, then thrusts and snaps. For a charge, both ends draw in, the middle arches and the legs tuck. It accelerates along a committed heading and slows into recovery. Contact follows the jaws.

| Dive | Behavior |
| --- | --- |
| Spawn and return | Starts buried and erupts on approach. Dives again at home. A hit during the return dive restarts pursuit without healing or spending a charge. |
| Escape | If reversing fails, it can steer off its arc. If still trapped, it resurfaces on clear ground near its route without eruption damage or a healing charge. |
| Healing | When hurt during chase, recovery or stagger, it can heal a fixed amount and tunnel after the hero. Charges are limited per spawn. Cooldown begins on surfacing. |

Alternating [leg strokes](../src/twinned_centipede.zig) throw dust and clods until submerged. Dust traces tunnels and marks eruption range. Shallows use spray and ripples. Solid cover stops eruptions. Guard and parry fail. Sink controls drawing and `Foe.buried`, which disables contacts, marks and lock-on. [Burrow effects](../src/centipede_ai.zig)

If slain mid-burrow, it rises before splitting. Each half crawls behind its own head, then curls, rolls onto its side and sinks as it fades. Place it from **Units** or load [the practice map](../worlds/test_twinned_centipede.world).
