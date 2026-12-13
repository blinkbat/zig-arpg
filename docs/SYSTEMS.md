# Character systems

## Equipment and attributes

Open the Tome for **Stats** and **Equipment**. Each hand has its own active slot, and cycling during play skips empty slots. A two-handed weapon stows the other hand's item until you switch away. The Equipment page shows which slots are active and stowed. [Tome and progression panels](../src/character_view.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, spear and bow damage |
| Intelligence | Firebolt damage, maximum mana and mana recovery |
| Luck | Eligible item drops, including the Pib's Cracked Soul |

Bows, poleaxes, spears and staves use both hands. A wand leaves a hand free and a staff increases spell potency. The weapon determines the scaling attribute and the move determines its base damage, stamina cost, stun and knockback. A heavy sword swing still scales with Dexterity. Casting spends mana as well as stamina. Firebolt stops at the first foe or solid cover. [Attributes and combat](../src/game.zig) · [Gear and grips](../src/progression.zig)

Running, attacks, dodges and blocks draw from the same stamina pool. Recovery pauses after exertion and slows while guarding. A successful parry restores stamina. Life and mana flasks restore their respective resources when the drink finishes. Rolling or being staggered interrupts the drink and preserves the charge. Shortly after you first take damage, a tutorial pauses the game and shows how to use your Life flask. Bow arrows carry through crystal rests and death.

Slime poison lingers after combat, slowly draining health until it wears off or you rest at a crystal.

## Progression

While resting at a crystal, open **Progression** to memorize Firebolt in **Spells** or spend souls on a point in **Passives**. Allocate points on nodes connected to the root through owned nodes. A refund returns the point to the unspent pool if every remaining node still connects to the root. The shared node table drives the diagram, prerequisites and attribute bonuses. Saves identify nodes by stable IDs. [Passive tree](../src/progression.zig)

## Rest, death and saves

Touching a crystal sets your respawn point as you sit down. Resting replenishes resources and flasks, clears poison and returns foes to their posts. The crystal hovers above its base shards and glows from within. Faint blue motes drift around it and brighten during a rest.

After death, the scene fades to grayscale. “YOU DIED” fades in, then warps and partially disintegrates like the area title. You automatically return to the last crystal you touched, even across maps. If you have yet to touch a crystal, you return to the map start. Death costs your souls and keeps opened chests, collected items and explored terrain in the current run.

A crystal rest writes the active slot to Wanderer app data. Equipment, passive and spell changes made while seated also update the checkpoint. Continue restores the traveler and clock at the checkpoint and resumes that map's chests, pickups, cleared vines, gates, bridges, cave-ins, dialogue and trigger state, along with return-door links. The previous checkpoint is kept if the current map or a required return map has no saved name. Other visited maps are retained in memory for the current session. Editor playtests use their own character and skip checkpoint writes. [Checkpoint data](../src/save_slots.zig) · [Run and save flow](../src/main.zig)

## Foe pursuit and rewards

Foe territory starts at the spawn. Split slimes inherit their parent's home. When the hero escapes its territory, the foe can finish its committed move before returning with its remaining health. It chases again if it rediscovers the hero nearby. Ground foes route around obstacles, flying foes fly home, and a foe that runs out of return time settles where it stops.

A defeat awards the foe's souls immediately. An eligible item rolls separately, with Luck affecting the chance. A successful drop must be collected. Placed pickups and chest contents come from the map. [Combat simulation](../src/game.zig) · [Foe development](FOES.md)

Chest contents use the standard pickup glow. Ground and chest pickups use **Take item**. The first pickup of each item shows a popup, and later pickups show a toast above the souls counter. Both can stack, and repeat toasts of the same item show a count. Press **Enter** or **A** to dismiss the oldest popup, or the oldest toast when there are no popups. Checkpoints remember which items you have collected. [Loot notifications](../src/hud.zig)

Area titles fade during pause. Pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
