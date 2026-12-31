# Foes

[Models and animation](CREATURES.md) · [Humanoids](HUMANOIDS.md) · [Bosses](BOSSES.md) · [Verification](VERIFY.md)

## Adding a foe

Start with the [animation checklist](CREATURES.md#animation-coverage). List the resting behavior, ways of moving, attacks, reactions and ending this foe needs. Pick a visible difference between the two actions most easily confused, as in [bite and charge](CREATURES.md#bite-or-charge).

1. Register spawn, family and split descendants in [`foe_kind.zig`](../src/foe_kind.zig) for shared slot accounting. A placeable foe also needs matching `placement.Kind` and `wardrobe.Model` tags and a `foe_kind.placeable` entry in palette order.
2. Set reach, windup and contact zones in [`foe.zig`](../src/foe.zig). Keep shared pursuit and attack choices in [`foe_ai.zig`](../src/foe_ai.zig) and creature-specific movement and contact in the creature module. Return hits, tremors and other outcomes to the game tick to apply.
3. Give it a `foe_kind.Behavior` tag and handle it in every phase of [`game_foes.zig`](../src/game_foes.zig) and [`game_attack.zig`](../src/game_attack.zig). Their switches name every tag, so a missed phase fails to compile. Call it restless in [`foe_rest.zig`](../src/foe_rest.zig) if a turn spent waiting draws random numbers, follows the clock or watches other foes. Every other foe skips waiting turns that would change nothing.
4. Register Look parts in `wardrobe.zig`. Shared poses can have distinct materials, as with the Regal Slime.
5. Define `Pose`, `bounds` and `dress`. Register in `figure_pose.FoePose` and `art.Actors.prepare`. `Foe.marks` supplies health-bar and lock heights. [Picking](../src/pick.zig) uses them unless a Toad pose supplies bounds. [Projectiles](../src/projectile.zig) fall back to them when contacts lack height spans.
6. Register death and fast swings. Test the order of moving parts, contact, misses and continuity into recovery. Include a transition out of an unfinished move.
7. [Review the full set of animations](CREATURES.md#review-a-change) with the [shot guide](VERIFY.md#creature-shots), [benchmark significant draw costs](VERIFY.md#game-captures-and-timing) and add tells to the [foe table](../README.md#foe-guide).

## Shape and combat

- Turn toward a new heading over time. Shared pursuit uses `Tuning.steer` and slows the approach through sharp turns. Hoppers line up before takeoff. A charge can turn during its crouch and holds its course after launch.
- Judge play zoom with the hero on all four sides before close-ups. The steep [camera](../src/play_camera.zig) foreshortens upright parts, so spread the silhouette, tilt faces and flat details up and thicken narrow parts.
- Use broad, flat paper facets. Derive stable variation from `Fitting` or `Foe.fate`.
- Keep `dress` local to its meshes for concurrent posing. In [`FoePose.meshLook`](../src/figure_pose.zig), keep only the flags from `art.Actors.look` that affect this mesh.
- Share posed contact geometry with the simulation, as `Foe.spitterPose` does for the muzzle. Assert that strike points reach their hit zones. Test mesh bounds and ground contact.
- Use the configured `fluid` for impact particles and stains.
- Sporelings, Fungal Shamblers, the Creeping Puffball, Neruj and his brawlers deal varying amounts of chaos damage. Melee hits carry a smaller share than thrown spores and exploding mushrooms. The screech and spore puffs deal pure chaos damage. Armor applies once to the whole hit, then [wards](SYSTEMS.md#wards-against-foe-attacks) reduce their matching shares.
- Use `appendTrail` for every fast swing. Add its tag to `foe_kind.SwipeFamily`, define the fast phase in `foeSwing` and sample the striking edge in `foeEdges`. Verify the trail follows the edge and fades at both ends. [Trails](../src/swipe_trail.zig)
- **Grabs.** Describe the hold with [`grab.Hold`](../src/grab.zig) and return it from `Foe.holdOf`. `game_foes.clutch` seizes the hero or cuts the recovery short on a miss, and `squeeze` runs the hold. `Grip` sets the hero’s lift, pitch, distance, size and tucked arms. Give every grab a struggle before the first crush, a beat after the last one while it sets the hero down, and an opening once he is free. A hero dropped early falls from where he was held. Use `gripping()` for control and hit reactions. Poses use `grabLanded()` and the last held position to finish the motion after release. The test in `grab.zig` covers every foe with a hold.
- Keep [poise and stun](SYSTEMS.md#poise-and-stun) separate. `Foe.poise` tracks recent damage for a brief interruption. [`Tuning.poise`](../src/foe.zig) sets the base threshold for the visible stun bar. Test both during windup and recovery.
- Pass the direction the blow travels to `Foe.reactToHit`. A glancing hit makes a small ripple through a resting or moving foe. Starting an attack ends that ripple. Side hits rock the Spitter's shell, turn the Centipede's leading head and knock the Mimic's lid sideways. The Pib, Golem and Slimes use `melee.bodyFrame`, whose lateral axis points left. The two halves of a splitting Slime lean apart.
- During a brief stagger, [`Foe.recoil`](../src/foe.zig) leads with the body, lets loose parts catch up and adds a small rebound as the foe regains its balance. The Larva snaps back faster than the Golem. The Pib's knife follows its shoulders and the Regal Slime's crown swings past upright. A longer parry or shield break holds some of the pose before the rebound. A poise break during attack recovery adds a smaller flinch over the finishing motion. The Warrior turns his skull while the axe stays planted. [CPU previews](VERIFY.md#light-stagger)
- [Arrows and Firebolts](../src/projectile.zig) check for solid cover between the impact point and the center of each body part at the same height. A closed gate shields a foe even when its hitbox extends through.
- **Hurting other foes.** These attacks hit any other foe, including their owner's own kind and summons. Only the attacker is spared, and nothing on screen explains it.

  | Attack | Damage to foes |
  | --- | --- |
  | Mud Golem slam, Twinned Centipede eruption, Fire Imp fireball, Mother Lantern spit, Fungal Shambler pods | Same as to the hero |
  | Fire Imp breath | The hero's rate, dealt in pulses |
  | Fungal Shambler death blast | Its own `Yield.foe_damage`, less toward the edge |
  | Mother Lantern acid pools, Bloat gas | Reduced `foe_burn_damage` and `foe_damage`, in pulses |

  Fire damage scales by `Tuning.fire_resist_percent`: imp breath, imp fireballs, the hero's Firebolt and the fire a burning Flame Bow arrow adds. Fire Imps resist nearly all of it. Physical hits, including every arrow's own damage, and barrel blasts ignore it.

  Area hits go through `game_surroundings.hurtFoesIn`. Add an `AreaHit` tag for a new one. Check cover for the hero and foes before the impact breaks any props. A flying attack finds foes with `projectile.Targets`. A Fire Imp's fireball stops sparing its owner's slot once another foe takes it. Call `Peers.invalidate` after hurting foes during a foe's own turn.
- Use `foe.indicators.show` for a visual ailment cue. Gas hits refresh the poison cue and imp breath the burning cue, without adding ongoing damage to foes.

### Finishing a move

Keep the point of contact fixed through the strike. Let the rest of the body carry the effort into recovery. The Warrior pulls against his axe only once it comes free. The Oaf pushes up from one fist before lifting the other. The Scavenger closes its bill on empty air only when the swallow misses. Use `grabLanded()` so a released hero still gets the end of the successful grab.

Sample the surface under each contact. A Golem slam can throw dry dust along the arm and water at the fist. The Warrior sheds a second, smaller spray at the axe edge as it comes free. Use the pose's recovery progress so a poise break delays the spray with the pull. Check the Larva's hooks, the rising brawlers' fists and the Corruptor's roots separately at a shoreline.

Slimes skid on both flanks even on a miss. The upper gel swings over the foot at a different pace for each size. On a split, send gel and spores both ways from the parent's seam and sample the liquid under each child. Keep wound effects for actual damage.

Use `hitFlinch()` for the ordinary hit pose when a separate recoil drives the interruption. A poise break keeps the damage flash but suppresses that hit's flinch, including the last few ticks of flash after recoil. A fresh wound can flinch again. A full stun takes over immediately. Tie the slump to `stunWeight()` and trailing parts to `stunDrag()`. The brawlers' shoulders drop before their fists and rise first as the stun bar clears.

## Death and visibility

- `Foe.slain` tracks time since death and `Foe.fate` varies the collapse. Continue from the current pose, fade marks and settle idle motion. Test ground contact, bounds and settling across fates.
- Use `corpseHold` and `corpseShown` for bodies that remain. Mother Lantern and the Toad share [`boss_hold` and `boss_fade`](../src/foe.zig). The Fungal Warden sets his own because his cap falls first.
- Measure the hold from the killing blow. Check the final pose, the end of collision and the halfway fade of body and shadow separately.
- Combine `bodyShown` with sight opacity for bodies, swipes and shadows. Use `marksShown` for the extra fade on health bars and lock marks. Cull at zero and use [faded-foe layers](../src/foe_layers.zig) for partial visibility.
- Independent particles sample fog at their own positions. A living Mud Golem's eye can glow beyond body sight range until solid cover hides it.
- Check intermediate opacity in both directions, including effects such as the Regal Slime's pulse.

## Idle motion

- [Placement AI](MAP_EDITOR.md#foe-ai) sets the wait behavior. Wandering uses randomness separate from combat. Obstacles and elevation changes end a walk. [Wandering and pursuit](../src/foe_ai.zig)
- Hero hits, including arrows and Firebolt, start pursuit beyond detection range, wake sleepers and turn returning foes around. Territory limits still apply.
- **Shot from out of reach.** A foe hit by an arrow, Firebolt or hookshot runs away when it has no route to the hero and no attack that reaches from where it stands. It stops beyond a charged shot, at the edge of its territory or when cornered, then faces the hero. A clear path to the hero ends the run early. Without a hit it holds its ground. The Centipede tunnels instead, and the Scavenger runs only when it has nowhere to land near the hero. [`foe_ai.takeFright`](../src/foe_ai.zig)
- At night, idle Pibs and Spine Spitters sleep. Approaching within sight at close range wakes them unless **Idle neutral** requires a hit. Dawn restores detection. Nightfall leaves combat alone.
- Blend idle animation out as a foe becomes active.

| Foe | At rest |
| --- | --- |
| Pib | Shifts weight, flicks one ear then the other and tries the knife with planted feet. Sleeps sitting, ears and knife lowered. |
| Mold and Regal Slimes | Flatten and occasionally ripple. The nerves curl loosely from a shared root just above the center of the base. One strand joins the back of the eye and stretches with the gel. The Regal Slime's crystal glows softly. |
| Caustic Bloat | Drifts with its eye shut. Occasionally banks and its tendrils swing after it. Opens its eye on seeing the hero. |
| Mud Golem | Scans side to side with a tilted head. |
| Spine Spitter | Rocks its shell while tucked in during the day. Sleeps still at night. |
| Larva | Lifts its shell, tilts to one side and works its jaws while the wing cases stay closed. |
| Fire Imp | Dips a wing on the side that catches the flame. |
| Quayside Scavenger | Shakes out its folded wings and ruffles its neck. |
| Sporeling | Tips its cap, lifts its arms and flicks the cap back. |
| Creeping Puffball and Fungal Devourer | The little beast leans and its puffball rocks back across its shoulders. The Devourer turns its skull to one side and tips the horns back. |
| Fungal Oaf and Ravager | The Oaf hikes one shoulder. The Ravager rolls its fists up in turn. |

## Individual foes

Bosses: [Amphis, Great Twinned Toad](GREAT_TWINNED_TOAD.md), [Neruj, Fungal Warden](FUNGAL_WARDEN.md), [Ljósa, Mother Lantern](MOTHER_LANTERN.md).

### Mud Golem

The [golem](../src/golem.zig) crouches under its raised pillar arm and swings forward as it leaps. The fist lands as the feet touch down. It stays planted while the body sinks, then lifts out to the side as the golem stands.

### Murkwater Corruptor

[Code](../src/corruptor.zig) · [Test pool](../worlds/test/test_corruptor.world)

- Rooted. Pumps even when the hero is far away. Belongs in [murkwater shallows](WATER.md), where its roots splash.
- Bulbs swell and light the water, then a ring of gas and flecks travels outward. Only the moving band deals damage and builds poison, once per pulse. Solid cover shields the hero.
- Stunning it stops the damage while glow and gas fade.
- Its dim, slack body stays until foes reset. The murkwater stays poisonous.
- Lopsided body on six thin, crooked legs. Two bulbs have burst and weep. The rest throb out of step. **Skin** and **Bulbs** have separate Looks.

### Creeping Puffball

[Earlier concept](../concept-art/split-morel.png) · [Code](../src/split_morel.zig) · [Test map](../worlds/test/test_split_morel.world)

- This miniboss ambles away when it notices the hero. The hero can catch it at a walk. It picks the most open way out, stays inside its territory and goes home once the hero is far behind.
- **Screech.** It crouches and swells, then throws its jaw open. The bright rim hits once as it passes. Fainter ripples trail behind it. Guards and parries don't stop it. A roll or solid cover does. Stunning or killing it ends the harm while the ring fades.
- **Mushrooms.** It strains and raises a few exploding mushrooms between itself and the hero. They share [Neruj's](FUNGAL_WARDEN.md) code through `fungal_hazards.Strain`, which sets their size, damage and Looks. None sprout under its own body.
- **Double screech.** The puffball lists to one side during the draw. After the first ring fades, the jaw closes and opens again. Each ring can hit once. A stun between cries prevents the second.
- **Fan, ring and line.** It rocks sideways to spread three rows of mushrooms, rises and flattens to close a ring from the far side, or pitches forward to send a line along its facing. Aim locks before the first growth. The ring leaves an opening toward the Puffball. Existing mushrooms, terrain and the hero can leave other gaps. Stunning the Puffball stops the next row. Mushrooms already up keep their fuses.
- **Spore puffs.** The little beast squints and bares its teeth as the puffball draws tight. It springs open and spits spores high into the air. Each seed unfurls a feathery tuft like a dandelion and sways down toward its shadow. On landing it opens into a small puff. Standing in the puff deals chaos damage until it disperses. Nearby puffs share a damage timer. Stunning the beast interrupts the windup. Spores already in the air keep falling.
- A small three-eyed beast carries a red and orange puffball. Its four tentacles take turns reaching forward, curling at the tips as they lift. The puffball sways a beat behind the shoulders. The pore on top opens as the jaw drops. Spores drift from the shelves along its flanks.
- **Puffball**, **Skull**, **Flesh**, **Eyes** and **Exploding mushrooms** have separate Looks. The game keeps the `split_morel` key for existing placements, Looks and sounds. Old Brain Mushroom records also load as Creeping Puffball.

### Fungal Devourer

[Code](../src/fungal_devourer.zig) · [Test map](../worlds/test/test_fungal_devourer.world)

- A small, short-legged creature wears an oversized bovine skull with three hollow eye sockets. A cluster of amber crystals grows from its back. Each step carries its weight over the planted foot while the opposite claw swings forward.
- **Headbutt.** It rocks back, tips the muzzle up and drives the skull forward with both feet planted.
- **Charge.** It lowers the horns, stops turning and runs straight ahead. A hit or a solid obstacle ends the run. A miss carries it past the target.
- **Claws.** It opens one arm wide for a low sweep or raises its claws in turn for two downward rakes. Each cut can hit once. Contact and the swipe trail follow the same forearm and claw tip.
- **Skull**, **Crystal bases**, **Flesh**, **Horns and claws** and **Crystals** keep the original Look keys so existing palettes still load.

### Mimic

[Code](../src/mimic.zig) · [Chest](../src/chest.zig)

- Uses the chest's mesh, Wood, Trim and front interaction. It can't be hit or locked onto until **Open chest**. The lid sometimes cracks open enough for the eyes to peek out. Place its latch facing the approach.
- The placement seed sets the peek timing and the number and movement of the rear tentacles.
- On reveal it swells, tentacles slide out, the lid snaps up and the boards warp and take on a violet tint. It travels in low forward hops.
- At range each arm whips across in turn, one hit per swing. Up close it bites, and can follow with a grab or grab just outside biting distance. If both are recharging it waits.
- Before a grab both arms draw back and it turns with the hero until it commits. A held hero takes only the squeeze damage and nearby foes give room. Breaking its poise, stunning or killing it ends the hold. After the squeeze it lowers the hero before letting go.
- When it loses interest it folds back into a chest where it stopped, facing its original direction. A hit while folding reopens it. A foe reset restores the original placement and disguise. Defeat awards Fragments.

### Quayside Scavenger

[Code](../src/quayside_scavenger.zig)

- A gaunt pelican with sunken eyes and a long fanged bill. Its wings fold against its sides, with a row of dark flight feathers along each trailing edge. As it walks, the head stays still while the body catches up, then thrusts forward. At rest it glances about in jerks and clatters its bill.
- **Hops and flights.** It hops a narrow gap and flies over a wide one, or over whatever leaves it no way round. Sometimes it flies in from far off. It lands only on ground it can stand on, never crosses mist and flies home the same way. A direct hit while it crouches to take off stops it. Once airborne it always finishes the flight, even stunned or slain. A slain bird stays visible until it lands, then fades.
- **Peck.** The head draws back and stabs straight ahead. Quick, narrow and often repeated.
- **Sweep.** The head winds to one side, then the bill swings across the front.
- **Swallow.** It can open with a grab at peck range. If the hero stays close while the peck recharges, it favors a ready grab over a sweep. It rears with the bill wide open, turning with the hero until the lunge starts. It scoops up the hero, tosses him, catches him head first and gulps three times, then lowers him and sets him down. A miss leaves it open for a moment.
- `Held.cradle` places the hero on the lower jaw. The upper bill swings clear before launch. The hero turns in the air, dives along the middle of the open bill and shrinks into the gullet. The bill closes from both sides. The bird draws back as the hero slides out feet first.
- `Game.endAction` clears `landed` on release. The old pose still had its jaw down when that happened, so the next tick jumped to the end of the miss animation. Both paths now reach the same resting pose by `let_go`. [Check the handoff frame by frame](VERIFY.md#frame-by-frame-grab-review).
- **Down**, **Flight feathers**, **Bill**, **Bare skin**, **Fangs**, **Eyes** and **Legs** have separate Looks.

### Fire Imp

[Code](../src/fire_imp.zig)

- Close: the free claw cuts three times. Each cut can miss, be blocked or be parried, and a parry ends the combo. Pressed after a combo, it can leap back.
- Medium: draws the flame to its mouth, sweeps both arms back and breathes fire in a fixed direction. The stream costs health and builds burning. The last flames drift harmlessly once it stops or is interrupted.
- Long: draws the orb outside its shoulder and throws a fireball that bounces and sputters out. An unblocked hit damages and builds burning.
- At rest it tosses and catches the flame. Skin, horns and wings have separate materials.
- `fire_imp.advance` checks contact against the posed claw, flame and breath. Breath builds burning even on ticks with zero whole damage. `game_foes.impAttack` applies hits, burning and launches before ending the windup, so a parry can interrupt the combo. Release sparks need a free projectile slot.

### Skeleton Warrior

[Code](../src/skeleton_warrior.zig)

- The raised shield stops frontal hits and wears down with each block. A break interrupts his shove and shows **GUARD BROKEN!**. Lowering his guard while idle leaves a moment open. The controller pulses briefly for a block and thumps for the break.
- The [hookshot](SYSTEMS.md#hookshot) can tear even a fresh shield from his hand during a block or shove. His shoulder follows the pull before his fingers let go. The shield spins away intact. Other blows still shatter the shield when its durability runs out. Both losses take away his shove and open the leaping chop.
- `size` scales his body, stride, hop, strike ranges and portrait together.
- Patrol and pursuit share one limp at different speeds. He heaves over the good leg and drags the splinted one, toes on the ground. A walking hero can leave him behind.
- Axe range opens with a cut or a shove. Crowded, he shoves whenever the shield is ready. After a cut he rolls the haft and swings back, broad blade leading.
- With the shield broken he can leap with both hands on the axe, following the hero until the downswing starts. The axe sticks even on a miss and he pulls it free during recovery.
- The chop speeds up until it lands. It throws out a ring of dust and chips and dents the ground, or splashes in water, with a camera jolt that falls off with distance and is stronger on a direct hit. A hit knocks the hero back, even through a broken guard.
- On death he leans on the planted axe and comes apart. The axe fades with the bones.
- **Axe** controls both blades and the socket, which catch the light. Haft and grip stay matte. **Shield** includes the rim.

### Nikol and his bandits

[Poses and moves](../src/bandit.zig) · [Decisions](../src/bandit_ai.zig) · [Fissure](../src/fissure.zig) · [Robbery](../src/game_robbery.zig) · [Test map](../worlds/test/test_bandits.world)

- Three separate units under **Units → Foes**. All wear torn cloaks and hoods with glowing eyes. **Cloak**, **Clothes**, **Leather**, **Steel** and **Eyes** have their own Looks on each.
- They use the hero's stride and dodge roll. The bandit with daggers stands as tall as the hero, the one with a crossbow a little taller and Nikol almost twice as tall. `Physique` sets each build. Its `scale` also sets how far their blows reach, and speeds stay as written. `temper` sets how long each waits between rolls. A bandit rolls away from a swing or shot that would reach them, never during an attack, and can't be hit for most of the roll.
- **Nikol** is a field boss. The boss bar reads `Nikol, Bandit Lord` and follows only his health. His bandits have ordinary health bars.
- **Overheads.** He cleaves once or twice, or strides in from farther out. A level sweep catches anyone beside him.
- **Fissure.** On a cooldown he holds the sword high, then opens the ground in a straight line ahead. It breaks a guard. Walls, water and ledges stop it.
- **Daggers.** The quickest and frailest of the three. A right cut leads to a left and then both. From farther out this bandit coils and darts in.
- **Crossbow.** Holds at range, backs off when crowded and rolls clear when caught. The aim locks shortly before the shot. The bolt flies straight and cover stops it.
- **Robbery.** A death to any of them that leaves a bud makes Nikol speak, if he is alive on the map. The Rise prompt waits for the line to close. Then he takes `cut_percent` of the bud.
- Nikol is also a [dialogue speaker](MAP_EDITOR.md#speakers-and-portraits) with his own portrait.

### Regal Slime

[Code](../src/slime.zig)

- Stops wandering to charge a healing pulse when it or a nearby slime is wounded. The pulse checks reach on release and heals every wounded living slime in reach, itself included. Solid cover blocks it.
- `Regal.advance` puts retreat ahead of healing. It hops back, then diagonally away. With no escape and the hero in striking range it drops the cast and lunges.
- **Teleport.** When the hero presses it and the long cooldown is up, `Warp` comes before retreat. The gel twists upward for most of a slow windup, then spirals down like a drain with the crown going under last. Breaking its poise during the windup stops it and costs part of the cooldown.
- It picks the spot as it goes under, so turning changes where it surfaces. Directly behind the hero comes first, then wider angles to either side. The spot needs clear ground the hero could walk to, inside its territory. With none, it surfaces where it was. Crystal motes mark the spot before the crown rises. Never shed goo here, because goo reads as a wound.
- `Warp.depth` feeds `Foe.sink`, which hides the body and marks and turns off contacts and lock-on.

### Caustic Bloat

[Code](../src/bloat.zig)

- Flies over pits and climbs to clear ledges. In combat it rises out of sword reach only to pass behind the hero, slowly enough to follow. It picks its spot at takeoff, so moving can foil the pass. Already behind, or with the route blocked, it approaches directly.
- Once it swells it stops pursuing, its tendrils trail back and it bursts even if the hero leaves. A hit can burst it early.
- When the countdown expires it uses the same defeat path as a lethal hit: Fragments, `bloat.rupture` and a poison cloud on the surface below. The cloud can set off other Bloats.

### Sporeling

[Code](../src/sporeling.zig)

- Squashes before each hop. On landing the feet touch down first, the stem compresses and the cap dips last. Up close it prefers a headbutt, with its cap back and feet planted, committing at the start of the windup. The headbutt can land while the leap recharges and leaves no cloud.
- For a leap it crouches and commits to the hero's position, and may trip instead. A trip raises dust once and leaves no cloud.
- A landing strikes and releases a broad blue cloud. Spores release before the hit applies, so dodging still leaves the cloud. Overlapping clouds build confusion at the rate of one.
- Confusion can outlast the cloud. It reverses movement and directional dodges and leaves explicit aim and lock-on intact.
- A blocked idle hop finishes in place, using the spacing rules of walking foes.

### Fungal Oaf and Fungal Ravager

![Sketch of Neruj's brawlers: a squat body with a mushroom head, heavy arms and big fists](../concept-art/neruj-brawler.png)

[Code](../src/fungal_brawler.zig). [Neruj](FUNGAL_WARDEN.md) raises one of each in his second phase.

- The **Fungal Ravager** wears a chanterelle cap. It rolls its shoulders from one punch into the next, alternating arms four times. The last punch is slower and harder. Each can be guarded or parried.
- The **Fungal Oaf** wears an oyster cap. It winds up for a single haymaker or crouches and raises both fists for a pound. The haymaker can be guarded or parried. The pound breaks a guard.
- Both caps tilt back to show the fists from above. Each arm shares its shoulder edge with the torso and its wrist edge with the hand. Three curled fingers and a hooked thumb close around each fist. Both brawlers stagger easily, fall back from their current pose and wilt.
- They are separate units under **Units → Foes**, each with its own Looks, Generator and defaults. Placements and Looks saved under the old `fungal_brawler` record [load as one or the other](../src/retired_brawler.zig).
- `physique` sets size, arm size and speed for each `Breed`. `fungal_brawler.advance` checks contact against the posed fists. `game_foes.raise` brings up brawlers and Mother Lantern's larvae, and `Foe.summoner` ties each to its caller.

### Fungal Shambler

![Fungal Shambler sketch: a skeleton with a huge lobed growth from one eye, a trumpet for a hand and shelf fungus on its hip and leg](../concept-art/fungal-shambler.png)

[Code](../src/fungal_shambler.zig) · [Exploding pods](../src/volatile_spores.zig) · [Practice map](../worlds/test/test_fungal_shambler.world)

- A lanky skeleton stoops under a branching growth that splits the skull around one eye. Crimson strands wind around the spine and through the broken ribs. The same growth climbs the dragging shin and wraps the forearm from elbow to trumpet.
- Three fluted bells and the trumpet shed a few fine glowing spores and wisps of gas. They shed more as the Shambler curls up to burst. At rest it occasionally lifts its chin and cocks its head.
- Its long arms swing opposite its legs. The sound leg takes a long step and the club foot drags after it. The bowed ribs turn ahead of each flail. The heavy crown, trumpet and loose strands follow at different rates. Stride follows distance traveled, so planted feet stay put. Shelf fungus grows along the belly and the dragging leg.
- **Volley.** It levels the trumpet, whose mouth swells and brightens, then lobs exploding pods in quick order. The first goes to the hero and the rest scatter around them. Up close it flails instead, and a cooldown separates volleys.
- **Flail.** Both arms go up, then it swings them in turn while lurching forward. Each swing can hit.
- **Death.** It curls up while its caps swell and catch light facet by facet, then it bursts. `Demise` sets the timing. The blast hits the hero, every foe and barrels in range, harder up close. A shambler killed by a blast curls up on its own fuse.
- The blast and barrels share [`Blast`](../src/keg.zig), each with its own `Yield`.

### Larva

[Poses](../src/larva.zig). Two glossy wing cases, each with a forked vein, part to show a bright strip as it draws back to bite and close as the jaws snap.

### Twinned Centipede

[Code](../src/twinned_centipede.zig) · [Burrow effects](../src/centipede_ai.zig) · [Practice map](../worlds/test/test_twinned_centipede.world) · [Bite and charge at play zoom](CREATURES.md#bite-or-charge)

- The leading head traces S-curves and the joints follow. Blockage or a clear bite at the other end can reverse the lead.
- **Bite.** The head withdraws, raises and spreads its pincers, then thrusts and snaps. Contact follows the jaws.
- **Charge.** Both ends draw in, the middle arches and the legs tuck. It accelerates along a committed heading and slows into recovery.

| Dive | Behavior |
| --- | --- |
| Spawn and return | Starts buried and erupts on approach. Dives again at home. A hit during the return dive restarts pursuit without healing or spending a charge. |
| Escape | If reversing fails, it can steer off its arc. If still trapped, it resurfaces on clear ground near its route without eruption damage or a healing charge. |
| Healing | When hurt during chase, recovery or stagger, it can heal a fixed amount and tunnel after the hero. Charges are limited per spawn. Cooldown begins on surfacing. |

- Dust traces tunnels and marks eruption range. Shallows use spray and ripples. Solid cover stops eruptions. Guard and parry fail.
- Sink controls drawing and `Foe.buried`, which disables contacts, marks and lock-on.
- If slain mid-burrow it rises before splitting. Each half crawls behind its own head, curls, rolls over and sinks as it fades.
