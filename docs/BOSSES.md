# Bosses

Start with [Feeling and discovery](DISCOVERY.md). Decide what someone might feel watching this creature before combat and what they might learn by taking a risk. Make the evidence visible in the creature, the arena and the result of a hit. Keep the boss bar free of advice. Never move the player's lock to a newly vulnerable part.

[Mother Lantern](MOTHER_LANTERN.md) is the reference for a fight built around a place. The [Great Twinned Toad](GREAT_TWINNED_TOAD.md), our first field boss, is our benchmark for how much fun the exchange itself can be.

## What the Toad teaches

**Run behind him twice.** Once while he can choose his next move, once while he's blowing flies. The first time he can throw his whole weight backward. The second time he's braced his feet. He swings after you, then stops following you as you pass his flank. You can keep hitting him while he slumps and takes two short breaths. The player made the same move both times. Watching what the animal had committed to made the difference.

Build a pair like that into the next fight. Ask where the player wants to stand, when it pays to go there, and what the boss has to give up to threaten that spot. Mother Lantern exposes her tail when she spends her light. The Toad leaves his back open while he empties his lungs. Both let the player recognize and earn the opening before it arrives.

| What makes the exchange work | What to preserve in another fight |
| --- | --- |
| He lets you walk past. You can watch the two heads blink out of step before you ever see all three eyes blink twice together. | Give the player a chance to learn what ordinary movement looks like. A break in that rhythm can announce danger. |
| He finishes a bound before choosing. Duck in front for a hit and leave, or linger through his recovery and invite three swats. A parry can stop the flurry. | Let time spent in a position matter. Give a player who stays close a deliberate answer as well as a way out. |
| He thrashes on his back. The flanks are dangerous in turn, the ends stay open, and someone already crushed is spared a second hit. He rolls up facing the other way. | Let a recovery change the next exchange. Show which part can still hurt. Make the struggle cost the boss something and leave room to approach. |
| The lash keeps its double blink at half health. The tongues linger after the snap but share its one hit. The second leap aims again, comes down sooner and hits less hard. | Keep the lesson the player earned. Change what they have to decide next, such as when to step back in or whether to save another roll. |
| A shield won't save someone who stays in the dense stream. A bite leaves them free to run. The swarm thins as it loses bite. | When danger lasts, preserve the ability to correct a mistake while it's happening. Let the effect show where and when the danger ends. |

**Review one exchange from both sides.** In a [fixture](../src/toad_test.zig), change just the arrival time, side or defense. Roll at takeoff and he can follow you. Roll near the peak of the first leap and he lands where you were. Both attempts should keep the player's lock and give the landing weight. Check [move selection](../src/toad_ai.zig) separately from contact. He won't start a lash at arm's length, yet a tongue already on its way can catch someone stepping in.

In play, ask the person holding the controller what they noticed and what they'd try on the next attempt. A test can establish that their idea works. Only play can tell us whether they want another go.

## Build order

1. [Register the foe](FOES.md#adding-a-foe) and [judge the model in the play view](CREATURES.md) before animating. Let the owner settle its Look in the editor, and never overwrite the saved values in `looks.json`.
2. Pose every attack from one function of state and progress, so the model, hit zones, trails and tests all read the same rig. [`posed`](../src/mother_lantern.zig)
3. Add the solid body and hit zones, then close attacks, then the signature attack. Stop after each step the owner needs to play.
4. Use the [play camera](VERIFY.md#game-captures-and-timing) to check each attack in daylight and in the light where the player meets the boss. Include any light the boss produces.

## Tells

Give each attack a readable preparation, commitment and strike. The Toad opens both mouths for two different attacks. The double blink and swelling tongues announce a lash. Flies gathering in his mouths announce the stream. His stance confirms the difference as his feet stay planted for the lash and spread wide to brace for the stream. Make the difference visible before the player needs to act.

For Mother Lantern's armed attacks, the weapon carries all three stages.

| Stage | What the player sees |
| --- | --- |
| Ready | The weapon moves somewhere it never rests, and begins to smolder. This says which attack is coming. |
| Commit | The weapon flares before the strike. Mother Lantern can still track the hero until her snap, jab or sweep starts moving. |
| Strike | The fast part, with its trail. |

- Mother Lantern's armed moves leave at least 0.35 seconds before the fast part and 0.2 seconds from flare to the end of the tell. [Her tests](../src/mother_lantern_test.zig) measure from near-peak brightness on the opening strike and from the start of the flare on the quicker follow-up jab. First contact can occur earlier.
- Make the biggest attack change the whole silhouette. Before her flash she scrunches up, shuts her eyes and folds her claws while the lantern swells. A changed outline reads at play zoom when a detail does not.
- Make cover believable. A player should be able to trust the rocks’ shadows during the swell. Check both edges of each shelter in play. The shader casts shadows from the bulbs, while the flash checks how much of the hero the boss can see from her position.
- Tell the player when an opening ends. Her light rises just before the soft tail lifts, and the stuck tail tugs before it comes free.
- Raise weapons beside or in front of the body. The play camera looks down steeply, so anything lifted behind the head disappears. Her first snap and sweep were both hidden this way.
- Flare the weapon itself. A halo around the tip was too faint to notice at play zoom, so light spreads down her blade from the tip and keeps the lantern's tint at its peak.
- Keep one meaning for each signal. Only the weapon about to strike flares.

## Looks

- Never use black. Keep color in the deepest shadows, mouths and pupils. Use material reflections for wet surfaces and eyes so the highlight moves with the light and camera.
- Work from a photo of the real thing. Her first threads had evenly spaced glowing beads and looked like fairy lights. Real snares are fine, clear, uneven and close together, with drops that only catch light.
- Detail the one or two places the player looks, and simplify the rest. Her lantern lost its straps and pores. Fine fractures on her face and chest disappeared at play zoom, so the shell now reads as broad planes.
- Keep a wound dark and quiet. A bright zigzag looks like a cartoon, and light in every crack competes with her eyes and lantern.
- Make a hazard look like it hurts. Her first goo was a flat, bright pool that looked like jelly. Deeply colored sludge, a hot rim, bubbles that burst and thick steam say keep out without a marker.
- Wrap a caught body with web that follows its outline and sags. Straight lines from the body to the ground look like spokes.
- Build stone from layers that break at different lines, with chipped edges and darker buried ends. A single flat plate looks like cardboard.
- Let added foes arrive with effort. Her larvae first slid up out of the hole. Now the claws hook the rim before the head shows, the body slips back once, and they come out staggered on the hero's side where the player can see them.

## Fairness

- For a committed strike, lock the aim and test that a hero who moves clear is missed. For a sustained attack, test where tracking stops and how the player can escape.
- What you see is what hits. Sweep the posed limb between ticks, because a fast claw crosses the hero in less than one tick. Count the whole arm and test heroes pressed against the body as well as at full reach. The first snap passed over anyone hugging the rim.
- Test each attack just inside and just outside its reach from eight directions, and test whether it can be parried, blocked or neither.
- Check a low-damage combo against the hero's hurt window. Her second jab lands just after it, or the second hit would never count.
- Keep the ground under a stationary boss fixed. Mother Lantern steps around the rim as she turns, so you can see her weight shift against the earth.
- Measure visibility to the nearest part of a large body. Check reduced sight separately. Mother Lantern’s flash can hide even her nearest part from a blinded hero at the rim.
- Wait a beat after waking and give the player room to act between attacks. Vary the attacks unless repeating one answers a choice the player can change. [Mother Lantern](MOTHER_LANTERN.md#the-fight-in-code) can chain flashes at range. Closing in before the next charge restores the pause.
- If a stun stops a big attack, start part of its cooldown. Otherwise it fires again as soon as the stun ends.
- Match the reset to the encounter. Mother Lantern resets to full health when the player stays beyond her leash through the grace period. The Toad bounds home and calms down, keeping his wounds. His long-term persistence is [undecided](GREAT_TWINNED_TOAD.md#not-decided).

## Payoff

- Every attack the player survives should earn something. Her stab sticks and her flash leaves the tail soft. A stun drops the tail within sword reach.
- Make hits on a weak point feel different: heavy feedback, more spray from the spot that was struck, and a flinch. Ordinary hits get a smaller flinch.
- Give heavy landings weight with dust and a tremor, which also announce the opening.
- Keep the player’s chosen lock point as the weak point opens and closes.

## Code

- Use `Foe.contacts` for bodies with parts. Each `Contact` has its own radius, height range and `part`.
- Set `Tuning.anchored` for a boss that cannot be moved. It leaves the boss out of the shared girth and trail sizes, which every foe pays for, and makes the body solid to every kind of dodge.
- Blend the rig as it enters a new move. Within a move, start recovery at the pose where the windup ends. [Mother Lantern’s continuity test](../src/mother_lantern_test.zig) follows her joints through each attack and fails on a jump.
- Keep the boss's motion as plain fields on `Foe` so replays stay exact, and draw random numbers only when an effect is active. An unconditional draw each tick changes every other effect in the game.
- Check every part at full stretch. Her glowing claw turned half black past 3.5 meters because its texture coordinate ran into the next material. `paper.uv` now keeps each part in its own material at any reach.
- Use a separate test map and a separate test file that sets up the attacks directly. [Fight tests](../src/mother_lantern_test.zig)
- Set `Tuning.boss` for the wide health bar in `hud.BossMeter`. Anchored bosses keep the bar beyond the leash radius.
