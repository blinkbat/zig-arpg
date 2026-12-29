# Character systems

[Controls](../README.md#controls) · [Equipment review cases](UI_REVIEW.md) · [Foe development](FOES.md)

## Rules

Hold these when changing a system.

### Combat

- The weapon sets the scaling attribute for all its moves. Each move sets base damage, stamina cost, stun and knockback.
- An action in progress finishes with the weapon it started with.
- Armor softens blows, projectiles and squeezes, each point a little less than the last. Ailments, gas, lava and acid pools ignore it. A landed hit always costs some health.
- Poise and stun build separately and a full stun takes priority. Blocks, parries and damage over time add no poise damage.
- Each foe and shield keeps fractional weapon damage until it adds up to a point. Healing to full clears it.
- Canceling a charge keeps the arrow. Stamina and mana already spent stay spent.
- A drink or belt item takes effect and spends its charge shortly before the action ends. Another affordable action can interrupt it only in the first moment. Stagger can interrupt it at any point, and before the effect lands nothing is spent.
- The lock never moves to a barrel by itself.
- `Arrow.course` runs the real flight for the aiming motes, so change the two together.
- A fire or frost charge leaves bow damage unchanged. A ricochet never adds reach.

### Persistence

- Fragments drop on death. Armor, rings, arrows, spell scrolls, unused consumables, opened chests and collected items don't.
- A second death destroys the previous bud and its contents.
- Resting and seated changes to passives, spells or flasks write the active slot. Editor playtests use a separate character and never write checkpoints.
- An unnamed current or required return map leaves the previous checkpoint intact.
- Saves accept earlier names for Fragments, Cracked Fragments and Crystalline Buds. A save that holds the retired Arc spell loads without it. Locked gear and duplicate unique weapons block loading. Full-access characters may equip duplicates, and full access saved before the hookshot includes it.

### Foes

- Territory starts at spawn. Split slimes inherit their parent's home. A [Mimic](FOES.md#mimic) adopts the spot where it closes until foes reset.
- Foes finish committed moves before returning, keep their current health and resume pursuit if they rediscover the hero. The [Toad](GREAT_TWINNED_TOAD.md) needs a hit to engage, even on the way home. [Mother Lantern](MOTHER_LANTERN.md) stays at her burrow and heals when she gives up.
- No boss drops items. Larvae that die when Mother Lantern dies or gives up pay nothing.

## Movement

Aiming or locking on changes sideways movement to a hop from trailing boot to leading boot. Guarding lowers the step. The hop offers no dodge protection or obstacle clearance. [Hero motion](../src/hero_motion.zig)

## Equipment and attributes

**Tome → Equipment** pairs two slots per hand on the top row. Head, chest and boots each hold one piece of found armor. New characters can equip one ring in **Ring I**. **Ring II** through **Ring IV** are grayed out and skipped during navigation. Older saves keep all four slots. Each ring can be worn only once.

- A slot opens a grid of the gear that fits it, starting on the piece you have on. Details compare damage or armor before and after, gains in blue and losses in red. Confirm to equip, or confirm the equipped piece to take it off. Moving a unique weapon frees its previous slot.
- In play, each hand switches independently and skips empty slots. Bows, poleaxes, spears and staves need both hands. If each hand has a single two-handed weapon, switch to the hand whose weapon you want to draw.
- A left-hand sword takes priority over a buckler in the other hand, and guard and parry become its light and heavy strikes.
- A wand leaves a hand free. A staff boosts spell potency. The hero model does not show armor or rings.
- Rings use the same [modifiers](../src/passive_nodes.zig) as the passive tree, and gains from both add together. Moving a ring to another slot frees its old one.
- With a Duelist's Ring, a parry strengthens the next melee strike begun within `riposte_window`. A miss still spends it.

[Equipment](../src/equipment_view.zig) · [Armor](../src/armor.zig) · [Rings](../src/rings.zig) · [Attributes and moves](../src/hero_action.zig) · [Gear and grips](../src/progression.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, spear, bow and hookshot damage |
| Intelligence | Spell damage, maximum mana and mana recovery, which is zero without added Intelligence |
| Luck | Eligible item drops, including the Pib's Cracked Fragment |

### Items

In **Tome → Equipment**, choose an **Item belt** slot to assign a flask or a stack you carry. The first of five slots starts with the Life flask. The Mana flask takes the first free slot once you have two flask charges. Moving an item frees its old slot. Cycling skips gaps and wraps around. Hold the cycle control to select the first occupied slot. Using the last item clears its slot. Empty flasks stay equipped. Checkpoints save the belt and its selection.

During combat, near a living foe that isn't hiding, under pursuit or behind a sealed boss door, the Tome is for inspection. You can still switch between equipped weapons and use your belt. A **Murkberry** cures active poison. If the poison wears off before you finish, you keep the berry.

**Tome → Items** lists stacks. **Use** takes one and **Use several** on Cracked Fragments picks an amount, wrapping past either end, and shows the Fragments gained and the new total. A **Cracked Fragment** gives Fragments only when used, up to what your total can hold. [Items](../src/consumables.zig) · [Screen](../src/items_view.zig) · [Shared grid](../src/item_grid.zig)

### Spells

Each spell comes from its scroll, an ordinary item. Collecting it once is enough: the spell can be memorized at any crystal from then on, and the scroll isn't used up. A new game starts with none. Saves from before scrolls keep Firebolt.

| Spell | Cast | Charged |
| --- | --- | --- |
| Firebolt | Flies until it meets a foe or solid cover. | Holds the bolt until you release it, for the same mana and damage. |

With a left-hand wand, tap the left-hand action to cast or hold it to keep the bolt ready.

### Hookshot

A one-handed ranged weapon. The hook deals little damage and builds more stun than a heavy strike, then returns on its chain. You can't attack again until it is back. Cover and full reach also turn it around, and a stagger cancels the shot.

- Catching the ring of a hook-pole pulls the traveler to a free spot beside the post, across chasms, water and drops, untouchable on the way. It needs a clear path and room to land. With no locked target, a shot aimed near a pole in reach goes to its ring.
- **Interact** offers the grapple when the traveler faces a visible pole that a straight walk can't reach. It borrows an owned hookshot that isn't equipped. Without one the traveler only has a thought about it.
- Standing beside any pole offers the same thought, with or without a hookshot. If only darkness hides the pole across the gap, a traveler with a hookshot remarks that it's too dark to see where it goes. A fire burning near the far pole reveals it and allows the grapple.
- Ground above the traveler hides its poles, so a grapple goes across or down.

[Flight and pull](../src/hookshot.zig) · [Firing](../src/game_hook.zig) · [Offer](../src/interaction.zig)

### Charging and stamina

- Drawing a heavy bow shot or charging a spell slows movement to guarding speed. Sprinting or rolling cancels it.
- Running, attacking, dodging and blocking spend stamina. Recovery pauses after exertion and slows during guard. It starts at once after an unaffordable action, an exhausted sprint attempt or a block that drains stamina. Parries restore stamina.
- Free shots settle their height with `loft` on the next flame, frost bowl, ricochet stone or explosive barrel that would react. The arrow falls as usual when a foe stands nearer, cover blocks the way or the climb is too steep. Free Firebolts do the same only toward cold fires and barrels, one after another. They leave the chest, so a fire at arm's length still catches. Locked shots fly straight until a bounce.
- Charging a free bow shot shows faint motes along the path, ending at the first thing it strikes, lights or puts out, or a short way past the first bounce.

### Breakable scenery

Roll into grounded crates, ordinary barrels, loose planks, sacks, weapon racks, goods tables or skeletons to scatter them. Weapon hits, projectiles, enemy strikes and barrel blasts can break them too. The path clears immediately. Debris fades and leaves separately placed items untouched. Broken scenery stays gone across map changes and returns on rest or death.

Bushes shed a few leaves. Mushroom clusters and puffballs release a small puff of harmless spores. The plants stay in place. Floating debris, corpses and bridge planks keep their usual behavior.

### Fire, frost and barrels

- An arrow catches fire through an open flame and turns cold over a frost bowl. Burning arrows light cold braziers and torches, and cold ones put them out. The charge lasts through every fire in its line. Firebolts light fires but ignore cold. Campfires stay lit, and lanterns and staffs shield their flames. [Exchange rules](../src/arena_props.zig)
- Ricochet stones turn arrows off either broad face at the angle they came in. Ends and top stop a shot. Inspecting a stone or an unlit fire always gives the same thought. [Arrow flight](../src/projectile.zig)
- Explosive barrels blow up from a Firebolt, a burning arrow, an imp's fireball or breath, a Fungal Shambler's pods or death, or another blast. Plain and cold arrows stop against the wood. The blast hurts hero and foes alike, hardest within a step and less toward `Yield.reach`. It builds burning on the hero and throws them back through a raised guard. Solid cover shelters, and the start of a roll slips through. Lock-on takes a barrel when no foe is in range, and switching targets includes them. A blown barrel stays gone until the hero rests or dies. [Barrel state and blast tuning](../src/keg.zig)

### Wards against foe attacks

Armor still softens direct hits. Wards then reduce the matching part of a foe's attack. Breath, gas, Murkwater Corruptor rings and acid pools skip armor and still meet wards. Fractions of a point saved carry over until full health, so a ward can help against repeated small hits. [Incoming damage](../src/game_harm.zig) · [Attack types](../src/foe.zig)

| Damage | Examples |
| --- | --- |
| Physical | Pib chops, Mud Golem slams, Fire Imp claws, Mother Lantern's pincers |
| Fire | Fire Imp breath and fireballs, the fiery share of Fungal Shambler pods and death blasts |
| Cold | The cold share of Neruj's spore balls and the exploding mushrooms he and the Split Morel grow |
| Lightning | Mother Lantern's flash |
| Chaos | Caustic Bloat gas, Murkwater Corruptor rings, Split Morel screeches, Mother Lantern's acid and the chaos share of fungal attacks |

Prismatic ward and Aegis add to fire, cold and lightning resistance. Only Void ward and Deep ward reduce chaos damage. Physical damage gets no ward reduction. Wards leave ailment buildup and ongoing ailment damage alone. They also leave lava, barrel blasts, attacks by the traveler and damage between foes alone.

### Poise and stun

A heavy hit or several quick hits briefly interrupt an action when their combined damage reaches a share of the target's maximum life. Each hit expires separately, and breaking poise clears the buildup. Smaller hits can still knock you back. [Poise and timing](../src/combat.zig)

| Label | When |
| --- | --- |
| **PARRY!** (blue) | Over the traveler on a successful parry |
| **GUARD BROKEN!** (amber) | Over the traveler or Skeleton Warrior who lost their guard |
| **STAGGERED!** (gold) | A foe's visible stun bar fills. The stars then fade in at the same spot. |
| **ROOTED!** | Threads catch the traveler |

A brief poise break has no label.

### Ailments

An ailment's name appears above the traveler in a lighter shade of its meter color, then fades before the symbol appears. The lower meters show buildup and time remaining. Partial buildup fades after exposure. [Ailments](../src/ailments.zig)

| Ailment | Sources | Effect | Mark, shared with foes |
| --- | --- | --- | --- |
| Poison | Mold Slime hits (large dose), murkwater, Bloat gas, [Corruptor rings](FOES.md#murkwater-corruptor) | Drains health | Muted green bubbles rise and pop |
| Bleeding | Centipede bites (heavy) | Drains health | Dark red drops |
| Burning | Fire Imp breath and fireballs, lava shallows, barrel blasts | Drains health faster than poison, ends sooner | Short, pale flames |
| Confusion | Sporeling clouds, Neruj's spore balls | Reverses movement and directional dodges | Question marks orbit |
| Blinded | [Mother Lantern's flash](MOTHER_LANTERN.md#the-fight-agreed) | Cuts sight to arm's length for several seconds, even beside a fire | Dark motes spiral |

Bloat gas, Corruptor rings and shallow lava also drain health directly. Marks vary in size, brightness and timing from one head to the next.

## Progression

Sitting fades into the **Crystal** menu while the clock pauses. The camera orbits the seat, moving closer near hills. Obstructions fade and distant scenery appears without marking it explored. Standing restores the play camera and your retro filter.

- **Level up** opens the [passive tree](../src/progression.zig), which you can also inspect in the **Tome**. Legacy and refunded points go first. Fragment prices rise slowly at first, then compound. A node can be refunded if the others stay connected, and the next price doesn't change.
- Side paths start at Vitality, Endurance and Luck. Paths meet only at gems. When loading an older save, the tree keeps every skill still connected to the root and returns detached points to the unspent pool at the same level and price.
- **Memorize spells** puts a spell whose scroll you own in your spell slot, or clears it.
- You start with one life flask. Each **Empty Flask** adds one permanent charge, initially allotted to life. It fills when you rest at a crystal or respawn. The Mana flask stays locked until you have two charges. Then **Allot flasks** moves charges between life and mana. The first Empty Flask opens a tip explaining this. Older saves keep their three charges and their allotment.
- **Leave crystal** resumes play at the same time of day.

In the tree, select with WASD, arrows, left stick or a click. Pan with a mouse drag or the right stick. Zoom with the wheel or D-pad up and down. **Fit view** shows all three branches. Crowns mark capstones. **Planned effect** nodes show future bonuses, and some already grant the displayed stat increase. [Passive bonuses and layout](../src/passive_nodes.zig)

| Branch | Attributes | Available bonuses |
| --- | --- | --- |
| Strength | Strength and Vitality | Life regeneration, melee damage, stun and knockback, stagger recovery, cheaper blocks, and slower ailment buildup, with extra resistance to poison and bleeding |
| Dexterity | Dexterity and Endurance | Bow damage and range, movement speed, dodge invulnerability, cheaper dodges, sprinting and blocks, melee damage, and stamina from parries |
| Intelligence | Intelligence, Dexterity, Luck, and Vitality | Spell damage, shorter casts, reduced mana costs, mana regeneration and [wards against foe attacks](#wards-against-foe-attacks) |

| Capstone | Effect |
| --- | --- |
| Evergreen | Regain part of the life lost to hits over time. Poison, bleeding, burning, lava and Fire Imp breath do not feed this recovery. Gas pulses and acid pools count as hits. |
| Earthshaker | Foes you stun stay open longer. |
| Bastion | Recover stamina at the normal rate while holding guard. |
| Last stand | Survive lethal damage at one life and briefly become immune to damage. Your action stops and you keep your target. Rest at a crystal to restore the charge. |
| Windrunner | Sprint for less stamina. Recovery starts as soon as you stop sprinting. |
| Slipstream | Dodge through mobile foes. Anchored bodies, terrain and solid obstacles still block the dodge. |
| Deadeye | Quick and charged arrows travel faster. |
| Wellspring | Mana keeps recovering while casting or holding a spell charge. |

## Rest, death and saves

- **Rest.** **Interact** at a crystal to sit and set your respawn point. It replenishes resources and flasks, clears ailments and returns ordinary foes to their posts. Defeated bosses stay dead and their fog doors stay open through rest, death and travel. [Resting](../src/rest.zig)
- **Death.** A Crystalline Bud holds your Fragments where you fell or on nearby clear ground. If no spot is free it waits until foes return. You wake at your last crystal, even across maps, or at the map start. Dying empty-handed leaves no new bud. A worn Mourner's Ring keeps all your Fragments and breaks, and leaves no bud. It stays whole if you had none.
- **Continue** restores the traveler, clock, any outstanding bud on a named map and the chain of return doors.
- **World progress.** Resting saves every visited named map, including explored terrain, defeated bosses, chests, placed pickups, vines, gates, bridges, dropped ladders, cave-ins, dialogue and triggers. Pending crossings resume if the trigger still matches and you remain on the destination side. Continue restores the last successful save, so rest after a victory before quitting.
- **Returning to a map.** Saved changes apply before arrival. Current sight is recalculated from where you stand. Boss defeats match the map, species and original position, even if the editor reorders placements. Older slots keep their saved map changes and begin tracking other maps, exploration and boss defeats from then on. [Checkpoints](../src/save_slots.zig)
- **Slots** show the area, the crystal name, playtime and a picture. The next rest updates an older save's picture and name.
- **Notices.** A turning light blue crystal above **SAVING...** marks a write, and a failure names the slot. If you heal fully before the first damage tip appears, it waits for the next damage.

### Save files

`save-1.json`, `save-2.json` and `save-3.json` live in the per-user folder even when playing from a checkout, shared by every build under that account. [Slot storage](../src/save_slots.zig) · [Save flow](../src/main.zig) · [Map and Look storage](MAP_EDITOR.md#saving-and-loading)

| Platform | Wanderer data folder |
| --- | --- |
| Windows | `%LOCALAPPDATA%\Wanderer` |
| macOS | `~/Library/Application Support/Wanderer` |
| Linux | `$XDG_DATA_HOME/Wanderer` if set and nonempty, otherwise `~/.local/share/Wanderer` |

## Foe pursuit and rewards

- **Routes.** Ground foes use [waypoints](../src/arena_navigation.zig) with straight hops of at most one leash length and a total path of four. Fliers fly home. A return timeout lets a stranded foe settle where it stops.
- **Bridges.** Ground foes detour around a trunk until it lands and can cross a plank bridge between banks at different heights. Rails and low decks block pursuit. A high deck leaves the path beneath open. Bloat gas settles on a deck within one step below the burst, otherwise on the surface underneath.
- **Rewards.** Foes award Fragments immediately. Each half of a split Mold Slime carries half its parent's. Summoned larvae pay less than roaming ones. Luck affects a separate roll for ground drops. [Fragment rewards](../src/foe.zig) · [Drops](../src/loot.zig) · [Combat](../src/game_foes.zig)
- **Pickups.** The first of each item shows a centered popup, dismissed oldest first. Later ones stack above the Fragment counter and fade. When too many arrive at once, the rest wait their turn. Collecting the same item again updates its count and extends the timer. Checkpoints remember which items you have seen. [Loot notifications](../src/hud_loot.zig)
- **Fades.** Menus fade in and out, area titles fade during pause, and pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
