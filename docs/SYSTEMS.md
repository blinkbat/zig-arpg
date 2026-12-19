# Character systems

## Movement

When aiming or locked on, the hero pushes off the trailing boot and lands on the leading boot to move sideways. Guarding keeps the step low. The hop only changes the pose. It gives no dodge protection and clears no obstacles. [Hero motion](../src/hero_motion.zig)

## Equipment and attributes

Each hand has an active slot, and cycling skips empty slots. Bows, poleaxes, spears and staves stow the other hand's item until you switch away. [Tome and progression panels](../src/character_view.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, spear and bow damage |
| Intelligence | Spell damage, maximum mana and mana recovery |
| Luck | Eligible item drops, including the Pib's Cracked Soul |

A wand leaves a hand free and a staff boosts spell potency. The weapon sets the scaling attribute for all its moves. Each move sets base damage, stamina cost, stun and knockback. Casting also spends mana. [Attributes and moves](../src/hero_action.zig) · [Gear and grips](../src/progression.zig)

| Spell | Cast | Charged |
| --- | --- | --- |
| Firebolt | Flies until it meets a foe or solid cover. | Holds the bolt until you release it. |
| Arc | Strikes the nearest foe ahead, or your locked target, then jumps to one more nearby. Shorter reach than Firebolt. | Hits harder for extra mana. If the first strike hits a wading foe or open water, it shocks everyone wading nearby in that pool, including you. |

With a wand in the left hand, tap to cast Arc or hold until it is ready to charge it. The charge follows connected water around corners but stops at dry ground, waterfalls and the edge of its range. [Arc](../src/arc.zig)

Running, attacks, dodges and blocks spend stamina. Recovery pauses after exertion and slows during guard. If you try an action you cannot afford, try to sprint while exhausted, or run out of stamina trying to block a hit, recovery starts right away. A successful parry restores stamina. Flasks restore life or mana when you finish drinking. A stagger or any action you can afford interrupts the drink and preserves the charge. Arrows carry through rests and death.

Mold Slime hits and centipede bites give a large dose of poison or bleed buildup. Each bloat gas pulse deals damage and adds poison buildup. Standing in murkwater shallows gradually builds up poison. Filling a meter starts the corresponding health drain. Partial buildup fades after exposure ends. When Mother Lantern can see at least half of you, her flash wounds you and fills the **Blinded** meter in one burst. Blinded cuts your sight to arm's length for several seconds, even beside a fire. You can lose sight of her at the rim of the burrow. Her threads root you until they give way. [Struggling](MOTHER_LANTERN.md#the-fight-agreed) shortens the hold. [Ailments](../src/ailments.zig)

## Progression

The screen fades out after you sit and returns with the **Crystal** menu on the left. The camera slowly turns around you and the crystal, and comes in closer where hills crowd the seat. The scene has its own retro filter, so your filter choice applies again when you leave. Objects in the way fade, and distant scenery stays visible beyond your usual sight without marking it explored. Outdoors, clouds and stars follow the time of day. The clock stays still while the menu is open. Leaving fades back to the play view as you stand.

Use the directional controls to choose a row and confirm with **Enter** or **A**. Back returns from a submenu and leaves the crystal from the main list.

**Level up** opens the passive tree. Choose a connected node and confirm in the prompt to unlock it with souls. Each point costs more souls than the last. Legacy and refunded points are used first, and a refund leaves the next price unchanged. You can refund a node if the remaining owned nodes stay connected. [Passive tree](../src/progression.zig)

Use WASD, the arrow keys, the left stick, or a click to select a node and center the camera on it. Drag with the mouse or use the right stick to pan. Scroll or hold D-pad up or down to zoom. **Fit view** shows all three branches. You can also inspect the tree in the **Tome**.

**Memorize spells** puts Firebolt or Arc in your spell slot, or clears it. **Allot flasks** moves charges between life and mana from the same pool. **Wait** leaves the crystal and sets the clock to morning or evening while the screen is dark.

| Branch | Attributes | Available bonuses |
| --- | --- | --- |
| Strength | Strength and Vitality | Life regeneration, melee damage, stun and knockback, stagger recovery, cheaper blocks, and less poison and bleed buildup |
| Dexterity | Dexterity and Endurance | Bow damage and range, movement speed, dodge invulnerability, cheaper dodges, sprinting and blocks, melee damage, and stamina from parries |
| Intelligence | Intelligence, Dexterity, Luck, and Vitality | Spell damage, shorter casts, reduced mana costs, and mana regeneration |

The crowned nodes mark capstone positions in every branch. Owned nodes and the links between them glow. The light over the board stays fixed as you pan. Nodes marked **Planned effect** are available to inspect. Some crowned nodes already grant their displayed stat bonus and show a planned capstone effect. [Passive bonuses and layout](../src/passive_nodes.zig)

| Capstone | Effect |
| --- | --- |
| Evergreen | Regain part of the life lost to hits over time. Poison and bleeding damage do not feed this recovery. |
| Earthshaker | Foes you stun stay open longer. |
| Bastion | Recover stamina at the normal rate while holding guard. |
| Last Stand | Survive lethal damage at one life and briefly become immune to damage. Rest at a crystal to restore the charge. |
| Windrunner | Sprint for less stamina. Recovery starts as soon as you stop sprinting. |
| Slipstream | Dodge through mobile foes. Anchored bodies, terrain and solid obstacles still block the dodge. |
| Deadeye | Quick and charged arrows travel faster. |
| Wellspring | Mana keeps recovering while casting or holding a spell charge. |

## Rest, death and saves

Use **Interact** at a crystal to sit and set your respawn point. Resting replenishes resources and flasks, clears poison, bleeding and Blinded, and returns foes to their posts. [Resting](../src/rest.zig)

The rest menu shows the crystal’s name, or **Crystal** if it has none. **Continue** and **New Game** show the area first, the crystal name underneath when available, and playtime beside a picture of the scene. The next rest updates an older save’s picture and crystal name.

On death, a ghostly blue plant with a glowing crystal bud holds your carried souls where you fell. If a foe or obstacle occupies the spot, the bud grows on nearby clear ground. The game checks the spot again when foes return. If no ground is clear, the bud holds the souls and waits for space to grow.

You return to the last crystal you rested at, even across maps, or to the map start if you have yet to rest. Use **Interact** near the bud to recover your souls immediately. If you die again before recovering them, the old bud withers and its souls are lost. A death with no carried souls leaves no new bud. Opened chests, collected items and explored terrain persist in the run.

A crystal rest, waiting, and seated changes to gear, passives, spell memory or flask charges write the active slot to Wanderer app data. **Continue** restores the traveler, clock, any outstanding crystal bud on a named map, map progress and return-door links as of that checkpoint. If the saved seat is blocked, the traveler resumes at nearby clear ground. A save that equips gear its character has not unlocked fails to load. Map progress includes chests, pickups, cleared vines, gates, bridges, dropped ladders, cave-ins, dialogue and triggers. If the current map or a required return map is unnamed, the previous checkpoint stays. Other visited maps persist for the session. Editor playtests use a separate character and skip checkpoint writes. [Checkpoint data](../src/save_slots.zig) · [Run and save flow](../src/main.zig)

## Foe pursuit and rewards

Foe territory starts at spawn. Split slimes inherit their parent's home. Ordinary foes can finish committed moves before returning with their current health. They resume pursuit if they rediscover the hero nearby. The [Great Twinned Toad](GREAT_TWINNED_TOAD.md) keeps his wounds but needs a hit to engage, even on the way home. [Mother Lantern](MOTHER_LANTERN.md) stays at her burrow and heals when she gives up.

Ground foes use [waypoint routes](../src/arena_navigation.zig) with straight hops of at most one leash length and a total path limit of four leash lengths. Fliers fly home. A return timeout lets a stranded foe settle where it stops.

Ground foes detour around a bridge trunk until it lands. When a Caustic Bloat bursts over a fallen bridge or within one step below the deck, its gas settles on the deck. Farther below, the gas settles on the ground or water underneath.

Defeating a foe grants its soul reward immediately. Luck affects a separate roll for eligible drops. Mother Lantern, her summoned brood and the Great Twinned Toad currently give neither souls nor drops. Collect successful drops from the ground. [Drops](../src/loot.zig) · [Combat simulation](../src/game.zig) · [Foe development](FOES.md)

The first pickup of each item shows a popup. Later pickups show a toast above the souls counter. Both stack, and repeat toasts show a count. **Enter** or **A** dismisses the oldest popup, then the oldest toast. Checkpoints remember which items you have collected. [Loot notifications](../src/hud.zig)

Area titles fade during pause. Pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
