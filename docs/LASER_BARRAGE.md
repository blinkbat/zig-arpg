# Laser barrage

A finished attack with no owner. Neruj had it first and it is set aside for a different boss. Nothing in the game fires it. Everything is in [`laser_barrage.zig`](../src/laser_barrage.zig).

[Bosses](BOSSES.md) · [Foes](FOES.md)

## Giving it to a boss

1. Add a move to the boss and use `blow` for its reach, timing and damage.
2. Keep a `Lasers` in `Game`. During the wind-up, call `fire` each time `Timing.volley` goes up, aimed with `launch`.
3. Call `step` every tick and deal `blow.damage` when it returns a direction. Call `quench` when the boss dies, and clear the lasers on a map change.
4. Pass `glows` to the lights and call `draw` with the other effects.
5. Pose the boss for it. Neruj bowed his head while his eyes flared for `Timing.charge`, swept his gaze after the hero as he fired, then went dark and slumped.

## Behavior

The caster fires a long volley of beams that home strongly, arc and bound around the hero. A beam that bounces flies straight for a moment before it homes again and ends after a few bounds. Beams shed embers and light the ground, then flash, spark and smoke on impact. Rolling through them and solid cover both work.
