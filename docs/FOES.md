# Foes

Start with [Creature models and animation](CREATURES.md) for the play view, rig and motion studies. For a boss, read [Bosses](BOSSES.md) too.

## Adding a foe

1. Register spawn, family and split descendants in [`foe_kind.zig`](../src/foe_kind.zig) for shared slot accounting. Placeable foes need matching `placement.Kind` and `wardrobe.Model` tags plus a `foe_kind.placeable` entry in palette order for the arena, **Units** and viewer.
2. Set reach, windup and contact zones in [`foe.zig`](../src/foe.zig). Keep shared pursuit and attack choices in [`foe_ai.zig`](../src/foe_ai.zig). Put creature-specific movement and contact checks in the creature module. Return hits, tremors and other outcomes to the game tick to apply. Give the foe a `foe_kind.Behavior` tag and handle it in every phase of [`game_foes.zig`](../src/game_foes.zig) and [`game_attack.zig`](../src/game_attack.zig). Their switches name every tag, so a missed phase fails to compile.
3. Register Look parts in `wardrobe.zig`. Shared poses can have distinct materials, as with the Regal Slime.
4. Define `Pose`, `bounds` and `dress`. Register in `figure_pose.FoePose` and `art.Actors.prepare`. `Foe.marks` supplies health-bar and lock heights. [Picking](../src/pick.zig) uses these marks unless a Toad pose supplies bounds. [Projectiles](../src/projectile.zig) fall back to marks when contacts lack height spans.
5. Register death and fast swings, test the model, [capture visuals and benchmark significant draw costs](VERIFY.md#game-captures-and-timing), then add tells to the [foe table](../README.md#foe-guide).

## Shape and combat

Use [Humanoid locomotion and weapon use](HUMANOIDS.md) when rigging a fighter. It covers distance-driven steps, stance, weapon carry, grips and collision.

The steep [play camera](../src/play_camera.zig) foreshortens upright parts. Spread the silhouette, tilt faces and flat details up and thicken narrow parts until readable. Judge play zoom with the hero on all four sides before checking close-ups.

Use broad, flat paper facets and derive stable variation from `Fitting` or `Foe.fate`. Keep `dress` local to its meshes for concurrent posing. In [`FoePose.meshLook`](../src/figure_pose.zig), keep the flags from `art.Actors.look` that affect this mesh. The Toad uses the hit flash flag and carries each tell in the pose itself. Test mesh bounds and ground contact.

Match tells, poses and collision. Share posed contact geometry with simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones, as in the golem slam and sweep tests. Use the configured `fluid` for impact particles and stains.

[Arrows and Firebolts](../src/projectile.zig) check for solid cover between the impact point and the center of each body part at the same height. A closed gate shields a foe even when its hitbox extends through the gate.

Use `appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `foeSwing` and sample the striking edge in `foeEdges`. Verify the trail follows the edge and fades at both ends. [Trails](../src/effects_art.zig) · [Actor poses](../src/figure_pose.zig)

Keep [poise and stun](SYSTEMS.md#poise-and-stun) separate. `Foe.poise` tracks recent damage for a brief interruption. [`Tuning.poise`](../src/foe.zig) sets the base threshold for the visible stun bar. Test both outcomes during windup and recovery.

## Idle motion

[Placement AI](MAP_EDITOR.md#foe-ai) sets the wait behavior. **Idle junkyard dog** alternates pauses and short walks near home using separate randomness from combat. Obstacles and elevation changes end a walk. Detection interrupts either phase. Regal Slimes stop to heal. **Idle** holds ambushes in place, as in the first cave. **Idle neutral** requires a hit even on return, as for the Toad. [Wandering and pursuit](../src/foe_ai.zig)

Pibs shift their weight, glance around and try the knife while their feet stay planted. Mold and Regal Slimes flatten and occasionally ripple. The Regal Slime's crystal glows softly at rest. Caustic Bloats shut their eye and drift around their resting spot, then open the eye when they spot the hero. Mud Golems scan side to side with a tilted head. Spine Spitters tuck into their shells and extend as they wake. The animation blends out as foes become active.

At night, idle Pibs and Spine Spitters stop wandering. Pibs sit with ears and knife lowered. Spitters withdraw fully. Approaching within sight at close range wakes them unless **Idle neutral** requires a hit. Dawn restores detection and wandering. Nightfall leaves combat alone.

Hero hits start pursuit beyond detection range, wake sleepers and turn returning foes around. This includes arrows, Firebolt and Arc. Territory limits still apply.

## Death and visibility

`Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose where needed. Fade marks, settle idle motion and use `corpseHold` and `corpseShown` for bodies that remain. Test ground contact, bounds and settling across fates.

Mother Lantern and the Great Twinned Toad share [`boss_hold` and `boss_fade`](../src/foe.zig). The Fungal Warden sets his own because his cap has to fall first. Measure the hold from the killing blow. The final pose can settle and collision can end while the body is still visible. Check each event separately, then check the body and shadow halfway through the fade.

Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the additional fade on health bars and lock-on marks. Cull at zero and use faded-foe layers for partial visibility. Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range until solid cover hides it. Check intermediate opacity in both directions, including effects such as the Regal Slime's healing pulse. [Faded-foe layers](../src/foe_layers.zig) · [Verification](VERIFY.md)

## Individual foes

For the bosses, see [Amphis, Great Twinned Toad](GREAT_TWINNED_TOAD.md), [Neruj, Fungal Warden](FUNGAL_WARDEN.md) and [Ljósa, Mother Lantern](MOTHER_LANTERN.md).

### Murkwater Corruptor

Place **Units → Murkwater Corruptor** in [murkwater shallows](WATER.md) or open [the test pool](../worlds/test/test_corruptor.world). **Skin** and **Bulbs** have separate Look controls. The [corruptor](../src/corruptor.zig) stays rooted and pumps even when the hero is far away.

Its lopsided body sags over six thin, crooked legs. Two bulbs have burst and weep down the hide. The rest droop and throb out of step.

As the bulbs swell, they light the surrounding water. Roots in murkwater splash as a ring of gas and flecks travels outward. Only the moving band deals damage and builds poison. Each pulse can hit once. Solid cover shields the hero. Stunning it stops the damage while the glow and gas fade.

Defeating it leaves a dim, slack body in place until foes reset. The map determines the extent of the murkwater, which stays poisonous.

### Mimic

Place **Units → Mimic** with its latch facing the approach. The closed [Mimic](../src/mimic.zig) uses the [chest](../src/chest.zig) mesh, Wood and Trim, and the same front interaction as a chest. It stays still and cannot be hit or locked onto until the hero uses **Open chest**. The isolated viewer and **Fight** show the awakened creature.

The lid sometimes cracks open just enough for the eyes to peek out. Opening the chest makes it pulse and swell. Tentacles slide out at the sides and back before the lid snaps up. The boards warp, crack and take on a violet tint as splinters fly. The placement seed controls the timing of the peek and the number and movement of the rear tentacles.

The Mimic rocks onto its back edge and pitches forward into a low hop. Dust kicks out to either side on landing, or water splashes in the shallows. The rear tentacles curl in waves from base to tip and stream back in flight. At range it whips one arm across the hero, then the other. Each arm thins as it shoots out and bunches in a ripple as it recoils. Each swing can hit once.

Up close the Mimic lifts its lid for a heavy bite. It can follow the bite with a grab or reach for the hero just outside biting distance. If both attacks are recharging at biting distance, it waits. Both arms draw back together for a grab and the Mimic turns to follow the hero until it commits. A successful grab lifts and squeezes the hero. Nearby foes give the pair room and the hero takes only the squeeze damage until released. Breaking the Mimic’s poise, stunning it or killing it ends the hold.

When it loses interest it folds back into a chest where it stopped and faces its original direction. Hitting it as it folds makes it swell open again. Defeating it awards Fragments. Resetting foes restores the original placement and disguise.

### Fire Imp

Choose **Units → Fire Imp** to place an imp on the map. The [model](../src/fire_imp.zig) tosses the flame between its claws, catches it and looks around. Its tail moves continuously and its wings twitch independently. Skin, horns and wings have separate materials. Choose **Fight** to face it in the editor arena.

The imp approaches in broad steps, turning its shoulders against its stride. Its elbows follow the moving hands as it cups and releases the flame. At close range the free claw cuts three times. Each cut can miss, be blocked or be parried. A parry ends the combo. When pressed after a combo, the imp can jump backward and beat its wings twice to gain distance.

At medium range the imp draws the flame to its mouth, sweeps both arms back and breathes fire in a fixed direction. Standing in the stream costs health and builds burning. When the imp stops blowing or is interrupted, the last flames drift away harmlessly. At long range it draws the orb outside its shoulder, drives the elbow forward and rolls the claw over the orb on release. The fireball scatters sparks on each bounce and sputters out on impact or at the end of its flight. An unblocked hit deals damage and builds burning.

[`fire_imp.advance`](../src/fire_imp.zig) moves the imp and checks contact against the posed claw, flame and breath stream. Breath contact builds burning even on ticks with zero whole damage. [`game_foes.impAttack`](../src/game_foes.zig) applies hits, burning and fireball launches before ending the windup so a parry can interrupt the combo. Release sparks require a free projectile slot.

### Skeleton Warrior

The [Skeleton Warrior](../src/skeleton_warrior.zig) braces, checks both sides and lowers his guard for a moment. His shield stops frontal hits while raised. Each block wears it down. A break interrupts his shove and leaves him exposed. He lumbers after the hero, hunched, with his skull lolling and his arms hanging. He heaves himself over the good leg, drags the splinted one behind him with its toes on the ground, then drops onto it. Patrol and pursuit share this limp at different speeds. The shield comes up in pursuit. A walking hero can leave him behind.

Each block rocks his shield back and scatters sparks from its face. When it breaks, the rim and boards tumble apart and **GUARD BROKEN!** appears above him. The controller gives a short pulse for a block and a heavier thump for the break.

At axe range he can open with a cut or a shield shove. When crowded, he shoves whenever the shield is ready. After a cut he rolls the haft in his grip and swings back with the broad blade leading again.

The axe head catches the light as it turns. The **Axe** Look controls both blades and the socket. The haft and grip stay matte. The **Shield** Look includes the rim.

Once the shield breaks, he can jump with both hands on the axe. He raises one knee and draws the axe back as he rises, adjusting his direction and landing distance to follow the hero. He commits when he starts the downswing and sinks into the landing after the axe hits. The broad blade drives contact and the swipe trail on both cuts and the overhead swing.

On dry ground the overhead chop kicks dust to both sides and sends chips bouncing from the blade tip. In water it throws up a splash. The impact gives the camera a short jolt that falls off with distance. A direct hit shakes the screen more than a miss. The axe sticks in the ground even on a miss. He braces and pulls it free with both hands during recovery.

On death he plants the axe, leans on the haft and comes apart. The axe stays embedded while the bones settle, then fades with them.

### Regal Slime

The [Regal Slime](../src/slime.zig) stops wandering to charge a healing pulse when it or a nearby slime is wounded. The pulse checks reach again on release. It heals every wounded living slime in reach, including the caster. Solid cover blocks the pulse.

`Regal.advance` gives retreat priority over healing when the hero closes in. The slime faces the hero and tries to hop back, then diagonally away. If it has no escape and the hero is in striking range, it abandons the cast and tries to lunge. The shared foe simulation handles the lunge and recovery.

### Caustic Bloat

The [Caustic Bloat](../src/bloat.zig) flies over pits and climbs to clear ledges. In combat it rises out of sword reach only to pass behind the hero. It climbs and drops quickly but drifts across slowly enough to follow. It picks a clear spot at takeoff, so turning or moving can foil the pass. If it's already behind the hero or the route is blocked, it approaches directly. Once it starts to swell, it stops pursuing the hero and bursts even if the hero moves away. A hit can burst it early.

`bloat.advance` handles flight, trailing drips and the countdown. When the countdown expires, the game uses the same defeat path as a lethal hit. It awards Fragments, calls `bloat.rupture` and places the poison cloud on the surface below the burst. The cloud can set off other Bloats.

### Sporeling

The [Sporeling](../src/sporeling.zig) squashes before each hop. Up close it prefers a headbutt, drawing its cap back and thrusting forward with its feet planted. It commits to the direction at the start of the windup. The headbutt can land while the leap recharges and leaves no cloud.

For a leap, the Sporeling crouches deeply and commits to the hero’s position. It can tip forward and kick its feet instead of launching. A completed leap strikes on landing and releases a broad blue cloud. Overlapping clouds build confusion at the same rate as one. Confusion can outlast the cloud. It reverses movement and directional dodges while keeping explicit aim and lock-on intact.

[`sporeling.advance`](../src/sporeling.zig) handles idle hops, pursuit, attacks and recovery. A blocked idle hop finishes in place using the same spacing rules as walking foes. A trip raises dust once and leaves no cloud. On landing, the game releases spores before applying any hit. Dodging the impact still leaves the cloud behind.

The hero’s active ailments and timed foe indicators share the same marks. Poison bubbles rise and pop in muted green. Burning sends up short, pale flames. Bleeding sheds dark red drops. These marks vary in size, brightness and timing from one head to the next. Dark motes spiral around the head for blindness and question marks orbit for confusion. Use `foe.indicators.show` for a visual cue. Gas hits refresh the poison cue without adding ongoing damage to foes.

### Fungal Brawler

![Fungal Brawler sketch: a squat body with a mushroom head, heavy arms and big fists](../concept-art/neruj-brawler.png)

[Neruj](FUNGAL_WARDEN.md) raises these in his second phase. Each pair has one of each kind, told apart by head, size and arms.

Under **Units → Foes**, choose **Oyster Brawler** or **Chanterelle Brawler** to place that head shape. **Fungal Brawler** follows the shared head setting. Change a placed brawler’s head and proportions in **Object → Generator**. Each cap, the gills and the flesh have separate Look controls.

- **Chanterelle, quick.** Small with short arms. It hurries in and throws four light punches from alternating arms, the last a little slower and harder. Each can be guarded or parried, and it pauses after the fourth.
- **Oyster, slow.** Tall and broad with long, heavy arms. It trudges in and winds up far back for a haymaker, which can be guarded or parried. For a pound it lifts both fists over its head and slams the ground in front of it, which breaks through a guard. It never chains and is open for a while after either.

Both stagger easily, fall on their backs in death and wilt. `physique` in the [brawler](../src/fungal_brawler.zig) sets size, arm size and speed by head.

`fungal_brawler.advance` checks contact against the posed fists. `game_foes.raise` brings up both these and the Mother Lantern's larvae, and `Foe.summoner` ties each one to its caller.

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

If slain mid-burrow, it rises before splitting. Each half crawls behind its own head, then curls, rolls onto its side and sinks as it fades. Place it from **Units** or load [the practice map](../worlds/test/test_twinned_centipede.world).
