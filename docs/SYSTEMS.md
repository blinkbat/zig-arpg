# Character systems

The hero starts with equal attributes and develops them through the shared passive tree. The HUD shows current health, stamina and mana against the hero’s own maximums.

| Attribute | Role | Where it applies |
| --- | --- | --- |
| Vitality | Maximum health | The hero starts at full health. A flask restores a fixed amount up to that maximum. |
| Endurance | Maximum stamina and recovery rate | Running, attacking, dodging, and blocking draw from the same pool. Endurance scales both ordinary and guarded recovery. |
| Strength | Heavy-weapon damage | Applies to mace and poleaxe strikes. |
| Dexterity | Light-weapon damage | Applies to sword and spear strikes and bow shots. |
| Intelligence | Spell damage, maximum mana, and mana regeneration | Applies to Firebolt and the mana pool. |
| Luck | Chance for an eligible foe to drop an item | Applies to the Pib’s Cracked Soul roll on defeat. |

## Attacks and recovery

The weapon determines the damage attribute. The move determines base damage, stamina cost, stun buildup, and knockback. A heavy sword swing uses Dexterity and retains the heavy move’s stronger stun and knockback. Stunned foes take bonus damage on the scaled hit.

Endurance raises both stamina capacity and recovery rate, each by its own formula. The usual recovery delay still applies after exertion, and holding guard slows recovery. A successful parry restores stamina up to the hero’s maximum.

Changing a hand’s active slot leaves the other hand’s configured slot in place. A two-handed item stows the other item until that hand is free. The Equipment panel shows the active and stowed slots.

## Pursuit and escape

Foe territory starts at the spawn. Split slimes inherit their parent's current home. If the hero stays outside a foe's territory through the grace period, the foe finishes any committed move and heads home with its remaining health. A returning foe that spots the hero nearby gives chase and uses its normal attacks. When it loses the hero, it resumes the trip home. Ground foes route around obstacles and flying foes fly back. A foe that runs out of time on the return settles where it stops.

## Rewards

Defeating a foe awards its soul payout immediately. A foe with an item drop also rolls against its own drop chance, scaled by Luck. A successful roll leaves an item on the ground for the player to collect. Map-placed pickups and chest contents come from the map.

## In the code

The `Stats` type in [game.zig](../src/game.zig) owns the starting attributes and scaling formulas. The same file defines moves, foe rewards, and the combat paths that use them. The resource meters in [hud.zig](../src/hud.zig) read their maximums from the active hero.

The shared node table in `progression.zig` drives the diagram, node details, connectivity and derived attributes. Resting at a crystal writes the run's checkpoint to its slot in the Wanderer app-data folder. Changes to your equipment, passives and memorized spell while seated also update that checkpoint. Continue restores the traveler at the crystal and resumes that map's chest, pickup, cleared-vine, bridge, cave-in, dialogue, trigger and return-door progress. Each saved allocation refers to a stable node ID. Map travel keeps visited maps in memory for the current play session. Editor playtests keep their own progression and skip checkpoint saves. [Progression code](../src/progression.zig)

## Equipment and passives

### Weapons and spells

Each hand has equipment slots that the player can cycle independently during play. A wielded two-handed weapon puts the other item away until the player switches back. The weapon class determines the scaling attribute.

| Weapon | Grip | Scaling |
| --- | --- | --- |
| Sword | One hand | Dexterity |
| Bow | Two hands | Dexterity |
| Mace | One hand | Strength |
| Poleaxe | Two hands | Strength |
| Spear | Two hands | Dexterity |
| Wand | One hand | Intelligence through the spell. Leaves a hand free for a buckler. |
| Staff | Two hands | Intelligence through the spell. Improves spell potency more than the wand. |

Combat actions spend stamina. Casting also spends mana. Memorize Firebolt at a crystal and cast it through a wand or staff. Hold the heavy-attack control, or the left-hand action for an off-hand wand, to charge while moving slowly and fire on release. Firebolt stops at the first foe or solid cover.

### Crystal progression

While resting at a crystal, press **C** or **click the right stick** to open Progression. The same shortcut works in an editor playtest. The tree starts from a common root with routes toward Strength, Dexterity, and Intelligence and links between branches. Spend souls to earn a point and use it on a node connected to the root through owned nodes.

Refund at a crystal to return a point to the unspent pool when every remaining purchased node can still reach the root.

### Reference findings

- **Soulslike** uses one hub with three directions, routes between branches, and geometric controller navigation. Its drawing and unlock checks read the same links. Wanderer can reuse those patterns with its banked point pool. See `zig-soulslike/src/play/passivetree.zig` and the passive-tree section of its `AGENTS.md`.
- **Roguelike** keeps locked nodes inspectable and gives focus, reachability, and ownership distinct visuals. It also uses stable identities in saves and separates selection from purchase. See `zig-roguelike-scratch/docs/POE2_PASSIVE_TREE.md` and `docs/DIABLO2_SKILL_TREE.md` in that project.
- **Path of Exile** supplies the shared graph model. **Path of Exile 2** extends it with weapon-set specialization. Wanderer starts with one allocation shared across hand swaps and uses cross-links to let builds mix directions. **Diablo II** is a reference for making prerequisites clear on the diagram and in node inspection. [Path of Exile tree](https://www.pathofexile.com/passive-skill-tree) · [Path of Exile 2 overview](https://store.steampowered.com/app/2694490/Path_of_Exile_2/) · [Diablo II manual](https://download.blizzard.com/pub/misc/Diablo%20II%20Manual.pdf#page=16)

The off-hand orb remains a design idea.
