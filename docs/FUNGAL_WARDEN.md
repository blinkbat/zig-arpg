# Neruj, Fungal Warden

A towering mushroom on three long legs. Place him from **Units** or load [the practice clearing](../worlds/test/test_fungal_warden.world).

Sections marked **Agreed** record the owner's decisions, so ask before changing them.

[Feeling and discovery](DISCOVERY.md) · [Bosses](BOSSES.md) · [Foes](FOES.md) · [Verification](VERIFY.md)

## Attacks (Agreed)

| Attack | Phase | What happens |
| --- | --- | --- |
| Strides | 1, 2 | He takes long steps. Every footfall hurts whoever is under it. |
| Whip | 1, 2 | Up close he draws one long arm back and lashes it around in front of him. |
| Slap combo | 1, 2 | Five quickening slaps from alternate arms, then both arms come down together. |
| Shrooms | 1, 2 | He channels a crowd of fat, puffy shrooms out of the ground, spread far around him and in all sizes. They glow a soft crystal blue, swell and burst violently in a puff of blue smoke when touched or when their time runs out. |
| Spore balls | 1, 2 | He spits blue balls that hurt on impact and erupt into confusion gas. |
| Brawlers | 2 | He hauls [Fungal Brawlers](FOES.md#fungal-brawler) up out of the ground, two at a time, and backs away while they fight. |

A slow, heavy stomp is an addition to his strides, for a hero who stays close. In phase two he raises more shrooms at once. He has no lasers: that attack is [kept for another boss](LASER_BARRAGE.md).

## Combat

**Strides.** A step that would land beside the hero lands on them instead. Each step carries his body only while the foot is in the air. The raised foot commits to its landing point when it lifts, so stepping aside is enough. Between steps all three feet are solid, and there is room to run between any two of them. Every landing foot throws up stone, dust and spores and leaves a dent that slowly fades. In water it splashes instead.

**Stomp.** He hauls a knee up as high as his hip and rears back with both arms out. The foot follows the hero until it starts down. A guard does not stop it. Afterwards he sags forward with his head low, which is a good opening.

**Whip.** The arm coils back at head height, then sweeps low from his left to his right. It passes over anyone close to his legs, so he stomps there instead. Guard or parry it, or step out of reach.

**Slap combo.** Both arms cock back beside his cap, then swing in turn while he creeps after the hero. Each slap can hit once and can be guarded. He always finishes with the slam, which breaks through a guard. Backing out of reach early avoids all of it. The slaps pass over anyone right at his feet, but the slam does not. Afterwards he slumps, which is a good opening.

**Shrooms.** He squats, plants his arms wide and his crystal throbs. Nothing sprouts under the hero. A bigger shroom bursts wider. A touched shroom takes a moment to go off, long enough to roll away. They wilt harmlessly when he dies. Each burst throws blue light and casts shadows.

**Spore balls.** His head rocks back once, then nods for each of three balls. The first flies at the hero and the others land to either side. The gas builds [confusion](SYSTEMS.md).

**Brawlers.** He throws both arms up, drives them into the ground and heaves. One quick brawler and one slow one climb out on the hero's side of him but never past a wall or fog door, and cannot be hit until they are mostly out of the ground. He calls them the moment he falls to half health. His legs shoulder them aside.

While either stands he keeps back and never follows the hero. He only spits spore balls, and now and then raises shrooms. He backs away slower than the hero walks, slants along walls and stays near home, so the hero can run him down or deal with the brawlers first. His footfalls still hurt.

When the last one falls he rears up, flails both arms and stamps each foot in turn. Then he fights as before. The long wait for the next pair starts there. They wither when he dies or gives up and goes home. Killing them pays a token amount of Fragments, so farming them is no use.

**Tiring.** He chains his attacks for a while, taking slightly longer to recover from each. After enough attacks, or enough time fighting since the first, he folds over with his arms hanging, dims and heaves for breath. That is the longest opening of the fight. A stun or a trip home also rests him. [`Chain`](../src/fungal_warden.zig) holds both limits.

**Choosing.** He picks among the attacks that reach the hero and leans toward whichever he has gone longest without. Past a set wait, the most neglected one goes next. If the hero stands too close for a neglected attack, he strides back to make room for it. If they keep out of reach, he holds his ranged attacks for a while and hunts them with longer, quicker strides. He gains on a walking hero, but not on a sprinting one.

Melee lands anywhere around his legs, from the ground up to his trunk, including the gap between them. The hero can still walk through that gap. Arrows and Firebolts also hit his body and cap. Pushes and blows do not move him.

## Death (Agreed)

He dries and shrivels into a snag of himself, bark flaking off as he shrinks. His cap rots and falls beside him, then both fade out. It lands in the widest gap between his feet, however he was standing.

## Look (Agreed, from David's sketch and notes)

![Fungal Warden sketch: hero for scale, crystal, glow eyes, long legs](../concept-art/fungal-warden.png)

- **Scale:** about five times the hero's height, crystal included.
- **Character:** gross and wabi-sabi. Nothing on him matches. His limbs differ a little in length and thickness and leave his body at different points, and his eyes differ in size. Shelf mushrooms are his only growths, in tiers around his trunk and legs. Nothing drips from him.
- **Cap:** a large, slightly flattened bell with torn edges, faded and bruised patches and a few tight columns of red bumps. Gills hide in the shade underneath.
- **Crystal:** a small six-sided shard sunk upright into the front of the cap, with a blunt shard leaning off its right and a pointed one off its left. Small leaf-like spikes crowd the foot. [Sketch](../concept-art/neruj-crystal.png)
- **Eyes:** three round, lidless glowing eyes, one above two. They light what is near them.
- **Body:** a bare ribbed neck that widens into the cap, a short trunk and two handless arms.
- **Legs:** three, very long, narrow at the hip and wide at the ankle. Ragged cuffs hang over frilled soles.

**Motion.** His head rolls about on its own spring and never rests. Footfalls, blows and shots throw it further. He leads each step with the knee and leans away from the lifted leg. His foot sweeps around the planted ones and settles heel down. The stomp holds high before a harder drop. When his knees brush past each other, they ease back into line over the next few frames. A long reach stretches the leg a little so his hips stay up.

His head and arm tips trail the rocking trunk. The arms stay anchored at the shoulders and bow around the rising knees. A lash rolls down into a low sweep. The mesh, trail and contact checks follow the same curve. [Rig tests](../src/fungal_warden_test.zig) check clearance, sudden jumps during turns and folds along the arms during attacks.

Cap, bumps, gills, flesh, fringe, crystal, eyes and spores have separate Look controls. The crystal and eye colors also set the color of the light they give off. **Crystal** tints the shrooms too. **Spores** tints the balls.

## Editing him

Set yaw, scale, seed and spawn time in **Object**. Scale also changes his stride, reach and the parts of him that can be hit. Damage and health stay the same.

**Generator** adjusts build, cap, hem, spots, crystal, eyes, neck, torso, arms, legs and growths. Hold **Stomp**, **Whip**, **Slaps**, **Spores**, **Shrooms** or **Summon** to see him mid-attack. Play replaces the held pose with the combat rig and keeps his shape and colors.

Isolation changes the shared defaults. The map keeps overrides for each placement, including color, texture and finish for every part. **Set boss** links him to fog doors.

## Not decided

Leave his home in the world, his drops, lore and permanent death to the owner. He respawns like other foes for now.

## Code

- [`posed`](../src/fungal_warden.zig) turns state and progress into one rig. The model, contacts, trails and tests all read it.
- [Movement and attacks](../src/fungal_warden_ai.zig) plan each footfall and sweep the posed arm between ticks.
- [Shrooms and balls](../src/fungal_hazards.zig) live in `Game.fungi` and end with him. [Drawing](../src/fungal_hazard_art.zig)
- [Fight tests](../src/fungal_warden_test.zig) set up each attack directly.
- [Captures and clips](../src/shot_fungal.zig) run with [`--film`](VERIFY.md#clips).
