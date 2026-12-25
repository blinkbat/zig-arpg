# Bosses

Start with [Feeling and discovery](DISCOVERY.md). What can the player learn by watching, then by risking a hit? Show the evidence in the creature, arena and impact. Keep advice off the boss bar and preserve the player's target.

[Mother Lantern](MOTHER_LANTERN.md) is the reference for a fight built around a place. The [Great Twinned Toad](GREAT_TWINNED_TOAD.md), our first field boss, is our benchmark for how much fun the exchange itself can be. The [Fungal Warden](FUNGAL_WARDEN.md) shows a tall boss who walks on planted feet.

## What the Toad teaches

**Run behind him twice.** While he's choosing a move, he can throw his whole weight backward. While he's blowing flies, his feet are braced. He tracks you to his flank, then stops. You can keep hitting while he slumps and takes two short breaths.

Give the next boss a position like that. When does it pay to stand there? What must the boss give up to threaten it? Mother Lantern exposes her tail when she spends her light. The Toad leaves his back open while he empties his lungs.

| What makes the exchange work | What to preserve in another fight |
| --- | --- |
| At rest his heads blink out of step. Before a lash all three eyes blink twice together. | Let players observe ordinary movement before a break in rhythm signals danger. |
| He finishes a bound before choosing. Lingering in front invites three swats. Parrying stops them. | Make time in a position matter. Give someone who stays close a deliberate defense. |
| On his back he threatens alternate flanks, leaves both ends open and spares anyone already crushed. He rises facing the other way. | Let recovery change the next exchange. Show which parts still hurt and where to approach. |
| At half health the lash keeps its double blink and one hit despite lingering tongues. The second leap aims again, lands sooner and hits less hard. | Preserve earlier lessons while changing when to step in or save a roll. |
| Dense flies can kill through a shield. Bites leave you free to run and weaken as the swarm thins. | Let players correct mistakes during sustained danger. Show when and where it ends. |

**Review one exchange from both sides.** In a [fixture](../src/toad_test.zig), vary only arrival time, side or defense. Roll at takeoff and he follows. Roll near the first peak and he lands where you were. Preserve lock and landing weight in both. Test [move selection](../src/toad_ai.zig) separately from contact. He won't start a lash at arm's length, but a moving tongue can catch someone stepping in.

In play, ask the person holding the controller what they noticed and what they'd try on the next attempt. A test can establish that their idea works. Only play can tell us whether they want another go.

## Build order

1. [Register the foe](FOES.md#adding-a-foe) and [judge the model in the play view](CREATURES.md) before animating. Let the owner settle its Look in the editor, and never overwrite the saved values in `looks.json`.
2. Pose every attack from one function of state and progress, so the model, hit zones, trails and tests all read the same rig. [`posed`](../src/mother_lantern.zig)
3. Add the solid body and hit zones, then close attacks, then the signature attack. Stop after each step the owner needs to play.
4. Use the [play camera](VERIFY.md#game-captures-and-timing) to check each attack in daylight and in the light where the player meets the boss. Include any light the boss produces.

## Tells

Distinguish attacks before the player must act. The Toad opens both mouths for two moves. Planted feet, a double blink and swelling tongues signal a lash. A wide brace and flies gathering in his mouths signal the stream.

Mother Lantern signals readiness, commitment and strike with the weapon itself.

| Stage | What the player sees |
| --- | --- |
| Ready | The weapon moves somewhere it never rests, and begins to smolder. This says which attack is coming. |
| Commit | The weapon flares. Tracking continues until the snap, jab or sweep starts moving. |
| Strike | The trail follows the fast swing. |

- [Mother Lantern’s tests](../src/mother_lantern_test.zig) require at least 0.35 seconds before fast motion and 0.2 seconds from flare to tell end. Measure from near-peak brightness on the opener and flare onset on the quicker follow-up jab. First contact may come earlier.
- Change the whole outline for the biggest attack. Before flashing she scrunches up, shuts her eyes and folds her claws as the lantern swells.
- Test both edges of each rock shadow in play. Bulbs cast the shadows, but the flash checks the visible fraction of the hero from the boss position.
- Signal the end of an opening. Light returns before the soft tail lifts. A stuck tail tugs before coming free.
- Raise weapons beside or in front of the body. The steep camera hid her first snap and sweep behind her head.
- Flare only the striking weapon. A tip halo disappeared at play zoom. Light spreading down the blade kept the lantern tint visible.

## Looks

- Never use black. Keep color in the deepest shadows, mouths and pupils. Use material reflections for wet surfaces and eyes so the highlight moves with the light and camera.
- Use photos. Real snares are fine, clear, uneven and closely spaced. Their drops catch light. Evenly spaced glowing beads looked like fairy lights.
- Concentrate detail where the player looks. Simplify broad planes and keep wounds dark so cracks leave the eyes and lantern prominent.
- Give hazards visible heat. A flat bright pool looked like jelly. Dark sludge, a hot rim, bursting bubbles and steam communicate danger.
- Follow the trapped body's outline with sagging web. Straight radial lines look like spokes.
- Stagger fractures between stone layers. Chip exposed edges and darken buried ends.
- Show the effort of arriving. Stagger larvae on the hero's side. Each hooks the rim before its head shows, then slips once on the climb.

## Fairness

- For a committed strike, lock the aim and test that a hero who moves clear is missed. For a sustained attack, test where tracking stops and how the player can escape.
- Sweep the whole posed limb between ticks. A claw can cross the hero in less than a tick. Test at full reach and against the body, where the first snap passed overhead.
- Test each attack just inside and just outside its reach from eight directions, and test whether it can be parried, blocked or neither.
- Check a low-damage combo against the hero's hurt window. Her second jab lands just after it, or the second hit would never count.
- Keep the ground under a stationary boss fixed. Mother Lantern steps around the rim as she turns, so you can see her weight shift against the earth.
- Measure visibility to the nearest part of a large body. Check reduced sight separately. Mother Lantern’s flash can hide even her nearest part from a blinded hero at the rim.
- Pause after waking and between moves. Repeat attacks when the player can change what provokes them. [Mother Lantern](MOTHER_LANTERN.md#the-fight-in-code) chains flashes at range. Closing before the next charge restores the pause.
- If a stun stops a big attack, start part of its cooldown. Otherwise it fires again as soon as the stun ends.
- Match the reset to the encounter. Mother Lantern resets to full health when the player stays beyond her leash through the grace period. The Toad bounds home and calms down, keeping his wounds. His long-term persistence is [undecided](GREAT_TWINNED_TOAD.md#not-decided).

## Payoff

- Every attack the player survives should earn something. Her stab sticks and her flash leaves the tail soft. A stun drops the tail within sword reach.
- Give hits on a weak point heavier feedback, more spray at the impact and a larger flinch than ordinary hits.
- Give heavy landings weight with dust and a tremor, which also announce the opening.

## Code

- Use `Foe.contacts` for bodies with parts. Each `Contact` has its own radius, height range and `part`.
- Set `Tuning.gait` to `.anchored` to resist movement, block every dodge and exclude the boss from shared girth and trail sizes.
- Blend into each move and start recovery at the final windup pose. [Mother Lantern’s continuity test](../src/mother_lantern_test.zig) follows joints through transitions.
- Store motion as plain `Foe` fields for exact replay. Draw random numbers only for active effects to preserve other sequences.
- Check materials at full stretch. Her glowing claw turned half black beyond 3.5 metres when UVs entered the next material. Keep coordinates in band with `paper.uv`.
- Use a separate test map and a separate test file that sets up the attacks directly. [Fight tests](../src/mother_lantern_test.zig)
- Set `Tuning.boss` for the wide health bar in `hud_meters.BossMeter`. Anchored bosses keep the bar beyond the leash radius.
