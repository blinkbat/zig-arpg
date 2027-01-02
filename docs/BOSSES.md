# Bosses

Read [Feeling and discovery](DISCOVERY.md) first. References: [Mother Lantern](MOTHER_LANTERN.md) for a fight built around a place, the [Great Twinned Toad](GREAT_TWINNED_TOAD.md) for how much fun the exchange can be, the [Fungal Warden](FUNGAL_WARDEN.md) for a tall boss on planted feet.

## Rules

### The exchange

- Give the player a position worth holding, and make the boss give something up to threaten it.
- Every attack the player survives should earn something, such as a stuck stab or a soft tail.
- Pause after waking and between moves. Repeat an attack only when the player can change what provokes it.
- Keep earlier lessons true in phase two. Change when to step in or save a roll.
- Keep advice off the boss bar and preserve the player's target.

### Tells

- Make attacks distinguishable before the player must act. Change the whole outline for the biggest one.
- Show the preparation in the body. Compare the [Toad's double blink](#what-the-toad-teaches) and [Neruj's lifted knee](CREATURES.md#neruj-in-stride). For weapon attacks, signal with the weapon itself in three stages.

| Stage | What the player sees |
| --- | --- |
| Ready | The weapon moves somewhere it never rests and begins to smolder. This says which attack is coming. |
| Commit | The weapon flares. Tracking continues until the snap, jab or sweep starts moving. |
| Strike | The trail follows the fast swing. |

- Raise weapons beside or in front of the body. The steep camera hides anything behind the head.
- Flare only the striking weapon, with light spreading down the blade. A tip halo disappears at play zoom.
- Signal the end of an opening. Light returns before the soft tail lifts. A stuck tail tugs before coming free.
- For Mother Lantern, check the [fixture minimums](../src/game_fixture.zig) `min_tell` before fast motion and `min_flare_lead` from flare to tell end. Measure from near-peak brightness on the opener and flare onset on the quicker follow-up jab. First contact may come earlier. [Tests](../src/mother_lantern_test.zig)

### Fairness

- Lock the aim of a committed strike and test that a hero who moves clear is missed. For a sustained attack, test where tracking stops and how to escape.
- Sweep the whole posed limb between ticks. A claw can cross the hero in less than one. Test at full reach and against the body.
- Test each attack just inside and just outside its reach from eight directions, and whether it can be parried, blocked or neither.
- Check a low-damage combo against the hero's hurt window, or the second hit never counts.
- Test both edges of each rock shadow in play. Bulbs cast the shadows, but the flash checks the visible fraction of the hero from the boss position.
- Measure visibility to the nearest part of a large body, and check reduced sight separately.
- Keep the ground under a stationary boss fixed. She steps around it as she turns, so her weight reads against the earth.
- If a stun stops a big attack, start part of its cooldown, or it fires again as the stun ends.
- Match the reset to the encounter. Mother Lantern heals fully once the player stays beyond her leash through the grace period. The Toad goes home and keeps his wounds, which is [undecided](GREAT_TWINNED_TOAD.md#not-decided) long term.

### Looks and feedback

- Never use black. Keep color in the deepest shadows, mouths and pupils. Use material reflections for wet surfaces and eyes.
- Work from photos. Real snares are fine, clear, uneven and closely spaced. Even, glowing beads look like fairy lights. Sag web around the trapped body, since straight radial lines look like spokes.
- Concentrate detail where the player looks. Keep broad planes simple and wounds dark.
- Give hazards visible heat: dark sludge, a hot rim, bursting bubbles and steam. A flat bright pool looks like jelly.
- Stagger fractures between stone layers. Chip exposed edges and darken buried ends.
- Show the effort of arriving. Larvae come out staggered on the hero's side. Each hooks the rim before its head shows and slips once.
- Give weak-point hits heavier feedback, more spray and a larger flinch. Give heavy landings dust and a tremor, which also announce the opening.

### Code

- Pose every attack from one function of state and progress, so model, hit zones, trails and tests read one rig. [`posed`](../src/mother_lantern.zig)
- Use `Foe.contacts` for bodies with parts. Each `Contact` has its own radius, height range and `part`.
- Set `Tuning.gait` to `.anchored` to resist movement, block every dodge and stay out of shared girth and trail sizes.
- Set `Tuning.boss` for the wide health bar in `hud_meters.BossMeter`. Anchored bosses keep the bar beyond the leash radius.
- Blend into each move and start recovery at the final windup pose. Follow joints through transitions in a test.
- Store motion as plain `Foe` fields for exact replay. Draw random numbers only for active effects.
- Check materials at full stretch and keep coordinates in band with `paper.uv`. Her claw turned half black beyond 3.5 metres when UVs entered the next material.
- Use a separate test map and a test file that sets up each attack directly.

## Build order

1. [Register the foe](FOES.md#adding-a-foe) and [judge the model in the play view](CREATURES.md) before animating. The owner settles its Look in the editor. Never overwrite the saved values in `looks.json`.
2. Check [animation coverage](CREATURES.md#animation-coverage). Pose every attack and its recovery. Include the joins between combo hits, phase changes, interrupts, exhaustion and death where they occur.
3. Add the solid body and hit zones, then close attacks, then the signature attack. Stop after each step the owner needs to play.
4. [Review each attack](CREATURES.md#review-a-change) from the [play camera](VERIFY.md#creature-shots) in daylight and in the light where the player meets the boss, including any the boss produces.

## What the Toad teaches

Behind him is dangerous while he's choosing a move, because he can throw his whole weight backward. It's safe while he blows flies, because his feet are braced. He tracks you to his flank, then stops, and you can keep hitting while he slumps and takes two breaths.

| What makes the exchange work | What to preserve in another fight |
| --- | --- |
| At rest his heads blink out of step. Before a lash all three eyes blink twice together. | Show ordinary movement first, so a break in rhythm signals danger. |
| He finishes a bound before choosing. Lingering in front invites three swats. Parrying stops them. | Make time in a position matter, with a deliberate defense for staying close. |
| On his back he threatens alternate flanks, leaves both ends open and spares anyone already crushed. He rises facing the other way. | Let recovery change the next exchange. Show which parts still hurt and where to approach. |
| At half health the lash keeps its double blink and one hit despite lingering tongues. The second leap aims again, lands sooner and hits less hard. | Preserve earlier lessons while changing the timing. |
| Dense flies can kill through a shield. Bites leave you free to run and weaken as the swarm thins. | Let players correct mistakes during sustained danger. Show when and where it ends. |

**Review one exchange from both sides.** In a [fixture](../src/toad_test.zig), vary only arrival time, side or defense. Roll at takeoff and he follows. Roll near the first peak and he lands where you were. Preserve lock and landing weight in both. Test [move selection](../src/toad_ai.zig) separately from contact, since a moving tongue can catch someone who steps inside lash range. Then ask the person playing what they noticed and what they'd try next.
