# Ljósa, Mother Lantern

A giant glowworm and the first boss. Play both phases with `.\run.cmd -- --map worlds/test/test_mother_lantern.world`.

[Feeling and discovery](DISCOVERY.md) · [Contributor instructions](../AGENTS.md) · [Bosses](BOSSES.md) · [Foes](FOES.md) · [Verification](VERIFY.md)

## Rules

- Sections marked **Agreed** record the owner's decisions. Ask before changing them.
- Leave final placement, arena design and drops to the owner. She currently appears on the [coast](../worlds/start.world).
- Her [defeat is permanent](#permanent-defeat) for the rest of the run.
- Build her arena with rocks only. The flash also treats ruins and trees as cover.
- A rock shelters you from the flash that breaks it.
- She cannot start a flash while the hero is trapped. Falling threads delay it too.
- No marker shows where spit lands. Leave the boss bar free of instructions.
- Marker, facing, arrows and spells follow the chosen lock point through recovery.
- Eyes always glow, and dim while the tail is soft.
- The larva that nestles against her as she dies belongs to her pose. It has no combat or lock-on target.

## The fight (Agreed)

Placement sets her initial facing. She turns to follow you around her fixed burrow. Hits anywhere hurt her. The **lantern**, two glowing bulbs at the tail tip, takes extra damage.

When the lantern swells, take cover behind a rock. After the burst, her tail falls soft to the floor. She lies spent for a few seconds as her brood starts over the rim. Rush the bulbs or stand back and deal with the larvae.

| Attack | Phase | What happens |
| --- | --- | --- |
| Flash | 1, 2 | The bulbs swell and light the arena, then burst. It wounds and blinds a hero she can see. Only rocks should provide shelter in her arena. Shields and facing offer no protection. |
| Spit | 1, 2 | She spits boiling goo at a hero in sight beyond her claws or caught in silk. The ground shows through the dark acid pools. They have a hot yellow-green rim, steam and burst with bubbles, then fade. Leaving a pool stops the damage. Spit also hurts her larvae and any other foe, and pools hurt those on the ground. |
| Larvae | 1, 2 | Up to two larvae follow the landing in phase 1. A separate call fills the group to four. Both limits grow in phase 2. |
| Pincer snap | 1, 2 | Fast, short tell, close range. Sometimes a quick one-two with both claws, each for low damage. |
| Arm sweep | 1, 2 | Very long and wide, with a slow, clear tell and a fast swing. |
| Tail stab | 1, 2 | The point rises high, crashes down for heavy damage and sticks in the ground, giving a small opening on the bulbs. |
| Sticky threads | 2 | A few thick, wet strands drop from the ceiling and root you. |

**Blinded.** One flash fills the buildup bar. Even at the rim, sight shrinks until Mother Lantern disappears. Brightness and color return with sight. Close hits briefly stun. Hit or miss, the tail softens and the rest of the room goes dark.

**Threads.** Attack, heavy attack, dodge, parry, guard, interact or drink to shorten the root. Movement and target changes have no effect. The root expires on its own. Goo dissolves silk.

**Phase 2** starts at half health. Flashes come faster, waves get bigger, threads begin, and the tail swings to a new side after each soft window. Each flash damages the [brittle boulders](MAP_EDITOR.md#rocks) it lights.

**Outcomes.** If the hero dies while she lives, she returns to full health and phase 1. Her death kills nearby larvae, counting summoned larvae by home and roaming ones by position. On death or retreat, her spit, puddles and silk fade. Other Mothers keep their hazards.

## Look (Agreed)

Her coral eyes and pale gold bulbs stand out against slate armor and an ivory body. The [shared Look](../src/assets/looks.json) sets the colors for her model and lights.

- **Head:** about three times hero height. Upright insect head, concave brow, tapering chin, two large oval glowing eyes at the sides, two tall antennae with side barbs.
- **Body:** roundish thorax over a pale, ringed, segmented body that rises from the hole. Head, pincers and tail have darker armor.
- **Arms:** two jointed arms, each ending in a long scythe-like claw with a fine point. Claws and feet darken toward their tips, keeping their own colors.
- **Tail:** thick and segmented. It leaves the back of the hole, arches up like a scorpion's and comes down on one side. It narrows to two bulbs, one above the other, then a long thin point.
- **Burrow:** body and tail rise from a single dark opening. A low lip of cracked earth slopes out into uneven fans of loose soil. You can walk up to the rim and reach her with a sword.
- **Legs:** six thin jointed legs step around the rim as she turns, brace before the sweep and go slack while the tail is soft. Hitting one counts as hitting the body.
- **Planes:** broad and unbroken on the head and chest, so eyes and lantern stay prominent. The earth keeps its color when a hit lights her shell.
- **Threads:** a strong central line with a few wet drops and paler branching strands. Uneven spokes and sagging arcs wrap a caught hero and leave the silhouette visible.
- **Larva (from David's sketch):** a squat beetle grub that is mostly mouth. The head is a blunt, open barrel ending in a thick oval lip, with two rows of jagged triangular teeth in a deep blue-gray throat. A round eye knob sits on each side just behind the lip. A smooth collar joins it to a plump teardrop shell, split by one seam along the back, with short crease arcs on each half and a row of dots beside the seam. Three short hooked legs per side curl down and in. The shell ends in one small upturned barb.

**Motion**

- **At rest** her thorax expands, with head and tail a beat later. She strains against a planted claw, the elbow buckles and the lantern dims. She blinks unevenly. Larvae huddle around the rim of the [practice map](../worlds/test/test_mother_lantern.world) before the fight.
- **Bulbs.** A pulse of light travels from the larger sac to the smaller. She trembles as the lantern swells and shudders when the flash lands.
- **Antennae** grope and flick on their own rhythms and take part in every attack: one lays back while the other points before a claw strike, both trail a sweep, reach forward for a stab, fold flat before a flash, whip forward with a spit, light up and circle to call threads, and thrash in the heave at half health. They snap back when she is hit and loll while stunned.
- **Death.** She heaves and spits a few harmless drops. Her claws slip and fold over the rim, her tail curls around the burrow and her antennae sag. Four pulses grow weaker. After the last light one small larva climbs out, nudges her cheek and nestles against her. Then the player can cross the burrow, and both fade as one on the [shared boss timer](FOES.md#death-and-visibility).

## The fight in code

`Lantern.blows` in [`foe.zig`](../src/foe.zig) sets damage, reach and timing. The owner judges difficulty in play.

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
| Flash | She curls up, closes her eyes and folds her claws. The swelling lantern casts rock shadows. | Hits if she sees at least half the hero. The fallen bulbs take their largest damage bonus until light returns. |
| Spit | A bulge travels up her neck and acid wells at her mouth. Her head jerks back as the gob pulls into a teardrop. | The gob splashes and leaves a burning pool. Rocks stop it. |
| Brood | She heaves over the rim. | Larvae crawl out on your side one after another. They cannot bite until they have shaken themselves off. |
| Threads | She looks up. A glint runs down to a wet patch that stays visible as the threads fall. | The longest line reaches the patch and catches on touch. Each struggle shortens the root. Pressing **Use belt item** counts even without a drink selected. Rolling passes through. |

- **Openings.** The stun bar drains slowly while you back off, and each stun adds a little resistance. A stun drops the tail within reach and doubles damage to the body. The exposed-bulb bonus stacks with it.
- **Lock-on.** [Switch lock point](../README.md#controls) selects body or tail tip even while webbed. A raised lantern can be targeted beyond melee reach.
- **Brood.** Summoned larvae bite harder than roaming ones. Both count toward the nearby limit. Her separate brood attack leaves room for more on collapse.
- **Flash timing.** A ready flash takes priority. After the full soft opening, staying within waking range leaves a cooldown for other attacks. Outside it she can chain flashes. Closing before the next charge restores the remaining wait.
- **Attack choice.** When brood and threads both qualify, skip the last one used. A trapped hero in sight draws a ready spit even up close. Regular moves favor variety until the hero stays in snapping range, where snaps and one-twos can repeat. Backing away resets that.
- **Rocks.** The Coast arena has three boulders that break on the first damaging flash and two on the second. Uncracked boulders stay intact. When she gives up, rocks she last damaged mend once the hero and occupied ladder feet are clear. Rest restores all of them.
- **Sight.** Her beacon extends night sight along a clear line and fades with range and blindness. Behind cover, the charging lantern still lights visible ground and casts rock shadows.
- **Effects.** She bleeds a pale, luminous green. Strands share their opacity across neighboring pixels as the camera moves. The web's shiver is independent of how long the fight has lasted.

## Verification

- Follow [build and test](VERIFY.md#build-and-verify), [encounter and HUD checks](LANTERN_HUD_PLAN.md) and [desktop capture rules](VERIFY.md#game-captures-and-timing).
- Assert reach, damage, timers and cover. Leave balance to human play.
- In the [boss fixtures](../src/shot_bosses.zig), use `captureMotherLantern` for the model and turns, then `captureLanternFight` for mid-swing poses, swell, burst and Blinded. Check the soft tail and both phases separately.
- The full capture run calls `captureBosses` with sheets enabled. Both `mother-lantern-death.png` and `mother-lantern-death-close.png` end halfway through the fade out. Check a half-faded frame on the way in separately.

## Permanent defeat

Like other bosses, a defeated Mother stays dead. The next crystal save records her defeat even on another map. Her linked doors clear before the game checks where the hero can stand on return. [World progress](SYSTEMS.md#rest-death-and-saves)
