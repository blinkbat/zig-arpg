# Character systems

The hero starts with equal, fixed attributes. Leveling is outside the current game. The HUD shows current health and stamina as fractions of the hero’s own maximums.

| Attribute | Role | Where it applies |
| --- | --- | --- |
| Vitality | Maximum health | The hero starts at full health. A flask restores a fixed amount up to that maximum. |
| Endurance | Maximum stamina and recovery rate | Running, attacking, dodging, and blocking draw from the same pool. Endurance scales both ordinary and guarded recovery. |
| Strength | Heavy-weapon damage | Reserved for heavy weapons such as a two-handed sword. |
| Dexterity | Light-weapon damage | Applies to every strike with the starting sword. The planned shortbow belongs to this class. |
| Intelligence | Spell damage, maximum mana, and mana regeneration | Reserved for spellcasting. |
| Luck | Chance for an eligible foe to drop an item | Applies to the Pib’s Cracked Soul roll on defeat. |

## Attacks and recovery

The weapon determines the damage attribute. The move determines base damage, stamina cost, stun buildup, and knockback. A heavy swing with the starting sword therefore uses Dexterity and retains the heavy move’s stronger stun and knockback. Stunned foes take bonus damage on the scaled hit.

Endurance increases stamina capacity faster in percentage terms than it increases recovery rate. The usual recovery delay still applies after exertion, and holding guard slows recovery. A successful parry restores stamina up to the hero’s maximum.

## Pursuit and escape

Foe pursuit is anchored to the original spawn, which split slimes inherit. If the hero stays outside its territory through the grace period, the foe finishes any committed move and attack-moves home with its remaining health. A returning foe that spots the hero nearby breaks from its route, closes to attack range, and uses its normal attacks. When it loses the hero, it resumes the trip to its original spawn. Ground foes can follow routes around obstacles and flying foes fly back. A foe that cannot get home eventually stops trying.

## Rewards

Defeating a foe awards its soul payout immediately. A foe with an item drop also rolls against its own drop chance, scaled by Luck. A successful roll leaves an item on the ground for the player to collect. Map-placed pickups and chest contents come from the map.

## In the code

The `Stats` type in [game.zig](src/game.zig) owns the starting attributes and scaling formulas. The same file defines moves, foe rewards, and the combat paths that use them. The resource meters in [hud.zig](src/hud.zig) read their maximums from the active hero.
