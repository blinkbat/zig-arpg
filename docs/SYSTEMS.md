# Character systems

## Movement

Aiming or locking on changes sideways movement to a hop from trailing boot to leading boot. Guarding lowers the step. The hop offers no dodge protection or obstacle clearance. [Hero motion](../src/hero_motion.zig)

## Equipment and attributes

In **Tome → Equipment**, the top row pairs two slots per hand. The frame marks focus. Head, chest and boots each hold one piece of found armor. Ring I through Ring IV are inspection only until rings are available.

Choosing a slot opens a grid of the gear that fits it, starting on the piece you have on. Equipped pieces name their slot. The details compare damage with your attributes and memorized spell, with gains in blue and losses in red. Confirm to equip, or confirm the equipped piece to take it off. From the slots, **Remove** takes a piece off directly. Back cancels. Moving a unique weapon frees its previous slot. Actions in progress finish with the original weapon. [Controls](../README.md#controls) · [Review cases](UI_REVIEW.md)

During play, switch weapons independently in each hand. Switching skips empty slots. A left-hand sword takes priority over a buckler in the other hand. The guard and parry buttons then perform light and heavy sword strikes. Bows, poleaxes, spears and staves require both hands. If each hand has a single two-handed weapon, switch to the hand whose weapon you want to draw. [Equipment](../src/equipment_view.zig)

Armor slots open the same grid with the pieces found for them. The screen shows each piece's armor and the total before and after. Added armor always softens a hit, but each point adds a little less than the last. Armor covers blows, projectiles and squeezes. Ailments, gas, lava and acid pools ignore it, and a landed hit always costs some health. Armor stays through death and saves with the character. The hero model does not show it. [Armor](../src/armor.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, spear, bow and hookshot damage |
| Intelligence | Spell damage, maximum mana and mana recovery |
| Luck | Eligible item drops, including the Pib's Cracked Fragment |

A wand leaves a hand free and a staff boosts spell potency. The weapon sets the scaling attribute for all its moves. Each move sets base damage, stamina cost, stun and knockback. Casting also spends mana. [Attributes and moves](../src/hero_action.zig) · [Gear and grips](../src/progression.zig)

Equipment shows damage to the nearest tenth. Each foe keeps fractional damage from weapon hits until it adds up to another point of life lost. A shield tracks its own fractions. Healing to full clears the remainder.

| Spell | Cast | Charged |
| --- | --- | --- |
| Firebolt | Flies until it meets a foe or solid cover. | Holds the bolt until you release it. |
| Arc | Strikes the nearest foe ahead, or your locked target, then jumps to one more nearby. Shorter reach than Firebolt. | Hits harder for extra mana. If the first strike hits a wading foe or open water, it shocks everyone wading nearby in that pool, including you. |

### Items

**Tome → Items** lists what you carry as stacks. Choose a stack, then **Use** one or **Use several** to pick an amount. In the selector, a press past either end wraps around, so the whole stack is one press away. It shows the Fragments gained and the new total.

A **Cracked Fragment** gives Fragments only when used. Unused ones stay with you through death and save with the character. The selector offers only as many as your Fragment total can hold. [Items](../src/consumables.zig) · [Screen](../src/items_view.zig) · [Shared grid](../src/item_grid.zig)

### Hookshot

A one-handed ranged weapon. Its hook deals little damage and builds more stun than a heavy strike, then returns on its chain. The traveler can't attack again until it is back. Cover and full reach also turn it around, and a stagger cancels the shot.

A hook that catches the ring of a hook-pole pulls the traveler to a free spot beside the post. The pull crosses chasms, water and drops, and nothing can hurt the traveler on the way. It needs a clear path and room to land. With no locked target, a shot aimed near a pole in reach goes to its ring.

**Interact** offers the grapple when the traveler faces a visible pole that a straight walk can't reach. It borrows an owned hookshot that isn't equipped, as felling a trunk borrows the sword. Without one the traveler only has a thought about it. Ground above the traveler hides its poles, so a grapple goes across or down. [Flight and pull](../src/hookshot.zig) · [Firing](../src/game_hook.zig) · [Offer](../src/interaction.zig)

### Charging and stamina

Drawing a heavy bow shot or charging a spell slows movement to guarding speed. Sprinting or rolling cancels the charge without firing. The traveler keeps the arrow. Stamina and mana already spent stay spent.

An arrow catches fire when it passes through an open flame and turns cold when it passes over a frost bowl. A burning arrow lights cold braziers and torches. A cold one puts them out. The arrow keeps its charge and can change every fire in its line. Campfires stay lit, and lanterns and staffs shield their flames. Firebolts light fires but ignore cold. The charge leaves bow damage unchanged. [Exchange rules](../src/arena_props.zig)

Ricochet stones turn arrows off either broad face at the angle they came in. Their ends and top stop a shot. A bounce never adds reach. Inspecting a stone or an unlit fire always gives the same thought. [Arrow flight](../src/projectile.zig)

Explosive barrels blow up when a Firebolt, a burning arrow, an imp's fireball or breath, or another barrel's blast reaches them. Plain and cold arrows stop against the wood. The blast hurts the hero and foes alike, hardest within a step of the barrel and less toward `Blast.reach`. It sets the hero alight and throws them back through a raised guard. Solid cover shelters everyone behind it, and the start of a roll slips through. Free fire shots dip toward a barrel ahead. Lock-on takes a barrel when no foe is in range, and switching targets includes barrels. The lock never moves to a barrel by itself. A blown barrel stays gone until the hero rests or dies. [Barrel state and blast tuning](../src/keg.zig)

Facing aims a free shot, so `loft` settles its height on the next flame, frost bowl, ricochet stone or explosive barrel that would react. The arrow falls as usual when a foe stands nearer, cover blocks the way or the climb is too steep. Locked shots fly straight at their target until a bounce. Free Firebolts rise or dip the same way, but only toward cold fires and explosive barrels, and settle on the next one after lighting each fire. They leave the chest, so a fire at arm’s length still catches.

Charging a free bow shot shows faint motes along the arrow's path. They end at the first thing it strikes, lights or puts out, or a short way past the first bounce. `Arrow.course` runs the real flight, so change the two together.

With a left-hand wand, tap the left-hand action to cast your memorized spell or hold to charge it. A charged Firebolt costs the same mana and deals the same damage as a quick one.

[Charged Arc](../src/arc.zig) can spread around corners through connected clear water, murkwater and fungal soup. Dry ground, lava, waterfalls, closed fog doors and the spell’s range limit the spread. Hitting a raised limb above the pool does not electrify the water.

Running, attacking, dodging and blocking spend stamina. Recovery pauses after exertion and slows during guard. It starts immediately after an unaffordable action, an exhausted sprint attempt or a block that drains stamina. Parries restore stamina. Finish drinking to restore life or mana. Stagger or another affordable action interrupts the drink without spending a charge. Arrows survive rest and death.

### Poise and stun

The traveler and each foe have hidden poise. A heavy hit or several quick hits can briefly interrupt an action when their combined damage reaches a share of the target’s maximum life. Each direct hit expires separately. Breaking poise clears the buildup. Blocks, parries and damage over time add nothing. Smaller hits can still knock you back. A foe’s visible stun bar builds separately, and a full stun takes priority. [Poise and timing](../src/combat.zig)

Overhead combat labels share one size. **PARRY!** appears in blue over the traveler on a successful parry. **GUARD BROKEN!** appears in amber over the traveler or Skeleton Warrior who lost their guard. When a foe’s visible stun bar fills, **STAGGERED!** fades in and out in gold. The stars then fade in at the same spot. A brief poise break has no label.

### Ailments

When an ailment takes hold, its name appears above the traveler in a lighter shade of its meter color. The name fades away before the symbol appears. Each ailment has its own timing. The lower meters continue to show buildup and time remaining. **ROOTED!** appears when threads catch the traveler.

Mold Slime hits deliver a large dose of poison buildup. Wading in murkwater adds poison over time. Bloat gas pulses and the [Murkwater Corruptor’s expanding rings](FOES.md#murkwater-corruptor) deal damage and build poison. Centipede bites cause heavy bleed buildup. Poison and bleeding drain health once their meters fill. Sporeling clouds build confusion, which briefly reverses movement and directional dodges. Partial buildup fades after exposure.

Fire Imp breath, fireballs and lava shallows fill the burn meter. Standing in shallow lava also drains health directly. Once full, **Burning** drains health faster than poison and wears off sooner. Short, pale flames rise while the hero burns.

[Mother Lantern](MOTHER_LANTERN.md#the-fight-agreed) can wound and blind you in one flash if she sees at least half your body. Even beside a fire, **Blinded** cuts sight to arm’s length for several seconds. Struggle to escape her threads sooner. [Ailments](../src/ailments.zig)

## Progression

Sitting fades into the **Crystal** menu. The camera orbits the seat, moving closer near hills. Obstructions fade and distant scenery appears without marking it explored. Clouds and stars reflect the time of day. The clock pauses. Standing restores the play camera and your retro filter.

Use the directional controls to choose a row and confirm with **Enter** or **A**. Back returns from a submenu and leaves the crystal from the main list.

**Level up** opens the [passive tree](../src/progression.zig). Confirm a connected node to unlock it. Legacy and refunded points go first. Fragment prices rise slowly at first, then compound. You can refund a node if the others stay connected. Refunds leave the next price unchanged.

Use WASD, the arrow keys, the left stick, or a click to select a node and center the camera on it. Drag with the mouse or use the right stick to pan. Scroll or hold D-pad up or down to zoom. **Fit view** shows all three branches. You can also inspect the tree in the **Tome**.

**Memorize spells** puts Firebolt or Arc in your spell slot, or clears it. **Allot flasks** moves charges between life and mana from the same pool. **Leave crystal** resumes play at the same time of day.

| Branch | Attributes | Available bonuses |
| --- | --- | --- |
| Strength | Strength and Vitality | Life regeneration, melee damage, stun and knockback, stagger recovery, cheaper blocks, and slower ailment buildup, with extra resistance to poison and bleeding |
| Dexterity | Dexterity and Endurance | Bow damage and range, movement speed, dodge invulnerability, cheaper dodges, sprinting and blocks, melee damage, and stamina from parries |
| Intelligence | Intelligence, Dexterity, Luck, and Vitality | Spell damage, shorter casts, reduced mana costs, and mana regeneration |

Crowns mark capstones. Owned nodes and links glow under a light that stays fixed as you pan. Inspect **Planned effect** nodes to see future bonuses. Some already grant the displayed stat increase. [Passive bonuses and layout](../src/passive_nodes.zig)

| Capstone | Effect |
| --- | --- |
| Evergreen | Regain part of the life lost to hits over time. Poison, bleeding, burning and lava do not feed this recovery. Gas pulses and acid pools count as hits. |
| Earthshaker | Foes you stun stay open longer. |
| Bastion | Recover stamina at the normal rate while holding guard. |
| Last stand | Survive lethal damage at one life and briefly become immune to damage. Your action stops and you keep your target. Rest at a crystal to restore the charge. |
| Windrunner | Sprint for less stamina. Recovery starts as soon as you stop sprinting. |
| Slipstream | Dodge through mobile foes. Anchored bodies, terrain and solid obstacles still block the dodge. |
| Deadeye | Quick and charged arrows travel faster. |
| Wellspring | Mana keeps recovering while casting or holding a spell charge. |

## Rest, death and saves

Use **Interact** at a crystal to sit and set your respawn point. Resting replenishes resources and flasks, clears all ailments, and returns foes to their posts. If you heal fully before the first damage tip appears, it waits until you take damage again. [Resting](../src/rest.zig)

The rest menu shows the crystal’s name, or **Crystal** if it has none. **Continue** and **New Game** show the area first, the crystal name underneath when available, and playtime beside a picture of the scene. The next rest updates an older save’s picture and crystal name.

When a checkpoint saves, a light blue wireframe crystal turns above **SAVING...** in the bottom right. Further saves keep it spinning. If a write fails, a message identifies the affected slot.

On death, a Crystalline Bud holds your carried Fragments where you fell or on nearby clear ground. If no spot is free, the bud waits. The game checks again when foes return.

You return to your last crystal, even across maps, or to the map start before your first rest. **Interact** near the bud to recover your Fragments. Dying again destroys the previous bud and its contents. Dying empty-handed leaves no new bud. Opened chests, collected items and explored terrain persist in the run.

**Checkpoint writes.** Resting and seated changes to passives, spells or flasks save to the active slot in Wanderer app data. An unnamed current or required return map leaves the previous checkpoint intact. Editor playtests use a separate character and skip checkpoint writes.

**Continue** restores the traveler, clock, any outstanding bud on a named map and the chain of return doors. The checkpoint records progress on the map where you rested, including chests, placed pickups, vines, gates, bridges, dropped ladders, cave-ins, dialogue and triggers. Pending crossings resume their wait if the trigger still matches and you remain on the destination side. Explored terrain and progress on other maps last only for the current session.

### Save files

The three slots use `save-1.json`, `save-2.json` and `save-3.json` in Wanderer’s per-user data folder, even when playing from a checkout. Builds under the same user account share these slots. [Slot storage](../src/save_slots.zig) · [Map and Look storage](MAP_EDITOR.md#saving-and-loading)

| Platform | Wanderer data folder |
| --- | --- |
| Windows | `%LOCALAPPDATA%\Wanderer` |
| macOS | `~/Library/Application Support/Wanderer` |
| Linux | `$XDG_DATA_HOME/Wanderer` if set and nonempty, otherwise `~/.local/share/Wanderer` |

**Compatibility.** Saves accept earlier names for Fragments, Cracked Fragments and Crystalline Buds. Locked gear and duplicate unique weapons block loading. Full-access characters may equip duplicates. Full access saved before the hookshot existed includes it. [Checkpoint data](../src/save_slots.zig) · [Save flow](../src/main.zig)

## Foe pursuit and rewards

Foe territory starts at spawn. Split slimes inherit their parent's home. A [Mimic](FOES.md#mimic) adopts the spot where it closes as its new home until foes reset. Ordinary foes can finish committed moves before returning with their current health. They resume pursuit if they rediscover the hero nearby. The [Great Twinned Toad](GREAT_TWINNED_TOAD.md) keeps his wounds but needs a hit to engage, even on the way home. [Mother Lantern](MOTHER_LANTERN.md) stays at her burrow and heals when she gives up.

Ground foes use [waypoint routes](../src/arena_navigation.zig) with straight hops of at most one leash length and a total path limit of four leash lengths. Fliers fly home. A return timeout lets a stranded foe settle where it stops.

Ground foes detour around a bridge trunk until it lands. They can pursue along a plank bridge between banks at different heights. Rails and low decks block pursuit, while a high deck leaves the path beneath it open. When a Caustic Bloat bursts over a fallen bridge or within one step below the deck, its gas settles on the deck. Farther below, the gas settles on the ground or water underneath.

Foes award Fragments immediately. Each half of a split Mold Slime carries half its parent’s reward. Summoned larvae pay less than roaming larvae. Larvae that die when Mother Lantern dies or gives up pay nothing. Luck affects a separate roll for ground drops. No boss drops items. [Fragment rewards](../src/foe.zig) · [Drops](../src/loot.zig) · [Combat](../src/game_foes.zig) · [Foe development](FOES.md)

The first pickup of each item shows a centered popup. **Enter** or **A** dismisses the oldest popup. Later pickups stack above the Fragment counter and fade on their own. Collecting the same item again updates its count and extends the timer. Checkpoints remember which items you have collected. [Loot notifications](../src/hud_loot.zig)

Menus fade in and out, including when you pause, resume or open a submenu. Area titles fade during pause. The saving crystal and its label fade together. Pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
