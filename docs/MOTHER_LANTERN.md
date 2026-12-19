# Mother Lantern

A giant glowworm, the first boss. Both phases of the fight are built. [The permanent kill](#permanent-kill-deferred) waits until the owner asks for it, so for now she comes back like any other foe. Play her with `.\run.cmd -- --map worlds/test_mother_lantern.world`.

Sections marked **Agreed** record the owner's decisions, so ask before changing them. "Mother Lantern" is a working name.

Read first: [Feeling and discovery](DISCOVERY.md), [AGENTS.md](../AGENTS.md), [Foes](FOES.md), [Verification](VERIFY.md), [Map schema](MAP_EDITOR.md) and [UI wording](UI_COPY.md).

## The fight (Agreed)

She stays in one burrow and turns to follow you all the way around it. You can hurt her anywhere. Her tail ends in two glowing bulbs, the **lantern**, which are a weak point and take extra damage.

The main loop: she swells the lantern, you get behind a rock, it bursts, and the tail drops soft to the floor. She lies spent for a few seconds, and her brood starts over the rim shortly after the lantern hits the ground. You can rush the bulbs or keep your distance and deal with the larvae.

| Attack | Phase | What happens |
| --- | --- | --- |
| Flash | 1, 2 | The bulbs swell and light the arena, then burst. It wounds and blinds a hero she can see. Only rocks should provide shelter in her arena. Shields and facing offer no protection. See [how cover works](#the-fight-in-code). |
| Spit | 1, 2 | She spits boiling goo at a hero in sight beyond her claws or caught in silk. It leaves dark puddles that steam and burst with bubbles, hurt while you stand in them, and fade. Leaving a puddle stops the damage. |
| Larvae | 1, 2 | Up to two larvae follow the landing in phase 1. A separate call fills the group to four. Both limits grow in phase 2. |
| Pincer snap | 1, 2 | Fast, short tell, close range. Sometimes a quick one-two with both claws, each for low damage. |
| Arm sweep | 1, 2 | Very long and wide, with a slow, clear tell and a fast swing. |
| Tail stab | 1, 2 | The point rises high, crashes down for heavy damage and sticks in the ground, giving a small opening on the bulbs. |
| Sticky threads | 2 | A few thick, wet strands drop from the ceiling and root you. |

**Blinded.** The flash inflicts **Blinded**, a status ailment alongside poison and bleeding. It works through the same buildup bar, and one flash deals enough buildup to fill it. While it lasts, sight range is severely cut and deep green motes surround the hero. The visible world dims and loses much of its color. Brightness and color return with sight. Even at her rim she is lost from sight. Up close the flash also stuns briefly. After every flash, hit or miss, the tail goes soft and the room goes dark apart from the tail.

**Threads.** Press attack, heavy attack, dodge, parry, guard, interact or drink to shorten the root. Moving or changing targets does not count. The root also ends by itself. Goo dissolves threads. She never starts a flash while the hero is rooted.

**Phase 2** starts at half health. Flashes come faster, waves get bigger, threads begin, and the tail swings to a new side after each soft window. Each flash damages the [brittle boulders](MAP_EDITOR.md#rocks) it lights.

**Outcomes.** If the hero dies, she resets to full health and phase 1. When she dies, all larvae in this encounter die with her. Summoned larvae count by home position and roaming larvae by current position. [Keeping her dead through rests and saves](#permanent-kill-deferred) is deferred.

### Not decided

She currently appears on the [coast](../worlds/start.world). Leave final placement, arena design and drops to the owner.

## Look (Agreed)

Everything is glowworm or firefly themed: cold blue-green to green-white light. Never use fire colors or orange.

- **Head:** about three times hero height. Upright insect head, concave brow, tapering chin, two large oval glowing eyes at the sides, two tall antennae with side barbs.
- **Body:** roundish thorax over a pale, ringed, segmented body that rises from the hole. Head, pincers and tail have darker armor.
- **Arms:** two jointed arms, each ending in a long scythe-like claw with a fine point. The claws and feet darken toward their tips, keeping their own colors from the Look editor.
- **Tail:** thick and segmented. It leaves the back of the hole, arches up like a scorpion's and comes down on one side. It narrows to two bulbs, one above the other, then a long thin point.
- **Burrow.** The body and tail rise from a single dark opening. A low lip of cracked earth slopes out into uneven fans of loose soil. You can walk up to the rim and reach her with a sword.
- **Legs.** Six thin jointed legs step around the rim as she turns, brace before the sweep and go slack while the tail is soft. Hitting one counts as hitting the body.

Broad, unbroken planes on the head and chest keep the eyes and lantern prominent. The **Shade variance** control gives fine adjustments at the low end and still reaches full strength. The earth keeps its color when a hit lights her shell.

**Behavior that sells it:**

- Her thorax expands as she inhales. The head and tail follow a beat later. Shivers run from chest to chin and tail. At rest she sometimes strains, sags and dims. She trembles as the lantern swells and shudders again when it lands. On the [practice map](../worlds/test_mother_lantern.world), larvae huddle around the rim before the fight.
- Her heave at half health kicks up dust along the rim.
- Antennae sway at rest, then flare and brighten before a flash. Eyes always glow, and dim while the tail is soft.
- On death her claws slip one after the other and fold over the rim. Her tail curls around the burrow as her head drops and her antennae sag. Four pulses grow weaker and farther apart. After the last light goes out, one small larva climbs out, nudges her cheek, waits and nestles against her. It belongs to her pose and has no combat or lock-on target. The brood that fought alongside her still dies.
- Once the larva settles, the player can cross the burrow. Mother and larva stay together and fade as one on the [shared boss timer](FOES.md#death-and-visibility). See `mother-lantern-death.png` and `mother-lantern-death-close.png` in the capture set.

- **Threads:** Each snare has a strong central line with a few wet drops and paler branching strands. Uneven spokes and sagging arcs wrap a caught hero and pull upward, leaving the silhouette visible.
- **Larva (from David's sketch):** a squat beetle grub that is mostly mouth. The head is a blunt, open barrel ending in a thick oval lip, with two rows of jagged triangular teeth in a deep blue-gray throat. A round eye knob sits on each side just behind the lip. A smooth collar joins it to a plump teardrop shell, split by one seam along the back, with short crease arcs on each half and a row of dots beside the seam. Three short hooked legs per side curl down and in. The shell ends in one small upturned barb.

## The fight in code

The owner judges difficulty by playing. Damage, reach and timing are in `Lantern.blows` in [`foe.zig`](../src/foe.zig), and the rest sits beside the code it tunes.

| File | Holds |
| --- | --- |
| [`mother_lantern.zig`](../src/mother_lantern.zig) | Model, rig, every pose and her lights |
| [`mother_lantern_ai.zig`](../src/mother_lantern_ai.zig) | Attack choice, turning, contact and phases |
| [`lantern_hazards.zig`](../src/lantern_hazards.zig) | Goo, puddles, threads and the root |
| [`lantern_hazard_art.zig`](../src/lantern_hazard_art.zig) | How the hazards and fresh rock cracks look |
| [`mother_lantern_test.zig`](../src/mother_lantern_test.zig) | Fight tests |

| Attack | Tell | How it lands |
| --- | --- | --- |
| Snap | The claw rears and burns. | Comes down where the hero stood when the aim locked. Can be parried. |
| One-two | The same as the snap. | The other claw follows at once. A parry on the first stops the second. |
| Sweep | The claw winds back high at her side and flares before it swings. | She leans across the rim to extend the swing. The whole arm hits once per sweep and can be blocked. |
| Stab | The tail rears over her. The point flares and dust jumps at the mark when the aim locks. | Hits close to the mark. The point then sticks, and the bulbs take extra damage until it tugs free. |
| Flash | She scrunches up, shuts her eyes and folds her claws. The lantern swells and throws the rocks' shadows. | Wounds and blinds the hero if she can see at least half their body. Also staggers them up close. Sparks scatter as the lantern bursts. When the tail lands she lies still for a moment before larvae start crawling out. The bulbs take their largest damage bonus until her light rises again. |
| Spit | Her throat fills with light, then the gob arcs over, trailing steam. No marker shows where it lands. | Splashes, then leaves a burning puddle. Rocks stop it. |
| Brood | She heaves over the rim. | Larvae crawl out on your side one after another. Each hooks the rim, gapes, slips, hauls itself over and flops down. They cannot bite until they have shaken themselves off. |
| Threads | She looks up. A glint runs down to a wet patch that stays visible as the threads fall. | The longest line reaches the patch and catches on touch. Each struggle tugs the web and shortens the root. Rolling passes through. |

- **Turning.** Placement sets her starting direction. The burrow stays fixed as she turns to face the hero.
- **Openings.** Heavy blows build stun gradually. The bar drains slowly while you back off, and each stun adds a little resistance. A stun drops the tail within reach and doubles damage to the body. The bonus for exposed bulbs stacks with stun damage.
- **Lock-on.** Use [Switch lock point](../README.md#controls) to move between body and tail tip while locked on, even while webbed. The boss bar gives no instructions. The player discovers which parts can be targeted by trying the control. The marker, facing, arrows and spells follow your choice through attacks and recovery. You can aim at the raised lantern, but a melee swing still needs to reach it.
- **Blood.** She bleeds a pale, luminous green that pools beside her wounds.
- **Brood and spit.** Summoned larvae bite harder than roaming ones. Both kinds count toward the nearby limit. Her separate brood attack leaves room for more larvae on collapse. Her acid loses some color as it pools, with a bright rim around the burning area.
- **Silk.** Strands share their opacity across neighboring pixels as the camera moves. Drops travel with the falling tip and slowly merge into it. The web shivers with each tug, independent of how long the fight has lasted.
- **Flash timing.** After each burst the tail stays soft for the full opening. When she picks her next attack, staying within her waking range leaves time for other attacks before another flash. Beyond that range she can charge again as soon as she recovers, even repeatedly. Closing in before she starts the next charge restores the remaining wait. Falling threads and a trapped hero still delay the flash.
- **Attack choice.** She favors a ready flash and can chain another at range. When brood and threads are both eligible, she skips whichever she just used. If silk catches you, she favors a ready spit even at close range, provided she can see you. For regular attacks she usually avoids repeating her last choice. Stay within snapping distance and she favors quick snaps and one-twos, even back to back. Backing away resets that preference.
- **Phase 2:** a heave at half health, then faster flashes, bigger waves, threads, and a tail that changes sides.
- **Rocks.** Each phase 2 flash cracks the brittle rocks it lights. A rock still shelters you from the flash that breaks it. On the coast, two boulders break on the first flash and two on the second. The farthest one stays intact. Rocks mend when she gives up or the hero rests. [Setting it on a boulder](MAP_EDITOR.md#rocks)
- **Sight.** Her beacon extends night sight along a clear line. It fades with range and blindness. Her charging lantern still lights the visible ground and casts rock shadows when you hide behind cover. Build her arena with rocks only, because the flash also treats ruins and trees as cover.

## Permanent kill (Deferred)

Build this only when the owner asks.

Store felled bosses on the traveler as map name plus position, as `soul_bud.Bud` does for its map. Add the list to `traveler_persists_death` and to `save_slots.Checkpoint` as an optional field, so old saves still load. Handle map renames in `Checkpoint.renameMap`. Remove felled bosses in three places: `placeLiveFoes`, `Checkpoint.restore` and `cave_travel.swapMap`. In `swapMap`, do it after `takeTraveler`, because the new map's foes are placed first. She must stay dead after rest, map travel, reload and a map rename.

## Verification

- Use the [shared build and test commands](VERIFY.md#build-and-verify) and [encounter and HUD checks](LANTERN_HUD_PLAN.md).
- Test mechanics with asserted numbers: reach, damage, timers and cover. Never write a bot that plays the fight to judge balance.
- Capture and look at every visual: each attack mid-swing, the swell, the burst, the soft tail, Blinded, both phases, death, and one half-faded frame each way. Start with `captureMotherLantern` in [shot.zig](../src/shot.zig).
- Follow [game captures and timing](VERIFY.md#game-captures-and-timing) for desktop restrictions and renderer checks.
