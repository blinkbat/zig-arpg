# Foes

## Adding a foe

1. Register the spawn, family and split descendants in `foe_kind.zig` so the editor and arena reserve the same slots. For placeable foes, add matching `world.Kind` and `wardrobe.Model` tags and list the kind in `foe_kind.placeable` in palette order. The arena, **Units** palette and model viewer derive entries from these tags.
2. Define tuning and named blows in `foe.zig`, with reach, windup time and a contact zone for each blow. Use `foe_ai.zig` for pursuit and attack decisions. The game tick checks contact for each attack and applies damage and effects in order.
3. Register Look parts in `wardrobe.zig`. Shared poses can use distinct materials, as with the Regal Slime.
4. Define `Pose`, `bounds` and `dress` in the model file. Register the pose in `art.FoePose` and select it in `art.Actors.prepare`. Expose health-bar and lock-on heights through `Foe.marks`. Picking and projectile contact use the same marks for height bounds.
5. Register death and fast swings, add model tests, capture new visuals, benchmark significant draw costs and add a row to the README foe table describing what to watch for. [Spawn registry](../src/foe_kind.zig) · [Foe tuning](../src/foe.zig) · [Foe table](../README.md#combat-and-exploration)

## Shape and combat

Use broad, flat paper facets and derive stable variation from `Fitting` or `Foe.fate`. Keep `dress` local to its meshes for concurrent posing. Pass hit flash and tell flags from `art.Actors.look` through the drawing interface. Test mesh bounds and ground contact.

Match tells, poses and collision. Share posed contact geometry with simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones, as in the golem slam and sweep tests. Use the configured `fluid` for impact particles and stains.

Use `art.appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `art.foeSwing` and sample the striking edge in `art.foeEdges`. Verify the trail follows the edge and fades at both ends. [Actor poses and effects](../src/art.zig)

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose where needed. Fade marks, settle idle motion and use `corpseHold` and `corpseShown` for bodies that remain. Test ground contact, bounds and settling across fates.

The bloat ruptures into gas. Slimes blubber and spit goo at full opacity, then sink and fade. Airborne goo has its own lifetime and leaves irregular stains. The Spine Spitter leaves a narrow, fading crawl trail.

Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the additional fade on health bars and lock-on marks. Cull at zero and use faded-foe layers for partial visibility. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range. It fades with distance and solid cover hides it. Check intermediate opacity during fades in both directions, including effects such as the Regal Slime's healing pulse. [Foe rendering](../src/lighting.zig) · [Verification](VERIFY.md)

### Twinned Centipede

The leading head traces tight S-curves along alternating elliptical arcs and the joints follow. It can switch ends when blocked or when the other head has a clear bite. A regular bite raises and holds its open pincers before the snap. The centipede lowers its shell and tucks its legs before lunging along a committed heading. Contact follows the posed jaws during the closing part of either attack. The moving pincer edges leave trails. Bites build toward a bleeding wound with heartbeat spurts.

It starts buried and erupts on approach. Below 60% health, it can dive from chase, recovery or stagger, heal a fixed amount and tunnel after the hero under a dust trail. Each spawn gets at most two healing dives, with a 10-second cooldown starting each time it fully surfaces. A dust ring marks the eruption radius. Guard and parry fail against the eruption, while solid cover stops the hit. The centipede bursts out heads first in a V, throws rocks, then unfolds. Sink controls drawing and `Foe.buried`, which disables contacts, marks and lock-on.

Struck segments ooze pale green hemolymph. If slain mid-burrow, it rises before splitting. Its eyes glow and dim as it dies, and the split sprays from the break. Each half crawls behind its own head, leaving ooze, then tucks its legs, curls, rolls onto its side belly inward, and sinks as it fades. Place it from **Units** or load `test_twinned_centipede`.
