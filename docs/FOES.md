# Foes

How a foe is defined, drawn, placed, fights and dies, and the rules every foe follows so they stay consistent. Values live in the code; this file names where.

## Where a foe lives

| Piece | Place |
| --- | --- |
| Kind | `arena.FoeKind`: one per placeable or split-off variant (`slime_half`, `slime_quarter`). |
| Family | `game.FoeFamily`: one model per family. `Foe.family` maps kinds onto it. |
| Rules | `game.tuning(kind)`: health, speed, girth, blows, dash, splits, poison, fluid, flying (`sac`), ladders, poise, knockback, rewards. A foe with several named blows keeps them in its own table that `tuning` points at, with each blow's movement in a table beside it (`golem_blows`, `golem_moves`). Nothing else restates these. |
| Simulation | `game.Foe`, held in `Game.foes` (`game.foe_slots`). `FoeState` drives it: idle, chase, returning, windup, recover, crouch, dash, fallen, stagger, stunned. |
| Pose | `art.zig` turns a `Foe` into its family's `Pose` (`pibPose`, `slimePose`, `golem.of`, the bloat's inline pose). `art.FoePose` dispatches `bounds` and `dress`. |
| Model | `src/<family>.zig`: the `Pose`, the paper geometry in `dress`, and the family's tests. |

## Adding a foe

1. Add the kind to `arena.FoeKind` and, if it needs a new model, the family to `game.FoeFamily`.
2. Give it a `tuning` entry. Blows carry their own trigger range, reach, zone, tell and recovery.
3. Map placement: `world.zig` groups it with the other foes; `arena.zig` loads it as a `Spawn` with its yaw and `Fitting`. A kind that splits must still fit `game.foe_slots`.
4. Editor: add a `.place(kind)` entry in `editor_panel.zig`, cover the kind in `jitter.scaleRange`, and set its viewer framing in `hero_view.zig`. The editor derives the footprint from foe tuning, yaw from the kind's rotation support, and the pick sphere from the foe's marks.
5. Look: a `wardrobe.Model` with its `Part`s, so the Look tab recolors it and `looks.json` saves it.
6. Model and pose. Add a `Pose` and `dress` in its own file and a `FoePose` variant in `art.zig`. Keep the pose shared with gameplay when it drives a hit, as `Foe.spitterPose` does for the spine muzzle. Define the health bar and lock-on heights in the model file and expose them through `Foe.marks`. Picking and projectile contact use the vertical bounds derived from those heights.
7. Death: its `corpseHold` in `game.Foe`, and the death pose (below).
8. Swings: add the swinging family to `game.SwipeFamily` and return it from `FoeFamily.swipe`. Add its timing and striking edge in `art.foeSwing` and `art.foeEdges`.
9. Coverage: a `shot.zig` scene, a bench scenario when it is costly to draw, and a row in the README's foe table.

## Shape and style

- Low-poly paper figures: `paper.Figure` over a `Map` that poses each point. Broad flat facets, a few per curve.
- Colors come from the model's `wardrobe.Part` pigments, so Look edits restyle every copy. Accent colors are named constants in the model file.
- `dress` is a pure function of the `Pose` plus the flash and tell flags. It touches only the meshes it is given, so foes dress on worker threads.
- Variation is stable. Anything random comes from a seed the foe carries (`Fitting`, `Foe.fate`), never from the frame or a shared generator at draw time.
- Every vertex of every pose stays inside `Pose.bounds` and above the ground. Each model's tests sweep its states and assert both.
- Hit flash and the windup tell glint are applied by `dress` arguments, not by the pose.

## Fighting

- A blow's pose must agree with its hit. If a blow lands at a reach or along an arc, a test asserts the striking point gets there (`golem.zig` tests the slam lane and the sweep circle).
- The windup reads through the pose and tell glint in `art.Actors.look`. For the Mud Golem's overhead slam, the same fist position drives the contact and nearby camera shake.
- Every fast swing draws the same swipe trail as the hero's sword (`art.appendTrail`). `art.foeSwing` names when a family's strike is fast and `art.foeEdges` samples its striking edge. The trail fades in as the swing starts and shrinks away after it lands.
- Particles and stains follow the foe's `fluid`. Blood, goo and mud render as lumpy beads. Bloat ichor streaks through the air.

## Dying

- When a foe leaves a corpse, `Foe.slain` starts counting at zero health and `Foe.fate` is rolled once. Health and stun marks fade at once. The body shows through its family's `corpseHold` before fading. A bloat ruptures into a gas cloud.
- Time since death and `fate` drive the collapse and its variation. Pibs and Mud Golems collapse from their current poses.
- Vary order, timing, direction and spread from `fate`; keep each within ranges that hold the bounds and ground rules for every fate. Tests loop over many fates.
- A corpse settles and idle loops such as ripples or breathing ease to a stop. A Mud Golem's heaps continue sinking into puddles as they fade.
- `corpseShown` controls the body fade and scales sight opacity.

## Drawing

- `Actors` multiplies `corpseShown` by sight opacity for the model, trail and shadow. Independent particles sample fog at their own positions. A foe below full opacity draws through the faded-foe layers.
- A foe out of sight is culled only at zero opacity.
- The Regal Slime uses the slime family pose. Its heal scrunches the body, lights the crown, and sends motes around the outside of the gel shell. The pose tests cover silhouette clearance and the fade at each end of the pulse.

## Verifying

- Tests live in the model file and `art.zig`. Assert bounds, ground clearance, variation across fates, and settling.
- Register captures for new visuals and benchmark scenarios for significant geometry or per-foe work. Follow the project's CPU-only desktop workflow when running checks. [Verification](VERIFY.md)
