# Ljósa, Mother Lantern

Mother Lantern, a giant glowworm, is the first boss. Both phases are playable with `.\run.cmd -- --map worlds/test/test_mother_lantern.world`. She respawns like other foes until the owner requests [permanent kills](#permanent-kill-deferred).

Sections marked **Agreed** record the owner's decisions, so ask before changing them.

[Feeling and discovery](DISCOVERY.md) · [Contributor instructions](../AGENTS.md) · [Foes](FOES.md) · [Verification](VERIFY.md) · [Map schema](MAP_EDITOR.md) · [UI wording](UI_COPY.md)

## The fight (Agreed)

Placement sets her initial facing. She turns to follow you around her fixed burrow. Hits anywhere hurt her. The **lantern**, two glowing bulbs at the tail tip, takes extra damage.

When the lantern swells, take cover behind a rock. After the burst, her tail falls soft to the floor. She lies spent for a few seconds as her brood starts over the rim. Rush the bulbs or stand back and deal with the larvae.

| Attack | Phase | What happens |
| --- | --- | --- |
| Flash | 1, 2 | The bulbs swell and light the arena, then burst. It wounds and blinds a hero she can see. Only rocks should provide shelter in her arena. Shields and facing offer no protection. See [how cover works](#the-fight-in-code). |
| Spit | 1, 2 | She spits boiling goo at a hero in sight beyond her claws or caught in silk. The ground shows through the dark acid pools. They have a hot yellow-green rim, steam and burst with bubbles, then fade. Leaving a pool stops the damage. |
| Larvae | 1, 2 | Up to two larvae follow the landing in phase 1. A separate call fills the group to four. Both limits grow in phase 2. |
| Pincer snap | 1, 2 | Fast, short tell, close range. Sometimes a quick one-two with both claws, each for low damage. |
| Arm sweep | 1, 2 | Very long and wide, with a slow, clear tell and a fast swing. |
| Tail stab | 1, 2 | The point rises high, crashes down for heavy damage and sticks in the ground, giving a small opening on the bulbs. |
| Sticky threads | 2 | A few thick, wet strands drop from the ceiling and root you. |

**Blinded.** One flash fills the buildup bar. Even at the rim, sight shrinks until Mother Lantern disappears. Dark motes spiral around the hero’s head. Brightness and color return with sight. Close hits briefly stun. Hit or miss, the tail softens and the rest of the room goes dark.

**Threads.** Attack, heavy attack, dodge, parry, guard, interact or drink to shorten the root. Movement and target changes have no effect. The root expires on its own. Goo dissolves silk. She cannot start a flash while you're trapped.

**Phase 2** starts at half health. Flashes come faster, waves get bigger, threads begin, and the tail swings to a new side after each soft window. Each flash damages the [brittle boulders](MAP_EDITOR.md#rocks) it lights.

**Outcomes.** Hero death restores her health and phase 1. Her death kills nearby larvae, counting summoned larvae by home and roaming ones by position. On death or retreat, her spit, puddles and silk fade. Other Mothers keep their hazards.

### Not decided

She currently appears on the [coast](../worlds/start.world). Leave final placement, arena design and drops to the owner.

## Look (Agreed)

Her coral eyes and pale gold bulbs stand out against slate armor and an ivory body. The [shared Look](../src/assets/looks.json) sets the colors for her model and lights.

- **Head:** about three times hero height. Upright insect head, concave brow, tapering chin, two large oval glowing eyes at the sides, two tall antennae with side barbs.
- **Body:** roundish thorax over a pale, ringed, segmented body that rises from the hole. Head, pincers and tail have darker armor.
- **Arms:** two jointed arms, each ending in a long scythe-like claw with a fine point. The claws and feet darken toward their tips, keeping their own colors from the Look editor.
- **Tail:** thick and segmented. It leaves the back of the hole, arches up like a scorpion's and comes down on one side. It narrows to two bulbs, one above the other, then a long thin point.
- **Burrow.** The body and tail rise from a single dark opening. A low lip of cracked earth slopes out into uneven fans of loose soil. You can walk up to the rim and reach her with a sword.
- **Legs.** Six thin jointed legs step around the rim as she turns, brace before the sweep and go slack while the tail is soft. Hitting one counts as hitting the body.

Broad, unbroken planes on the head and chest keep the eyes and lantern prominent. The **Shade variance** control gives fine adjustments at the low end and still reaches full strength. The earth keeps its color when a hit lights her shell.

**Motion and effects**

- Her thorax expands as she inhales. The head and tail follow a beat later. Shivers run from chest to chin and tail. At rest she strains against a planted claw. Her elbow buckles, her head sinks and the lantern dims. She blinks unevenly. As she recovers, the arch lifts, the bulbs drift after it and the point curls back. On the [practice map](../worlds/test/test_mother_lantern.world), larvae huddle around the rim before the fight.
- The two sacs narrow where they meet. A pulse of light and motion travels from the larger sac to the smaller one. She trembles as the lantern swells for a flash and shudders again when it lands.
- Her heave at half health kicks up dust along the rim.
- Her antennae grope the air at rest and flick once or twice, each on its own rhythm. They take part in every attack: one lays back while the other points before a claw strike, both trail a sweep, reach forward for a stab, fold flat before a flash, whip forward with a spit, light up and circle to call threads, and light up and thrash in the heave. They snap back when she is hit and loll while she is stunned. Eyes always glow, and dim while the tail is soft.
- As she dies, Ljósa heaves and spits a few harmless drops of acid. They fade in the air without leaving a puddle. Her claws slip one after the other and fold over the rim. Her tail curls around the burrow as her head drops and her antennae sag. Four pulses grow weaker and farther apart. After the last light goes out, one small larva climbs out, nudges her cheek, waits and nestles against her. It belongs to her pose and has no combat or lock-on target. The brood that fought alongside her still dies.
- Once the larva settles, the player can cross the burrow. Mother and larva stay together and fade as one on the [shared boss timer](FOES.md#death-and-visibility). See `mother-lantern-death.png` and `mother-lantern-death-close.png` in the capture set.

- **Threads:** Each snare has a strong central line with a few wet drops and paler branching strands. Uneven spokes and sagging arcs wrap a caught hero and pull upward, leaving the silhouette visible.
- **Larva (from David's sketch):** a squat beetle grub that is mostly mouth. The head is a blunt, open barrel ending in a thick oval lip, with two rows of jagged triangular teeth in a deep blue-gray throat. A round eye knob sits on each side just behind the lip. A smooth collar joins it to a plump teardrop shell, split by one seam along the back, with short crease arcs on each half and a row of dots beside the seam. Three short hooked legs per side curl down and in. The shell ends in one small upturned barb.

## The fight in code

The owner judges difficulty in play. `Lantern.blows` in [`foe.zig`](../src/foe.zig) sets damage, reach and timing.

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
| Sweep | The claw winds back high at her side and flares. | She leans across the rim. The whole arm hits once per sweep and can be blocked. |
| Stab | The tail rears over her. The point flares and dust jumps at the mark when the aim locks. | Hits close to the mark. The point then sticks, and the bulbs take extra damage until it tugs free. |
| Flash | She curls up, closes her eyes and folds her claws. The swelling lantern casts rock shadows. | Sparks mark the burst. The flash hits if she sees at least half the hero. The fallen bulbs take their largest damage bonus until light returns. |
| Spit | A bulge travels up her neck and acid wells at her mouth. Her head jerks back as the gob pulls into a teardrop, shedding drops and steam. A strand hangs from her chin. | The gob splashes and leaves a burning pool. Rocks stop it. No marker shows where it lands. |
| Brood | She heaves over the rim. | Larvae crawl out on your side one after another. Each hooks the rim, gapes, slips, hauls itself over and flops down. They cannot bite until they have shaken themselves off. |
| Threads | She looks up. A glint runs down to a wet patch that stays visible as the threads fall. | The longest line reaches the patch and catches on touch. Each struggle tugs the web and shortens the root. Rolling passes through. |

- **Openings.** Heavy blows build stun gradually. The bar drains slowly while you back off, and each stun adds a little resistance. A stun drops the tail within reach and doubles damage to the body. The bonus for exposed bulbs stacks with stun damage.
- **Lock-on.** [Switch lock point](../README.md#controls) selects body or tail tip even while webbed. Marker, facing, arrows and spells follow the choice through recovery. A raised lantern can be targeted beyond melee reach. Leave the boss bar free of instructions.
- **Blood.** She bleeds a pale, luminous green that pools beside her wounds.
- **Brood and spit.** Summoned larvae bite harder than roaming ones. Both kinds count toward the nearby limit. Her separate brood attack leaves room for more larvae on collapse. Her acid loses some color as it pools, with a bright rim around the burning area.
- **Silk.** Strands share their opacity across neighboring pixels as the camera moves. Drops travel with the falling tip and slowly merge into it. The web shivers with each tug, independent of how long the fight has lasted.
- **Flash timing.** A ready flash takes priority. After the full soft opening, staying within waking range leaves a cooldown for other attacks. Outside it she can chain flashes. Close before the next charge to restore the remaining wait. Falling threads or a trapped hero delay the flash.
- **Attack choice.** When brood and threads both qualify, skip the last one used. A trapped hero in sight draws a ready spit even up close. Regular moves favor variety until the hero stays in snapping range, where snaps and one-twos can repeat. Backing away resets that preference.
- **Rocks.** A rock shelters you from the flash that breaks it. The [Coast arena](../worlds/start.world) has three boulders that break on the first damaging flash and two that break on the second. Uncracked boulders remain intact. When she gives up, rocks she last damaged mend once the hero and occupied ladder feet are clear. Rest restores all [brittle boulders](MAP_EDITOR.md#rocks).
- **Sight.** Her beacon extends night sight along a clear line. It fades with range and blindness. Her charging lantern still lights the visible ground and casts rock shadows when you hide behind cover. Build her arena with rocks only, because the flash also treats ruins and trees as cover.

## Permanent kill (Deferred)

Only implement on owner request. Track kills by map name and position like `crystalline_bud.Bud`. Add the list to `traveler_persists_death` and an optional `save_slots.Checkpoint` field for compatibility. Update `Checkpoint.renameMap`. Remove defeated bosses in `placeLiveFoes`, `Checkpoint.restore` and `cave_travel.swapMap`. In `swapMap`, wait until after `takeTraveler` because foes load first. Test rest, travel, reload and map rename.

## Verification

- Follow [build and test](VERIFY.md#build-and-verify), [encounter and HUD checks](LANTERN_HUD_PLAN.md) and [desktop capture rules](VERIFY.md#game-captures-and-timing).
- Assert reach, damage, timers and cover. Leave balance to human play.
- Inspect [`captureMotherLantern`](../src/shot_bosses.zig) for each mid-swing, swell, burst, soft tail, Blinded, both phases, death and a half-faded frame in each direction.
