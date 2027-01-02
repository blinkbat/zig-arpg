# Sounds

Open **Sounds** in the editor’s top bar. Start with what happens in the game, then choose how it sounds.

## Pick an action

The first page lists everything in the game that can make a sound, with a plain name such as **Pib is hurt** and a line on when it plays. Choose a group on the left, search, or turn on **Silent only** to find gaps. Search covers names, descriptions, groups and the sounds an action plays. **Play** previews what the game plays. Click an action to work on it. **< Actions** returns to the list.

## Give it a sound

The left side lists the sounds this action plays. Each action shuffles its sounds and plays each one once before shuffling again. With two sounds, either can play first each time. With three or more, the last sound of one shuffle never starts the next.

Game playback and the action list’s **Play** button add a slight wavering change in level and phase, even for a single sound. Individual previews, recordings, saved sounds and WAV exports keep the original mix. Footsteps stop while the hero is falling and resume on the ground.

Hitting several foes with one blow sounds about as loud as hitting one, whatever the mix of foes. Hurt and death sounds share that loudness, and the nearest foe sets it. Foes that wind up together share theirs the same way, as does any other action that repeats at once, such as chained kegs. [Mixing](../src/sound_io.zig)

- **Add from library** opens the library, sorted into [categories](#browse-the-library). Click a name to hear it, then **Add**. The game plays it at once.
- **New sound** starts a blank one. Choose a library sound, record, or drop a WAV file. **Save** puts it in the game.
- **×** stops the action playing a sound. Library sounds stay in the library. A version made here is deleted after you confirm.

**More** beside the sound’s name holds the rest:

- **Swap for a library sound** replaces the open sound. Save or undo your edits first.
- **Duplicate sound** saves a second version to change, so the action has more variety.
- **Copy to library** puts a copy of the open sound in the library for other actions.
- **Export WAV** writes a new 16-bit file in the local sounds folder.

Click a sound to edit it. Your first **Save** of a library sound makes a version for this action. The library sound and every other action that uses it stay as they were. A sound marked **Off** was swapped out. Open it and click **Save** to play it again.

Reopening **Sounds** refreshes the selected line after a script edit. If the action has gone away and has no linked sounds, the editor returns to the action list.

## Browse the library

Sounds sit in categories such as **Weapons**, **Footsteps** or **Menus and chimes**. Open one to see what’s inside, such as **Swings** or **Bows and arrows**, then open that to see the sounds. The number beside each is how many sounds it holds. One category stays open at a time.

Search looks at sound names and categories together, so **footsteps gravel** or **creatures slime** works. Results keep their category headings.

WAV files you drop while a subcategory is open go into it. Otherwise they go under **Unsorted** at the end. A copy of a library sound stays in the same category.

[Categories](../src/sound_theme.zig)

## Make a Pib attack sound

1. Open **Foes → Pib attacks** and choose **New sound** if a sound is already open. Put on headphones, click **Record**, make a short sound and press **Stop**. Recording uses the system default microphone, which closes when you stop or the window loses focus.
2. Open **Trim** and click **Trim quiet** to remove quiet ends. **More → Move to start** moves the block to zero so the attack has no extra delay.
3. Click **Add layer → From the library** and pick a sound to play on top. Its audible blocks share one empty layer, with their timing relative to the cursor. The editor bakes a block’s effects into the copy if it needs to preserve a limiter or a volume outside the slider’s range. **Record over this** records on an empty layer while the rest plays.
4. Click a block. Choose a **Preset** or click **Add effect**, then use **Play block** for the block or **Play** for the whole sound. **Bypass** lets you compare the recording.
5. Open **Whole sound**, turn on **Normalize**, listen and adjust **Sound volume**. Click **Save**.

## Find your way around

The page shows what the sound uses and opens the rest when you ask.

- The timeline shows one layer until you add another. Then each layer gets a name, **M** to mute and **S** to solo. Both also affect the saved sound. A layer you muted, soloed or turned down stays listed after its blocks go.
- The panel below edits one thing at a time: a **Block** in gold, a **Layer** in blue or the **Whole sound** in lilac. Its banner names what you’re editing, and the timeline lights every block the panel changes in the same color. Click a block or a layer’s name to switch, or use the tabs.
- The right side of the banner shows what else shapes what you hear, such as the layer’s volume, a mute or **Normalize**.
- Block tools and their shortcuts work only while a block is open. Undo and redo open the block, layer or whole sound they change.
- A block starts with **Block volume**, **Trim** and **Fades**. Effects join the list as you add them. The arrow beside an effect opens its finer controls, and **×** takes it off.
- **More** beside **Remove** holds copy, paste, **Match level**, **Move to start** and **Bake effects**.

## Trim

Drag either end of a block, or open **Trim**:

- **From start** and **From end** cut by the millisecond.
- **Trim quiet** removes quiet ends and leaves a small margin.
- **Start here** and **End here** cut at the cursor.
- **Undo trim** restores the full length of the block’s current recording. It leaves **Reverse** in place and cannot undo [baking](#effects).

Trimming hides audio without deleting it. A pitch bend or filter sweep keeps the part of its range you hear between the cuts. Extending the edges continues that change up to the control limits.

## Effects

Each block has its own effects. They run in the order listed on the block, except that **Volume** and **Fades** apply just before the Space effects.

| Group | Effects |
| --- | --- |
| Time | **Speed** moves pitch and length together. **Pitch** keeps the length. **Stretch** keeps the pitch. **Bend** slides the pitch. **Stutter** repeats slices. |
| Tone | **Low cut**, **High cut**, **Equalizer**, **Sweep** for a moving filter, **Vowel** for a mouth shape |
| Level | **Noise gate**, **Compressor**, **Punch** for the hit and what follows it, **Limiter** |
| Grit | **Tape**, **Drive**, **Fold**, **Crush**, **Ring**, **Noise**, **Crackle** |
| Movement | **Vibrato**, **Tremolo**, **Chorus**, **Flanger**, **Phaser** |
| Space | **Metal**, **Echo**, **Room**, **Reverb** |

Speed, Stretch and Bend change how long a block lasts, and the timeline follows. **Grain**, under Stretch, also shapes Pitch. Keep it short for hits and longer for voices.

**Bake effects** prints a block’s effects into a new recording so you can add the same effect twice or change the order. Use **Undo** while the bake is still in the sound’s history. To keep the original take and controls for later, choose **More → Copy to library** beside the sound’s name and give the copy a unique name before baking. Saving keeps only takes still used by a block.

## Layers

Playback, recording and paste start at the cursor. If the cursor reaches or passes the end, **Play** starts over. **Play block** starts at the block’s beginning. Click in a lane or drag along the time ruler. **Loop** repeats from the cursor to the end. **Stop** leaves the cursor where you set it. The live counter and waveform follow recording.

Drag a block to move it in time or between layers. Drop it below the last layer to start a new one. Overlapping blocks add together. Use the arrows below the layers to reach covered blocks in creation order. **Split** cuts at the cursor. **Reverse** flips the selected audio. **Remove** takes a block out of the sound. Undo restores a whole drag or a continuous series of nudges from one held key. An intervening edit starts a separate undo step. **Copy** carries the selected audio, trims and settings into another sound. **Paste** advances the cursor to the end of the copy.

Drop one WAV file while an action is open to add it at the cursor. Drop several, or drop onto the library or the action list, to add each to the library as its own sound, named after its file, trimmed and normalized. Files whose names are already in the library are skipped. The editor converts imports to 48 kHz mono. Each sound supports six layers, 96 blocks and a minute of timeline. Original takes stay available for trimming. Saving and reopening clears unreferenced takes and undo history.

| Action | Keyboard and mouse |
| --- | --- |
| Record or stop recording | R |
| Play or stop | Space |
| Rewind | Home |
| Move the cursor by 10 ms or 1 ms | Left / Right or Shift+Left / Right |
| Nudge the selected block by 10 ms or 1 ms | Ctrl+Left / Right or Ctrl+Shift+Left / Right |
| Zoom at the pointer or pan | Wheel or Shift+wheel |
| Split or remove the selected block | S or Delete |
| Cut everything before or after the cursor | [ or ] |
| Copy or paste a block | Ctrl+C or Ctrl+V |
| Copy or paste an effects style | Ctrl+Shift+C or Ctrl+Shift+V |
| Undo or redo | Ctrl+Z or Ctrl+Y / Ctrl+Shift+Z |
| Save or duplicate | Ctrl+S or Ctrl+Shift+S |
| Search actions or the library | Ctrl+F |
| Cancel the active edit, stop or go back | Esc |

If a library sound would run past the timeline or exceed the block limit, the editor leaves the whole layer out. Your selected layer and available recording space stay the same.

## Make a sound retro

**Tape** plays a block through worn tape. It thickens the lows, dulls the highs and adds fuzz with a little hiss that follows the sound. Fuzz depends on the take's own peak, so quiet and loud recordings wear the same. At stronger settings, Tape blends in a bit-crushed copy for a little extra crunch. The **Retro** preset sets Tape to a strong amount and clears the other effects. To keep them, use **Add effect → Tape** instead.

The pack sounds already in the game use **Retro**, or a lighter **Tape** where it would bury a bright sound such as water, leaves or coins. The rest of the library is clean.

## Pick a preset

Presets replace the block's volume, fades and effects. Hover over one to read what it does, then adjust the effects it added. Most sit near the dry sound's loudness, and **Normalize** evens out the rest.

| Use | Presets |
| --- | --- |
| Speech | **Voice**, **Whisper**, **Radio**, **Giant**, **Sprite**, **Demon** |
| Old tape | **Worn** for a light touch, **Retro**, **Scorched** for heavy fuzz, **Gramophone** |
| Hits and blasts | **Crunch**, **Iron**, **Deep**, **Thunder**, **Snap**, **Collapse** |
| Places | **Cavern**, **Crypt**, **Cathedral**, **Buried**, **Drowned**, **Distant** |
| Creatures | **Small**, **Swarm**, **Beast**, **Gullet**, **Hulk** |
| Magic | **Arcane**, **Phantom**, **Charge**, **Fizzle**, **Shimmer** |
| Machines | **Robot**, **Console**, **Broken**, **Engine** |

**No effects** resets the block’s effects, volume and fades. It leaves [trims](#trim), **Reverse** and any [baked effects](#effects) intact. **More → Copy style** and **Paste style** carry a block’s settings to another block, even on a different action.

## Sound packs

The library on David's machine holds these packs. All are [CC0](https://creativecommons.org/publicdomain/zero/1.0/), so the sounds can be edited, shipped and committed without credit. Each name ends with its pack.

| Suffix | Pack | Good for |
| --- | --- | --- |
| `Kenney impact` | [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Body, wood, metal, stone and glass hits, footsteps |
| `Kenney RPG` | [RPG Audio](https://kenney.nl/assets/rpg-audio) | Cloth, leather, doors, books, knives |
| `Still North` | Medieval [weapon impacts](https://opengameart.org/node/146863) and [textures](https://opengameart.org/content/medieval-sound-effects-weapon-textures) | Recorded blade, haft and hilt contact, swings and draws |
| `rubberduck RPG` | [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) | Creatures, slime, fire, stones, blades |
| `rubberduck bangs` | [25 CC0 bang / firework SFX](https://opengameart.org/content/25-cc0-bang-firework-sfx) | Explosions |
| `rubberduck creatures` | Creature SFX [one](https://opengameart.org/content/80-cc0-creature-sfx) and [two](https://opengameart.org/content/80-cc0-creture-sfx-2) | Monsters, bugs, slime, grunts |
| `rubberduck water` | [Water, splash and slime](https://opengameart.org/content/40-cc0-water-splash-slime-sfx) | Splashes, bubbles, slime, water loops |
| `rubberduck mud` | [25 CC0 mud SFX](https://opengameart.org/content/25-cc0-mud-sfx) | Steps in mud |
| `rubberduck breaks` | [Breaking, falling and hit](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) | Breaking glass, wood and rock, falling debris |
| `rubberduck metal wood` | [100 CC0 metal and wood SFX](https://opengameart.org/content/100-cc0-metal-and-wood-sfx) | Metal and wood hits, doors, keys |
| `rubberduck 100`, `rubberduck 200` | CC0 SFX [one](https://opengameart.org/content/100-cc0-sfx) and [two](https://opengameart.org/content/100-cc0-sfx-2) | Bells, doors, metal, glass |
| `rubberduck loops` | [30 CC0 SFX loops](https://opengameart.org/content/30-cc0-sfx-loops) | Rain, flowing and boiling water |
| `Nox Sound` | [Essentials Series](https://nox-sound-design.itch.io/essentials-series-sfx-nox-sound) | Footsteps on twelve surfaces, attack shouts, effort and pain |
| `Vehicle fantasy` | Fantasy [sounds](https://opengameart.org/content/fantasy-sound-effects-tinysized-sfx), [weapons and apparel](https://opengameart.org/content/fantasy-weapons-and-apparel-sfx-library) and [accessories](https://opengameart.org/content/fantasy-accessory-sfx-library) | Arrows and quivers, leather, bottles, coins, keys |
| `artisticdude RPG` | [RPG Sound Pack](https://opengameart.org/content/rpg-sound-pack) | Giants, ogres, shades, slimes, inventory |
| `artisticdude swishes`, `zombies`, `goblins` | [Swishes](https://opengameart.org/content/swishes-sound-pack), [zombies](https://opengameart.org/content/zombies-sound-pack) and [goblins](https://opengameart.org/content/goblins-sound-pack) | Swings and creature voices |
| `Ogrebane` | Monster packs [one](https://opengameart.org/content/monster-sound-effects-pack) and [two](https://opengameart.org/content/monster-sound-pack-volume-1), [freeze](https://opengameart.org/content/freeze-spell-0), [teleport](https://opengameart.org/content/teleport-spell) | Growls and two spells |
| `pauliuw` | [Monster or beast sounds](https://opengameart.org/content/monster-or-beast-sounds) | Beasts, demons, spirits |
| `lentikula`, `Kenney sci-fi` | [Combat Sound Effects](https://opengameart.org/content/150-combat-sound-effects), a CC0 collection that lists its sources | Elemental impacts, healing, explosions |
| `LEGIT Audio` | [Fire Staff](https://opengameart.org/content/fire-staff-sound-effects) | Fire casts |
| `Kenney interface`, `Kenney UI` | [Interface Sounds](https://opengameart.org/content/interface-sounds) and [UI SFX Set](https://opengameart.org/content/51-ui-sound-effects-buttons-switches-and-clicks) | Menu clicks, confirm, cancel, error |
| `LokiF`, `MouseBYTE` | [GUI Sound Effects](https://opengameart.org/content/gui-sound-effects) and [Chimey UI](https://opengameart.org/content/chimey-ui-sounds) | Soft menu tones and chimes |
| `Independent.nu` | [Wood cracks](https://opengameart.org/content/35-wooden-crackshitsdestructions), [punches](https://opengameart.org/content/37-hitspunches), [crunches](https://opengameart.org/content/5-break-crunch-impacts), [wet splats](https://opengameart.org/content/8-wet-squish-slurp-impacts) | Smashing wood, body hits |
| `qubodup` | [Bottle and drink](https://opengameart.org/content/liquid-bottle-drink-set), [wet towel](https://opengameart.org/content/40-wet-towel-clubpoundhitattack-sounds), [dry leaves](https://opengameart.org/content/20-rustles-dry-leaves), [dark](https://opengameart.org/content/3-dark-magic-spells), [earth](https://opengameart.org/content/earth-element-magic-spell) and [sand](https://opengameart.org/content/sand-spell) spells, [rat](https://opengameart.org/content/squeaky-rat) | Drinking, wet slaps, rustling |
| `Zane Little Music`, `congusbongus` | [Wet bone breaks](https://opengameart.org/content/fleshy-bone-breaksnap-sfx) and [bones rattle](https://opengameart.org/content/bones-rattle) | Bones |
| `JaggedStone`, `Someoneman`, `bart`, `IgnasD` | [Magic](https://opengameart.org/content/magic-spell-sfx), [cure](https://opengameart.org/content/cure-magic), [ice](https://opengameart.org/content/ice-spells) and [winch](https://opengameart.org/content/chain-winch-sounds), [ice shatter](https://opengameart.org/content/ice-breakingshattering) | Spells and chains |
| `EZduzziteh`, `AntumDeluge`, `trazzz123` | Frog [croaks](https://opengameart.org/content/frog-croaks) and [ribbits](https://opengameart.org/content/ribbit-frog-sounds), [mutant frog](https://opengameart.org/content/mutant-frog), [wings](https://opengameart.org/content/large-wings-flap), [deep roar](https://opengameart.org/content/cc0-deep-monster-roar) | Toads, wings, one huge roar |
| `Luckius`, `bonebrah`, `Oiboo` | [Paper](https://opengameart.org/content/various-paper-sound-effects), [stone door](https://opengameart.org/content/stone-door), [open chest](https://opengameart.org/content/open-chest-sfx) | Notes, doors, chests |

## Keep levels consistent

**Match level** sets the selected block’s volume using the source audio. Use it to balance raw takes before shaping them. **Normalize** is a saved switch for the whole mix. It measures the processed layers after layer gain, ignores very quiet windows and matches active RMS loudness with room for peaks. It recalculates when you render the sound. A sharp impact may stay quieter to preserve its peak. The meter shows peak level. Lower the input level and record again if the microphone clips.

Use **Whole sound → Sound volume** after normalization to set the relative importance of sounds. Keep small details like footsteps lower than speech. From quietest to loudest, the game’s sounds run: menu movement and footsteps, light swings and handling items, foes attacking, foes hurt, foes dying, the hero hurt, explosions. The more often a sound plays, the quieter it sits. Bosses sit above ordinary foes. Allow headroom for several sounds playing at once. **Normalize** cannot repair clipping that happened during recording.

## What makes a sound

| Group | Actions |
| --- | --- |
| You | Footstep, splash, roll, drink, hurt, death, revive, last stand |
| Your attacks | Swing, heavy swing, bow shot, firebolt, parry attempt, parry, block, guard break, hook fire, catch, glance and landing |
| Crystals | Sit, leave, learn or refund a passive, memorize a spell, set flasks |
| World | Enter cave, open gate, cross fog, climb or drop ladder, cut vines, inspect, boulder impact, keg and spore explosions, break bones, wood, goods or a drawbridge chain, throw a track switch |
| Loot | Open chest, take chest loot, pickup, reclaim bud |
| Menus | Open, close, move, confirm, cancel, switch tab, adjust a slider or amount, denied, start game, open or close the Tome, equip, remove or use an item, open or close a note, dismiss a tip, next line, choose a reply, end a conversation, open or close a shop |
| Foes | Separate [attack, hurt and death sounds](../src/sound_actions.zig) for each foe outside the Bosses group, including both split Slime sizes |
| Bosses | The same three actions for [each boss and the Twinned Centipede](../src/sound_bank.zig) |
| Dialogue | One action per Script line on the named map. The line ID and map filename identify the recording. Windows ignores filename case when matching voices. Renaming a map leaves its lines under **Other maps**. Advancing dialogue stops the previous voice. A response that repeats the same line plays its next variation. |

Attack plays as a foe winds up. Hurt requires health loss on a surviving foe. A killing blow plays Death instead, so give Death an impact too. Foes, blasts, falling boulders and breaking props get quieter with distance. An action with no sound is silent. Saved sounds play immediately, including in editor playtests. Each menu press plays one sound, and a choice with its own action, such as **Memorize a spell**, replaces **Confirm**. Pausing silences the world but lets **Open the pause menu** finish. The player's [volume and mute](../README.md#options) apply last, to the whole game and the editor. They never change meters, recordings or saved sounds. **Other maps** lists sounds on dialogue that isn’t in the open map, so you can still play, change or remove them.

## Files

- Editable sounds and exports stay under `sounds/` at the checkout root or in Reverie’s per-user data directory outside a checkout. Keep a backup of that folder. The **×** in the library deletes that sound after you confirm. Actions that use it keep playing it.
- Each sound’s file stores its category.
- The game embeds `src/assets/sounds.bank`. Only the sounds that actions play go into the bank, already mixed. Original takes are saved separately, including material outside trimmed edges. A sound whose takes are missing opens from the mix the game plays. A new build picks up the current bank. A standalone copy uses its embedded bank until a local override is saved.
- Saving sound work is independent of saving the map. If a sound saves but the game’s bank fails to update, the game keeps playing the previous mix and the sound keeps its asterisk. Save again to retry.
- Unreadable sounds stay on disk, and an unreadable bank blocks replacement. Removing a version made for an action moves its file aside first. If the bank update fails, the editor restores the file or logs the backup name if another file took its place.

