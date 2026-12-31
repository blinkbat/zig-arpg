# Sounds

Open **Editor → Sounds** beside **Portraits**. The library stays on the left. The recording controls, level meter, name and Save stay at the top while you work in **Arrange**, **Effects** or **Assign**.

## Make a Pib attack sound

1. Put on headphones, select **New** and click **Record**. Make a short sound, then press **Stop**. Recording uses the system default microphone. The microphone closes when you stop or the window loses focus. The editor keeps the take on the timeline until you save or discard it.
2. Click **Trim** to remove quiet ends. **To start** moves the trimmed block to zero so the attack has no extra delay. Drag either edge back out to recover a breath or the end of a syllable.
3. For an overdub, click **Rewind**, select track 2 by number and record again. The editor plays the backing mix and captures just the microphone. Use **M** to mute a track and **S** to solo it. These controls also affect the mix you save.
4. Click a block and open **Effects**. Choose a preset, adjust the controls and use **Audition** for the block or **Play** for the mix. **Bypass** lets you compare the original. **Copy style** and **Paste style** carry the settings to another block, even in a different sound.
5. Click **Normalize**, listen and adjust **Master dB**. Click **Save** and name the session. In **Assign**, search for `Pib attack` and click **Assign**. Preview it with **Play** in the event row. The transport at the top always plays the open project.
6. Use **Save a copy** with a different name to make a second variation. Change it, save it and assign it to the same event. The game rotates through the assigned mixes. Try the same workflow with `Pib hurt` and `Sit at crystal`.

## Arrange

The cursor is the start of playback, recording and paste. Click in a lane or drag along the time ruler. **Loop** repeats from the cursor to the end. **Stop** leaves the cursor where you set it. The live counter and waveform follow recording.

Drag a block to move it in time or between tracks. Overlapping blocks add together. Use the arrows below the tracks to reach covered blocks in creation order. **Split** cuts at the cursor. **Reverse** flips the selected audio. **Remove** takes a block out of the session. Undo restores a whole drag or a continuous series of nudges from one held key. An intervening edit starts a separate undo step. **Copy** carries the selected audio, trims and settings into another session. **Paste** advances the cursor to the end of the copy.

Drop one WAV file onto Sounds to import it at the cursor. The editor converts it to 48 kHz mono. **Export WAV** writes a new 16-bit file in the local sounds folder. Each session supports six tracks, 96 blocks and a minute of timeline. Original takes stay available for trimming. Saving and reopening clears unreferenced takes and undo history.

| Action | Keyboard and mouse |
| --- | --- |
| Record or stop recording | R |
| Play or stop | Space |
| Rewind | Home |
| Move the cursor by 10 ms or 1 ms | Left / Right or Shift+Left / Right |
| Nudge the selected block by 10 ms or 1 ms | Ctrl+Left / Right or Ctrl+Shift+Left / Right |
| Zoom at the pointer or pan | Wheel or Shift+wheel |
| Split or remove the selected block | S or Delete |
| Copy or paste a block | Ctrl+C or Ctrl+V |
| Copy or paste an effects style | Ctrl+Shift+C or Ctrl+Shift+V |
| Undo or redo | Ctrl+Z or Ctrl+Y / Ctrl+Shift+Z |
| Save or save a copy | Ctrl+S or Ctrl+Shift+S |
| Find a sound or search Assign | Ctrl+F |
| Cancel the active edit, stop or go back | Esc |

## Keep levels consistent

**Level** sets the selected block’s gain using the source audio. Use it to balance raw takes before shaping them. **Normalize** is a saved switch for the whole mix. It measures the processed layers after track gain, ignores very quiet windows and matches active RMS loudness with room for peaks. It recalculates when you render the sound. A sharp impact may stay quieter to preserve its peak. The meter shows peak level. Lower the input level and record again if the microphone clips.

Use the master fader after normalization to set the relative importance of sounds. Keep small details like footsteps lower than speech. Allow headroom for several events playing at once. **Normalize** cannot repair clipping that happened during recording.

## Assignment checklist

Use the category buttons, search and **Unassigned** to find gaps. Each event accepts several sounds. Each sound can serve several events. **Unassign** removes only the current link. **Links** lists assignments across maps and lets you audition and remove a mix even without its editable session. Removing the last link removes that mix from the bank.

| Group | Events |
| --- | --- |
| Hero | Footstep, splash, roll, drink, hurt, death, revive, last stand |
| Combat | Swing, heavy swing, bow shot, firebolt, parry attempt, parry, block, guard break, hook fire, catch, glance and landing |
| Crystal | Sit, leave, learn or refund a passive, memorize a spell |
| World | Enter cave, open gate, cross fog, climb or drop ladder, cut vines, inspect, boulder impact, keg and spore explosions, break bones, wood or goods |
| Loot | Open chest, take chest loot, pickup, reclaim bud |
| Foes | Attack, hurt and death for Pib, Slime and both split sizes, Bloat, Golem, Spine Spitter, Regal Slime, Larva, Sporeling, Skeleton Warrior, Fire Imp, Mimic, Quayside Scavenger, Corruptor, Creeping Puffball, Fungal Devourer, Fungal Oaf, Fungal Ravager, Fungal Shambler and both bandits |
| Bosses | Attack, hurt and death for Twinned Centipede, Mother Lantern, Great Twinned Toad, Fungal Warden and Nikol |
| Voices | One event per Script line on the named map. The line ID and map filename identify the recording. Windows ignores filename case when matching voices. Reassign after renaming a map. Advancing dialogue stops the previous voice. A response that repeats the same line plays its next variation. |

Attack plays as a foe winds up. Hurt requires health loss on a surviving foe. Distant foes get quieter. Empty events are silent. Assignments take effect immediately, including in editor playtests. Events play the same 16-bit mix before and after reopening the bank. Saving an assigned project refreshes all its links.

## Files

- Editable sessions and exports stay under `sounds/` at the checkout root or in Wanderer’s per-user data directory outside a checkout. Keep a backup of that folder. **Delete** removes the session and its assignments after confirmation. Independent copies and exports survive.
- The game embeds `src/assets/sounds.bank`. Only assigned, rendered mixes and their routing information go into the bank. The project saves original takes separately, including material outside trimmed edges. A new build picks up the current bank. A standalone copy uses its embedded bank until a local override is saved.
- Saving sound work is independent of saving the map. If a session saves but its assignments fail to update, the game keeps playing the previous mix. Reopening the session shows an asterisk when its name or rendered audio differs from the assigned version. Save again to retry.
- Unreadable sessions stay on disk, and an unreadable bank blocks replacement. Delete moves a linked session aside before removing its assignments. If the bank update fails, the editor restores the session or logs the backup name if another file took its place.

