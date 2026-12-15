# Character systems

## Equipment and attributes

Open the Tome for **Stats** and **Equipment**. Each hand has an active slot, and cycling skips empty slots. Bows, poleaxes, spears and staves stow the other hand's item until you switch away. The Tome shows active and stowed slots. [Tome and progression panels](../src/character_view.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, spear and bow damage |
| Intelligence | Firebolt damage, maximum mana and mana recovery |
| Luck | Eligible item drops, including the Pib's Cracked Soul |

A wand leaves a hand free and a staff boosts spell potency. The weapon sets the scaling attribute for all its moves. Each move sets base damage, stamina cost, stun and knockback. Casting also spends mana. Firebolt stops at the first foe or solid cover. [Attributes and combat](../src/game.zig) · [Gear and grips](../src/progression.zig)

Running, attacks, dodges and blocks spend stamina. Recovery pauses after exertion and slows during guard. A successful parry restores stamina. Flasks restore life or mana when you finish drinking. A roll or stagger interrupts the drink and preserves the charge. The first-damage tutorial pauses play to show the Life flask control. Arrows carry through rests and death.

The hero's cape billows with each running stride. The hem lifts in staggered folds and settles as the hero slows. [Hero motion](../src/hero_motion.zig)

Slime hits and centipede bites give a large dose of poison or bleed buildup. Each bloat gas pulse deals damage and adds poison buildup. Standing in murkwater shallows gradually builds up poison. Filling a meter starts the corresponding health drain. Partial buildup fades after exposure ends. Resting at a crystal clears buildup and active effects.

## Progression

At a crystal, open **Progression** to memorize Firebolt in **Spells** or buy a point with souls in **Passives**. Unlock nodes connected to the root through owned nodes. Refund a point to the unspent pool if the remaining nodes stay connected. The shared node table drives the diagram, prerequisites and bonuses. Saves use stable node IDs. [Passive tree](../src/progression.zig)

## Rest, death and saves

Use **Interact** at a crystal to sit and set your respawn point. Resting replenishes resources and flasks, clears poison and bleeding, and returns foes to their posts. The crystal's blue motes brighten while you rest.

Death fades the scene to grayscale and animates “YOU DIED” like the area title. You lose your souls and return to the last crystal you rested at, even across maps, or to the map start if you have yet to rest at one. Opened chests, collected items and explored terrain persist in the run.

A crystal rest and seated gear, passive or spell changes write the active slot to Wanderer app data. **Continue** restores the traveler, clock, map progress and return-door links. If the saved seat is blocked, the traveler resumes at nearby clear ground. A save that equips gear its character has not unlocked fails to load. Map progress includes chests, pickups, cleared vines, gates, bridges, cave-ins, dialogue and triggers. If the current map or a required return map is unnamed, the previous checkpoint stays. Other visited maps persist for the session. Editor playtests use a separate character and skip checkpoint writes. [Checkpoint data](../src/save_slots.zig) · [Run and save flow](../src/main.zig)

## Foe pursuit and rewards

Foe territory starts at spawn. Split slimes inherit their parent's home. When the hero escapes, foes can finish committed moves before returning with their current health. They resume pursuit if they rediscover the hero nearby. Ground foes route around obstacles, fliers fly home and a return timeout makes a foe settle where it stops.

Defeats award souls immediately and roll eligible item drops separately, using Luck. Collect successful drops from the ground. Placed pickups and chest contents come from the map. [Combat simulation](../src/game.zig) · [Foe development](FOES.md)

Use **Take loot** to collect everything in one ground pickup or open chest. Arrows refill bow ammunition. The first pickup of each item shows a popup. Later pickups show a toast above the souls counter. Both stack, and repeat toasts show a count. **Enter** or **A** dismisses the oldest popup, then the oldest toast. Checkpoints remember which items you have collected. [Loot notifications](../src/hud.zig)

Area titles fade during pause. Pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
