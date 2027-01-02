# Character systems

[Controls](../README.md#controls) · [Equipment review cases](UI_REVIEW.md) · [Foe development](FOES.md)

## Rules

Hold these when changing a system.

### Combat

- The weapon sets the scaling attribute for all its moves. Each move sets base damage, stamina cost, stun and knockback.
- An action in progress finishes with the weapon it started with.
- Armor softens blows, projectiles and squeezes, each point a little less than the last. Ailments, gas, lava and acid pools ignore it. Armor alone leaves at least one point of damage from a nonzero hit.
- Poise and stun build separately and a full stun takes priority. Blocks, parries and damage over time add no poise damage.
- Each foe and shield keeps fractional weapon damage until it adds up to a point. Healing to full clears it.
- Canceling a charge keeps the arrow. Stamina and mana already spent stay spent.
- A belt item is spent when its effect lands or the throw leaves the hand. Another affordable action can interrupt only at the start. Stagger can interrupt at any point. An interruption before the effect or release keeps the item. [Crystal Echo](#items) is the exception. Rolling or attacking can cancel it late, and a damaging hit shatters it.
- The lock never moves to a barrel by itself.
- `Arrow.course` runs the real flight for the aiming motes, so change the two together.
- A fire or frost charge picked up in flight leaves ordinary bow damage unchanged. A ricochet never adds reach.

### Persistence

- Fragments drop on death. Armor, rings, arrows, spell scrolls, unused consumables, opened chests and collected items don't.
- A second death destroys the previous bud and its contents.
- Resting and seated changes to passives, spells or flasks write the active slot. Editor playtests use a separate character and never write checkpoints.
- An unnamed current or required return map leaves the previous checkpoint intact.
- Saves accept earlier names for Fragments, Cracked Fragments and Crystalline Buds. A save that holds the retired Arc spell loads without it. Locked gear and duplicate unique weapons block loading. Full-access characters may equip duplicates. Collecting every weapon doesn't grant full access. Full access saved before the hookshot includes it.

### Foes

- Territory starts at spawn. Split slimes inherit their parent's home. A [Mimic](FOES.md#mimic) adopts the spot where it closes until foes reset.
- Foes finish committed moves before returning, keep their current health and resume pursuit if they rediscover the hero. The [Toad](GREAT_TWINNED_TOAD.md) needs a hit to engage, even on the way home. [Mother Lantern](MOTHER_LANTERN.md) stays at her burrow and heals when she gives up.
- No boss drops items. Larvae that die when Mother Lantern dies or gives up pay nothing.

## Movement

The hero pivots quickly toward movement, aim or a locked target. A tap finishes the turn even after release. Walking and rolling start in the requested direction immediately. A charged shot takes the aim at release, while a guard protects the direction the hero currently faces.

Aiming or locking on changes sideways movement to a hop from trailing boot to leading boot. Guarding lowers the step. The hop offers no dodge protection or obstacle clearance. [Hero motion](../src/hero_motion.zig)

Keep ladder travel reversible and preserve the simulation's landing checks. Stow held gear while both hands climb. Watch the last part of the roll in profile. Keep the burst at push-off, then thin the dry scuffs as the boots settle. Shallow water still splashes.

## Equipment and attributes

**Tome → Equipment** pairs two slots per hand on the top row. Head, chest and boots each hold one piece of found armor. New characters can equip one ring in **Ring I**. **Ring II** through **Ring IV** are grayed out and skipped during navigation. Older saves keep all four slots. Each ring can be worn only once.

- A slot opens a grid of the gear that fits it, starting on the piece you have on. Details compare damage or armor before and after, gains in blue and losses in red. Confirm to equip, or confirm the equipped piece to take it off. Moving a unique weapon frees its previous slot.
- In play, each hand switches independently and skips empty slots. Bows, poleaxes, spears and staves need both hands. If each hand has a single two-handed weapon, switch to the hand whose weapon you want to draw.
- A left-hand sword or Needlepoint takes priority over a buckler or Mirror Shield in the other hand, and guard and parry become its light and heavy strikes.
- **Sporetender's Hood** grants poison immunity and reduces chaos damage while worn. Equipping it clears existing poison and buildup.
- A wand leaves a hand free. A staff takes longer to cast and deals more damage for the same mana. The hero model does not show armor or rings.
- Rings use the same [modifiers](../src/passive_nodes.zig) as the passive tree, and gains from both add together. Moving a ring to another slot frees its old one.
- With a Duelist's Ring, a parry strengthens the next melee strike begun within `riposte_window`. A miss still spends it.

See [hero weapon motions](HUMANOIDS.md#hero-weapon-motions) for timing, reach and tradeoffs. Sword, Needlepoint, mace and poleaxe check the posed striking edge each active tick, once per foe per blow. Light cuts with the sword or Needlepoint also sample halfway between ticks so the tip can catch a small body without widening the blade. The spear checks the outer part of the shaft through the point at full extension. An enemy inside the guiding hand can slip under the thrust. Breakable cover shields a foe through the last active tick of a swing.

[Equipment](../src/equipment_view.zig) · [Armor](../src/armor.zig) · [Rings](../src/rings.zig) · [Attributes and moves](../src/hero_action.zig) · [Gear and grips](../src/progression.zig)

| Attribute | Affects |
| --- | --- |
| Vitality | Maximum health |
| Endurance | Maximum stamina and recovery, including while guarding |
| Strength | Mace and poleaxe damage |
| Dexterity | Sword, Needlepoint, spear, bow and hookshot damage |
| Intelligence | Spell damage, maximum mana and mana recovery, which is zero without added Intelligence |
| Luck | Eligible item drops, including the Pib's Cracked Fragment |

### Weapon tuning review

The second reel's light sword dealt 0.625 base damage per stamina while the longer spear dealt 0.75 and the mace 0.81. Its heavy cut also lost sustained damage to the light cut. Give the sword a reason to stay in close, keep the spear economical only when the point connects, reward committing both hands to a poleaxe chop and retain the mace's stun advantage. Check light sword contact against the moving steel across the cut. Preserve the buckler's timing and the hook's return lockout. Check the quick arrow against the cost of waiting for full draw and compare both casting tools at equal mana, including time exposed after release.

Compare the [base moves](../src/hero_action.zig) over a whole action and per point spent. Every heavy melee attack lands later and builds more stun than its light counterpart, with more damage per stamina. Repeated light sword cuts deal more damage per second than heavy cuts. The heavy cut closes more distance and pushes the target farther back.

A light sword cut lands and recovers sooner than a light spear, mace or poleaxe attack. Needlepoint is quicker still and has the shortest reach. The light cut's narrow [contact margin](../src/melee.zig) keeps a near miss outside the Toad's body from registering. Compared with the sword, the spear reaches farther but covers less width and adds less stun per hit. The mace trades reach for the most stun buildup per melee hit. The poleaxe takes the longest to swing, costs the most stamina among melee weapons and pushes hardest. Its descending chop delivers the highest base melee damage.

Quick bow shots cost little and leave the hero free sooner. A full draw yields more damage per arrow, longer range and more stun buildup. Both Firebolts spend the same mana. The staff imposes longer startup and recovery for higher damage, stun buildup and displacement. The wand leaves a free hand. The buckler retains its short parry window. The hook trades repeat speed and damage for high stun buildup and access to hook poles. Count the return trip when comparing recovery. The animation follows chain tension without extending the mechanical lockout.

#### Sixth reel balance study

At base stats before this pass the sword paid 15 stamina for 10 damage while the spear paid 17 for 12 at longer reach. The mace and poleaxe both delivered about 28.6 damage per second on light attacks. Heavy mace beat heavy poleaxe on both sustained damage and efficiency while leaving room for a shield. Compare full cycles, including the time after the hit. Give quick sword combinations a stamina advantage, reward the two-handed chop, and make the thrust less forgiving near the hands. Check a small body between consecutive sword samples. Keep the mace's short reach and stun, the bow's mobile full draw, the buckler's facing and the hook's return lock.

At equal mana the staff already bought more damage per second and per cast than the wand. Make the wand recover sooner and let the staff spend longer on its lift. Preserve the minimum held pose, charge cancellation and the cover check from the chest. Keep the physical flight and visible source together on the first unobstructed frame.

After the changes, the light sword narrowly beats the light spear on damage per stamina. The spear still covers more ground. The mace builds more stun on a light hit and cycles faster than the poleaxe. The two-handed chop now earns slightly more damage per stamina than a heavy mace blow and leaves the longest opening after contact. The quick arrow and hook cost less time and less stamina respectively. A full draw also costs less stamina. Guard direction, parry timing and movement restrictions stay the same.

Across uninterrupted tap casts the wand now deals about 4% more damage per second than the staff. A single staff hit still deals about 58% more damage per mana and hits harder through stagger and knockback. These comparisons use [base actions](../src/hero_action.zig) before equipment bonuses, regeneration, misses or enemy defenses.

### Items

In **Tome → Equipment**, choose an **Item belt** slot to assign a flask or a stack you carry. The first of five slots starts with the Life flask. The Mana flask takes the first free slot once you have two flask charges. Moving an item frees its old slot. Cycling skips gaps and wraps around. Hold the cycle control to select the first occupied slot. Using the last item clears its slot. Empty flasks stay equipped. Checkpoints save the belt and its selection.

During combat, near a living foe that isn't hiding, under pursuit or behind a sealed boss door, the Tome is for inspection. You can still switch between equipped weapons and use your belt. **Murkberry** clears poison and its buildup. **Bloodcap** does the same for bleeding. Either can be taken before exposure. The matching meter shows how long immunity lasts. You cannot renew it early. Direct damage from a bite or gas still gets through. A **Brineberry** restores life gradually. You can only use one while injured, and you have to wait for its effect to end before using another. Reaching full life ends the effect early.

Throw a **Firebomb** from the belt. The stack loses one when the bomb leaves your hand. A locked throw aims at the selected foe, body part or barrel up to medium range. A free throw follows your facing and shortens for an exposed unlit fire, drawbridge chain or barrel in line. The bomb rebounds from walls, skips along the ground, then rests briefly before exploding. [Throw and bounce tuning](../src/firebomb.zig)

Throw a **Poison Vial** from the belt with the same aim and release as a Firebomb. A free throw follows your facing for the full range. The vial shatters on the first foe, solid obstacle or ground it hits. A smaller green version of the Bloat's cloud spreads over the ground below. Each pulse damages everyone inside and builds poison, including on the thrower. Solid cover blocks the gas.

A **Pitch Jar** breaks on impact and coats the ground and nearby foes. Foes carry pitch for a while after leaving it. Open flames, fire attacks, burning arrows and explosions from barrels or Firebombs ignite pitch. Fire spreads to touching patches and can catch barrels. Burning pitch threatens the traveler too. Solid cover blocks it. Pitch leaves movement speed unchanged. [Pitch](../src/pitch.zig)

Throw **Rancid Meat** like a Firebomb. It bounces, then lies where it stops. Pibs, Spine Spitters, Twinned Centipedes, Larvae and Quayside Scavengers within reach go to it and ignore the hero until the meal is gone or the hero hits them. A plate draws each foe once. Uneaten meat spoils. Other foes pay it no attention. [Meal tuning](../src/firebomb.zig)

A **Smokebomb** breaks at the hero's feet. Foes can't see through the cloud unless they're within arm's reach. One that loses the hero goes to where it last saw them, searches briefly and heads home. After a stagger in smoke, a foe resumes its search or returns to its bait. Bosses, the Murkwater Corruptor and the Mother Lantern aren't fooled.

These change the hero for a while, can't be renewed early and end on death. [Strengths and lengths](../src/consumables.zig)

- **Glowcap Morsel** widens the hero's light and makes them glow. In the dark, foes notice them from that much farther away.
- **Firefly Wax** adds lightning to every melee hit. It needs a melee weapon in hand. Rolling through water washes it off.
- **Duskroot** speeds up stamina recovery, then slows it for a shorter time. The stamina bar flashes at the change.

A **Crystal Echo** takes the hero back to the last crystal they rested at, on any map, with Fragments, wounds and the state of the world unchanged. It works after the first rest. The hero stands still while it gathers. A hit breaks it and uses it up. Rolling or attacking cancels it and keeps it.

**Tome → Items** lists each tier in its own stack. **Cracked Fragment**, **Chipped Fragment**, **Balanced Fragment** and **Prismatic Fragment** give progressively more Fragments when used. **Use** or the item belt takes one. **Use several** lets you choose a quantity, wraps at either end and previews the gain and new total. You can only use as many as your total can hold in full. Collected notes follow the stacks. **Read** opens one, even near foes, and long text scrolls. Checkpoints save each note as it read when collected. [Items](../src/consumables.zig) · [Notes](../src/notes.zig) · [Screen](../src/items_view.zig) · [Shared grid](../src/item_grid.zig)

**Tome → Bestiary** fills in as you kill each kind of foe. The first kill records its name and base health. Later milestones add a description, then weaknesses, then lore, each with a toast. A slime that splits counts once, when its last piece dies. Entries survive death and save at checkpoints. Write each foe's text in `entries`. Anything left out shows a placeholder. [Milestones and text](../src/bestiary.zig) · [Screen](../src/bestiary_view.zig)

A full note collection still accepts copies of notes already held. A new note and anything packed with it stay in the chest or on the ground when the collection is full.

### Spells

Each spell comes from its scroll, an ordinary item. Collecting it once is enough: the spell can be memorized at any crystal from then on, and the scroll isn't used up. A new game starts with none. Saves from before scrolls keep Firebolt.

| Spell | Cast | Charged |
| --- | --- | --- |
| Firebolt | Flies until it meets a foe or solid cover. | Holds the bolt until you release it, for the same mana and damage. |

With a left-hand wand, tap the left-hand action to cast or hold it to keep the bolt ready. Fire gathers above the hat even on a tap. Releasing a held cast commits the aim and starts the forward flick. The wand releases at extension. An idle staff rests upright in one hand but still occupies both equipment slots. To cast, the traveler lifts it with both hands and releases from the raised crown. The shot checks for cover and nearby fires from chest height.

### Bow ammunition

A bow in either hand uses two ammunition slots. **Cycle arrows** switches between normal arrows and **Ice Arrows**. The bow icon shows the selected type and its count. The Equipment page shows both counts. A shot spends one selected arrow on release. Empty slots stay selected until you switch. During a draw you can switch only to a stocked slot. Checkpoints preserve both stacks and the selection. The minecart lends its own normal arrows.

Ice Arrows start with the same cold charge an arrow picks up at a frost bowl. Both draws can extinguish lit torches and braziers. The same rules apply after a ricochet. [Controls](../README.md#controls)

### Weapon variants

| Equipment | Use |
| --- | --- |
| Needlepoint | A short Dexterity dagger. Both cuts are faster than a sword and build bleed on contact. It has less reach, stun and knockback. |
| Barbed Hookshot | Builds bleed. Reels in tiny foes and draws the traveler toward large ones. Medium foes stay put. Both hookshots catch poles and strip a raised Skeleton Warrior shield. |
| Flame Bow | Both draws start with a burning arrow unless ice arrows are selected. The damage preview uses the starting charge. While burning, the arrow adds fire damage and builds burn. It lights torches, braziers and barrels. A frost bowl turns the arrow cold. |
| Black Widow | Both draws build poison. The arrow can also carry fire or frost. |
| Mirror Shield | A timed frontal parry returns a spine, crossbow bolt or imp fireball along its incoming path. Holding guard blocks normally. Bursts, pools, breath and other area attacks never reflect. |
| Moth Lantern | Wield it in the left hand to widen the light at night and underground and add lightning damage to attacks and spells. A two-handed weapon puts it away. |

The [hook weight of each foe](../src/foe_kind.zig) determines which end of a barbed line moves. Pibs, larvae, sporelings and quarter slimes are tiny. A Twinned Centipede is large. Terrain and interruptions stop the pull. The traveler remains vulnerable throughout a fight with the hook.

Bleed, burning and poison build independently on hits that reach the body. Partial buildup fades after a pause. At the threshold the status mark appears and the foe takes damage over time. Further hits cannot restart an active effect. Fire resistance applies to the fire portion of a hit and to burning.

### Hookshot

A one-handed ranged weapon. The hook deals little damage and builds more stun than a heavy strike, then returns on its chain. You can't attack again until it is back. Cover and full reach also turn it around, and a stagger cancels the shot.

- A hook that catches a Skeleton Warrior's raised shield pulls it off in one shot. The chain draws tight until the shield slips free. The warrior staggers without losing health. A shot past his guard hits him normally and leaves the shield in his hand.
- Catching the ring of a hook-pole pulls the traveler to a free spot beside the post, across chasms, water and drops, untouchable on the way. Every grapple needs a clear path, room to land and a visible pole when the hook reaches the ring. This includes manually aimed shots. With no locked target, a shot aimed near a visible pole in reach goes to its ring.
- The **Hookshot** prompt appears when the traveler owns a hookshot and faces a visible pole in range across a gap. Only the destination needs a pole. A straight walk to the landing rules out the prompt. **Interact** borrows the hookshot if unequipped.
- Without a hookshot, a distant pole gives no prompt. Walk up to a pole to **Inspect** it. If only darkness hides the pole across the gap, a traveler with a hookshot remarks that it's too dark to see where it goes. A fire burning near the far pole reveals it and allows the grapple.
- Ground above the traveler hides its poles, so a grapple goes across or down.

[Flight and pull](../src/hookshot.zig) · [Firing](../src/game_hook.zig) · [Offer](../src/interaction.zig)

### Minecart ride

On a map with a [`minecart` location](MAP_EDITOR.md#minecart-ride) the traveler starts aboard a cart that rolls east on three parallel tracks. The cart holds still on screen and the cavern passes beneath it.

- The ride lends a bow that redraws itself after every shot. **Attack** looses it, arrows never run out and stamina stays full. The borrowed bow hides the traveler's arrow count. Consumables still work. The traveler's own gear returns at the station, or after a death on the line.
- An arrow through a switch plate throws the switch. A thrown switch sends the next cart along its crossover. A second arrow sets it straight again.
- Rockfalls, barricades and broken track cost health and speed once each, and the cart rolls on. Health covers crashes and crossbow bolts alike, and dying starts a new course.
- Bandit crossbowmen ride up on the other tracks. A full draw kills one. Bandits kick a switch over to steer around a hazard when they can, and wreck when they can't.
- The course is set when the ride begins. At its end the cart rolls into a station, the traveler steps off and normal movement resumes.

Each course shuffles a table of nodes, every one a stretch of track with its own switches, hazards and raids. To add one, give it a `Node` tag and lay it in `Course.place`. [Nodes, track and carts](../src/minecart.zig) · [Combat and arrival](../src/game_minecart.zig) · [Model](../src/minecart_art.zig)

### Charging and stamina

See the [weapon tuning review](#weapon-tuning-review) for damage per stamina, reach and recovery.

- Drawing a heavy bow shot or charging a spell slows movement to guarding speed. Sprinting or rolling cancels it.
- The cool white star at the arrowhead brightens as the draw finishes and pulses at full draw until release. Its center stays on the projected arrowhead even when the hero faces away.
- Running, attacking, dodging and blocking spend stamina. Recovery pauses after exertion and slows during guard. It starts at once after an unaffordable action, an exhausted sprint attempt or a block that drains stamina. Parries restore stamina.
- Free shots settle their height with `loft` on the next flame, frost bowl, ricochet stone, drawbridge chain or explosive barrel that would react. The arrow falls as usual when a foe stands nearer, cover blocks the way or the climb is too steep. Free Firebolts do the same only toward cold fires, drawbridge chains and barrels, one after another. Locked shots fly straight until a bounce.
- Firebolt gathers sparks around the raised weapon. The flash and first visible core use the same tip as the model. The trail follows the curve from that tip onto the aimed path, then shrinks toward the core. The game checks the path from the chest for nearby cover and fires. A hit before the core clears the weapon can still flare at contact. A strike throws sparks back and sends a plume upward. Running out of range just lets the flame die away.
- Charging a free bow shot shows faint motes along the path, ending at the first thing it strikes, lights or puts out, or a short way past the first bounce.

### Breakable scenery

Roll into grounded crates, ordinary barrels, loose planks, sacks, weapon racks, goods tables or skeletons to scatter them. Weapon hits, projectiles, enemy strikes and barrel blasts can break them too. The path clears immediately. Debris fades and leaves separately placed items untouched. Broken scenery stays gone across map changes and returns on rest or death.

Bushes shed a few leaves. Mushroom clusters and puffballs release a small puff of harmless spores. The plants stay in place. Floating debris, corpses and bridge planks keep their usual behavior.

### Fire, frost and barrels

- An arrow catches fire through an open flame and turns cold over a frost bowl. Burning arrows light cold braziers and torches, and cold ones put them out. The charge lasts through every fire in its line. Firebolts light fires but ignore cold. Campfires stay lit, and lanterns and staffs shield their flames. [Exchange rules](../src/arena_props.zig)
- A Firebomb blast lights unlit braziers and torches, sets off explosive barrels and can break drawbridge chains and fragile props. Fire damage falls off toward the edge. The blast can catch the thrower. Cover protects anything behind it, even if the blast breaks that cover.
- Ricochet stones turn arrows off either broad face at the angle they came in. Ends and top stop a shot. Inspecting a stone or an unlit fire always gives the same thought. [Arrow flight](../src/projectile.zig)
- Explosive barrels blow up from a Firebolt, a burning arrow, an imp's fireball or breath, a Fungal Shambler's pods or death, or another blast. Plain and cold arrows stop against the wood. The blast hurts hero and foes alike, hardest within a step and less toward `Yield.reach`. It builds burning on the hero and throws them back through a raised guard. Solid cover shelters, and the start of a roll slips through. Lock-on takes a barrel when no foe is in range, and switching targets includes them. A barrel blast can also fell a [standing trunk or snag bridge](MAP_EDITOR.md#other-props-and-fixtures). Firebombs and spore blasts leave trunks standing. A blown barrel stays gone until the hero rests or dies. [Barrel state and blast tuning](../src/keg.zig)

### Wards against foe attacks

Armor still softens direct hits. Wards then reduce the matching part of incoming damage, even from the traveler’s own Firebomb or Poison Vial. Breath, gas, spore puffs, Murkwater Corruptor rings and acid pools skip armor and still meet wards. Fractions of a point saved carry over until full health, so a ward can help against repeated small hits. [Incoming damage](../src/game_harm.zig) · [Attack types](../src/foe.zig)

| Damage | Examples |
| --- | --- |
| Physical | Pib chops, Mud Golem slams, Fire Imp claws, Mother Lantern's pincers |
| Fire | Firebombs, Fire Imp breath and fireballs, the fiery share of Fungal Shambler pods and death blasts |
| Cold | The cold share of Neruj's spore balls and the exploding mushrooms he and the Creeping Puffball grow |
| Lightning | Mother Lantern's flash |
| Chaos | Gas from Caustic Bloats and Poison Vials, Murkwater Corruptor rings, Creeping Puffball screeches and spore puffs, Mother Lantern's acid and the chaos share of fungal attacks |

Prismatic ward and Aegis add to fire, cold and lightning resistance. Void ward, Deep ward and Sporetender's Hood reduce chaos damage. Physical damage gets no ward reduction. Wards leave ailment buildup and ongoing ailment damage alone. They also leave lava, barrel blasts and damage dealt to foes alone.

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
| Poison | Mold Slime hits (large dose), murkwater, Bloat gas, Poison Vials, [Corruptor rings](FOES.md#murkwater-corruptor) | Drains health | Muted green bubbles rise and pop |
| Bleeding | Centipede bites (heavy) | Drains health | Dark red drops |
| Burning | Fire Imp breath and fireballs, lava shallows, barrel blasts, Firebombs and burning pitch | Drains health faster than poison, ends sooner | Short, pale flames |
| Confusion | Sporeling clouds, Neruj's spore balls | Reverses movement and directional dodges | Question marks orbit |
| Blinded | [Mother Lantern's flash](MOTHER_LANTERN.md#the-fight-agreed) | Cuts sight to arm's length for several seconds, even beside a fire | Dark motes spiral |

Bloat gas, Poison Vials, Corruptor rings and shallow lava also drain health directly. Marks vary in size, brightness and timing from one head to the next.

## Progression

Sitting fades into the **Crystal** menu while the clock pauses. The camera orbits the seat, moving closer near hills. Obstructions fade and distant scenery appears without marking it explored. Standing restores the play camera and your retro filter.

- **Level up** opens the [passive tree](../src/progression.zig), which you can also inspect in the **Tome**. Legacy and refunded points go first. Fragment prices rise slowly at first, then compound. A node can be refunded if the others stay connected, and the next price doesn't change.
- Side paths start at Vitality, Endurance and Luck. Paths meet only at gems. When loading an older save, the tree keeps every skill still connected to the root and returns detached points to the unspent pool at the same level and price.
- **Memorize spells** puts a spell whose scroll you own in your spell slot, or clears it.
- You start with one life flask. Each **Empty Flask** adds one permanent charge, initially allotted to life. It fills when you rest at a crystal or respawn. The Mana flask stays locked until you have two charges. Then **Allot flasks** moves charges between life and mana. The first Empty Flask opens a tip explaining this. Older saves keep their three charges and their allotment.
- **Leave crystal** resumes play at the same time of day.

In the tree, select with WASD, arrows, left stick or a click. Pan with a mouse drag or the right stick. Zoom with the wheel or D-pad up and down. **Fit view** shows all three branches. Crowns mark capstones. Nodes marked **Planned effect** are unavailable. A node with **Capstone effect planned** can still grant its listed stat bonus. [Passive bonuses and layout](../src/passive_nodes.zig)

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

- **Rest.** **Interact** at a crystal to sit and set your respawn point. It replenishes resources and flasks, clears ailments and returns ordinary foes to their posts on every map. Foes on other maps also return when you die. Boulders there stay as you left them, fallen or broken. Defeated bosses stay dead and their fog doors stay open through rest, death and travel. [Resting](../src/rest.zig)
- **Death.** A Crystalline Bud holds your Fragments where you fell or on nearby clear ground. If no spot is free it waits until foes return. You wake at your last crystal, even across maps, or at the map start. Dying empty-handed leaves no new bud. If Nikol or [one of his bandits](FOES.md#nikol-and-his-bandits) lands the killing blow while he lives on that map, he speaks over the body, then takes a quarter of the bud, rounded up. A worn Mourner's Ring keeps all your Fragments and breaks, and leaves no bud. It stays whole if you had none.
- **Continue** restores the traveler, clock, any outstanding bud on a named map and the chain of return doors.
- **World progress.** Resting saves every visited named map, including explored terrain, defeated bosses, chests, placed pickups, vines, gates, bridges, dropped ladders, cave-ins, dialogue and triggers. A drawbridge keeps each broken chain. Pending crossings resume if the trigger still matches and you remain on the destination side. Continue restores the last successful save, so rest after a victory before quitting.
- **Returning to a map.** Saved changes apply before arrival. Current sight is recalculated from where you stand. Boss defeats match the map, species and original position, even if the editor reorders placements. Older slots keep their saved map changes and begin tracking other maps, exploration and boss defeats from then on. [Checkpoints](../src/save_slots.zig)
- **Slots** show the area, the crystal name, playtime and a picture. The next rest updates an older save's picture and name.
- **Notices.** A turning light blue crystal above **SAVING...** marks a write, and a failure names the slot. If you heal fully before the first damage tip appears, it waits for the next damage.

### Save files

`save-1.json`, `save-2.json` and `save-3.json` live in the per-user folder even when playing from a checkout, shared by every build under that account. [Slot storage](../src/save_slots.zig) · [Save flow](../src/main.zig) · [Map and Look storage](MAP_EDITOR.md#saving-and-loading)

Reverie uses the folder below for new players. If only the older `Wanderer` folder exists, the game keeps reading and writing there so saves and editor files stay together. If both folders exist, Reverie uses `Reverie` and leaves the older folder alone.

| Platform | Reverie data folder |
| --- | --- |
| Windows | `%LOCALAPPDATA%\Reverie` |
| macOS | `~/Library/Application Support/Reverie` |
| Linux | `$XDG_DATA_HOME/Reverie` if set and nonempty, otherwise `~/.local/share/Reverie` |

## Foe pursuit and rewards

- **Routes.** Ground foes use [waypoints](../src/arena_navigation.zig) with straight hops of at most one leash length and a total path of four. Fliers fly home. On a floor wider than the [search area](../src/terrain_paths.zig), a foe gives up and stands still when its only way around cliffs or water strays farther from its goal than any route on the start map. A return timeout lets a stranded foe settle where it stops.
- **Bridges.** Ground foes detour around a trunk until it lands and can cross a plank bridge between banks at different heights. Rails and low decks block pursuit. A high deck leaves the path beneath open. Bloat gas settles on a deck within one step below the burst, otherwise on the surface underneath.
- **Rewards.** Foes award Fragments immediately. Each half of a split Mold Slime carries half its parent's. Summoned larvae pay less than roaming ones. Luck affects a separate roll for ground drops. [Fragment rewards](../src/foe.zig) · [Drops](../src/loot.zig) · [Combat](../src/game_foes.zig)
- **Pickups.** Every note and the first of each item get a centered popup. Dismiss them oldest first. Repeat pickups stack above the Fragment counter and fade. Another pickup of the same kind updates its count and extends the timer. Notices beyond the visible stack wait their turn. If either queue fills, a new entry drops the oldest in that queue. Checkpoints remember which items you have seen. [Loot notifications](../src/hud_loot.zig)
- **Fades.** Menus fade in and out, area titles fade during pause, and pickup and save notices can expire while a menu is open. [Notice timing](../src/main.zig)
