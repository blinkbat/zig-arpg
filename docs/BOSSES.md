# Bosses

Start with [Feeling and discovery](DISCOVERY.md). Decide what someone might feel watching this creature before combat and what they might learn by taking a risk. Make the evidence visible in the creature, the arena and the result of a hit. Keep the boss bar free of advice. Never move the player's lock to a newly vulnerable part.

Lessons from building the first boss, [Mother Lantern](MOTHER_LANTERN.md). Start with [Foes](FOES.md) for how to register a foe, and add to this page as each boss teaches something new.

## Build order

1. Build the model and judge it in the play view before animating. Let the owner settle its Look in the editor, and never overwrite the saved values in `looks.json`.
2. Pose every attack from one function of state and progress, so the model, hit zones, trails and tests all read the same rig. [`posed`](../src/mother_lantern.zig)
3. Add the solid body and hit zones, then close attacks, then the signature attack. Stop after each step the owner needs to play.
4. Capture every attack from the play camera, in daylight and in the boss's own light.

## Tells

Each attack needs three readable stages:

| Stage | What the player sees |
| --- | --- |
| Ready | The weapon moves somewhere it never rests, and begins to smolder. This says which attack is coming. |
| Commit | The weapon flares before the strike. Mother Lantern can still track the hero until her snap, jab or sweep starts moving. |
| Strike | The fast part, with its trail. |

- Leave at least 0.35 seconds before the fast part and 0.2 seconds between the flare and the hit. Mother Lantern’s test measures the start of the fast motion and the time from the flare to the end of the base tell for snap, jab, sweep and stab. It does not measure first contact or the follow-up jab. The first snap had a 0.42 second tell, which left a quarter of a second before the claw moved.
- Make the biggest attack change the whole silhouette. Before her flash she scrunches up, shuts her eyes and folds her claws while the lantern swells. A changed outline reads at play zoom when a detail does not.
- Make cover believable. The lantern's light throws the rocks' shadows on the ground using the same cover test as the flash. Let the player make the connection.
- Tell the player when an opening ends. Her light rises just before the soft tail lifts, and the stuck tail tugs before it comes free.
- Raise weapons beside or in front of the body. The play camera looks down steeply, so anything lifted behind the head disappears. Her first snap and sweep were both hidden this way.
- Flare the weapon itself. A halo around the tip was too faint to notice at play zoom, so her blade turns white from the tip down.
- Keep one meaning for each signal. Only the weapon about to strike flares.

## Looks

- Work from a photo of the real thing. Her first threads had evenly spaced glowing beads and looked like fairy lights. Real snares are fine, clear, uneven and close together, with drops that only catch light.
- Detail the one or two places the player looks, and simplify the rest. Her lantern lost its straps and pores. The break in her face went too far the other way, with shards, branches and light inside it, and ended as one thin dark split with a short fork.
- Keep a wound dark and quiet. A bright zigzag looks like a cartoon, and light in every crack competes with her eyes and lantern.
- Make a hazard look like it hurts. Her first goo was a flat, bright pool that looked like jelly. Near-black sludge, a hot rim, bubbles that burst and thick steam say keep out without a marker.
- Wrap a caught body with web that follows its outline and sags. Straight lines from the body to the ground look like spokes.
- Build stone from layers that break at different lines, with chipped edges and darker buried ends. A single flat plate looks like cardboard.
- Let added foes arrive with effort. Her larvae first slid up out of the hole. Now the claws hook the rim before the head shows, the body slips back once, and they come out staggered on the hero's side where the player can see them.

## Fairness

- Lock the aim before the strike. Test that a walking hero who leaves at the lock is missed.
- What you see is what hits. Sweep the posed limb between ticks, because a fast claw crosses the hero in less than one tick. Count the whole arm and test heroes pressed against the body as well as at full reach. The first snap passed over anyone hugging the rim.
- Test each attack just inside and just outside its reach from eight directions, and test whether it can be parried, blocked or neither.
- Check a low-damage combo against the hero's hurt window. Her second jab lands just after it, or the second hit would never count.
- Anchor a boss in space, not only in place. She could spin freely inside the slabs that pin her, which made the slabs look loose and left no safe side. Now she twists within a limit, and the limit follows how she was placed.
- Measure visibility to the nearest part of a large body. Measured to the center, a blinded hero standing at her rim could not see her.
- Pause between attacks, avoid repeating the last one, and wait a beat after waking.
- If a stun stops a big attack, start part of its cooldown. Otherwise it fires again as soon as the stun ends.
- Reset a boss the player leaves: full health, cooldowns cleared, back to rest.

## Payoff

- Every attack the player survives should earn something. Her stab sticks and her flash leaves the tail soft. A stun drops the tail within sword reach.
- Make hits on a weak point feel different: heavy feedback, more spray from the spot that was struck, and a flinch. Ordinary hits get a smaller flinch.
- Give heavy landings weight with dust and a tremor, which also announce the opening.
- Aim the lock at the weak point while it is open.

## Code

- Use `Foe.contacts` for bodies with parts. Each `Contact` has its own radius, height range and `part`. Use `Contact.isCover` to skip non-damageable parts and `Foe.coveredContact` when testing whether a slab screens the target.
- Set `Tuning.anchored` for a boss that cannot be moved. It leaves the boss out of the shared girth and trail sizes, which every foe pays for, and makes the body solid to every kind of dodge.
- Blend the rig into a new state, but not into the recovery of the same attack. The recovery must start where the windup ended. A test steps through each attack and fails on a jump.
- Keep the boss's motion as plain fields on `Foe` so replays stay exact, and draw random numbers only when an effect is active. An unconditional draw each tick changes every other effect in the game.
- Check every part at full stretch. Her glowing claw turned half black past 3.5 meters because its texture coordinate ran into the next material. `paper.uv` now keeps each part in its own material at any reach.
- Use a separate test map and a separate test file that sets up the attacks directly. [Fight tests](../src/mother_lantern_test.zig)
- Anchored bosses get the wide health bar through `hud.BossMeter`.
