# Neruj, Fungal Warden

A towering mushroom on three long legs. Place him from **Units** or load [the practice clearing](../worlds/test/test_fungal_warden.world).

[Feeling and discovery](DISCOVERY.md) · [Bosses](BOSSES.md) · [Foes](FOES.md) · [Verification](VERIFY.md)

## Rules

- Sections marked **Agreed** record the owner's decisions. Ask before changing them.
- Leave his home in the world, drops and lore to the owner. Like other bosses, Neruj stays dead through rest, death and travel. [Rest at a crystal](SYSTEMS.md#rest-death-and-saves) to save the victory before quitting.
- He has no lasers. That attack is [kept for another boss](LASER_BARRAGE.md).
- Between steps all three feet are solid, with room to run between any two.
- A raised foot commits to its landing point when it lifts, so stepping aside is enough. The stomp instead follows the hero until it starts down.
- Nothing sprouts under the hero. A touched shroom takes long enough to go off that they can roll away.
- Brawlers never climb out past a wall or fog door, and can't be hit until mostly out of the ground.
- At his default scale he backs away slower than the hero walks. His longer, quicker hunting strides gain on a walking hero. A sprint still outruns him.
- Killing brawlers pays a token amount of Fragments, so farming them is no use.
- Mesh, trail and contact follow the same curve. Keep arms anchored at the shoulders and clear of the rising knees.

## Attacks (Agreed)

| Attack | Phase | What happens |
| --- | --- | --- |
| Strides | 1, 2 | He takes long steps. Every footfall hurts whoever is under it. |
| Whip | 1, 2 | Up close he draws one long arm back and lashes it around in front of him. |
| Slap combo | 1, 2 | Five quickening slaps from alternate arms, then both arms come down together. |
| Shrooms | 1, 2 | He channels a crowd of fat, puffy shrooms out of the ground, spread far around him and in all sizes. They glow a soft crystal blue, swell and burst violently in a puff of blue smoke when touched or when their time runs out. More at once in phase two. While his brawlers stand he raises them more often, in far greater numbers and all across the arena. |
| Spore balls | 1, 2 | He spits blue balls that hurt on impact and erupt into confusion gas. |
| Brawlers | 2 | He hauls a [Fungal Oaf and a Fungal Ravager](FOES.md#fungal-oaf-and-fungal-ravager) up out of the ground and backs away while they fight. |

The slow, heavy stomp is an addition to his strides, for a hero who stays close.

## Death (Agreed)

He dries and shrivels into a snag of himself, bark flaking off as he shrinks. His cap rots and falls beside him, into the widest gap between his feet, then both fade out.

## Look (Agreed, from David's sketch and notes)

![Fungal Warden sketch: hero for scale, crystal, glow eyes, long legs](../concept-art/fungal-warden.png)

- **Scale:** about five times the hero's height, crystal included.
- **Character:** gross and wabi-sabi. Nothing on him matches. Limbs differ a little in length and thickness and leave his body at different points. Eyes differ in size. Shelf mushrooms are his only growths, in tiers around trunk and legs. Nothing drips from him.
- **Cap:** a large, slightly flattened bell with torn edges, faded and bruised patches and a few tight columns of red bumps. Gills hide in the shade underneath.
- **Crystal:** a small six-sided shard sunk upright into the front of the cap, with a blunt shard leaning off its right and a pointed one off its left. Small leaf-like spikes crowd the foot. [Sketch](../concept-art/neruj-crystal.png)
- **Eyes:** three round, lidless glowing eyes, one above two. They light what is near them.
- **Body:** a bare ribbed neck that widens into the cap, a short trunk and two handless arms.
- **Legs:** three, very long, narrow at the hip and wide at the ankle. Ragged cuffs hang over frilled soles.

**Motion.** His head rolls on its own spring and never rests, thrown further by footfalls, blows and shots. He leads each step with the knee and leans away from the lifted leg. The foot sweeps around the planted ones and settles heel down. Knees that brush past each other ease back into line. Head and arm tips trail the rocking trunk.

Cap, bumps, gills, flesh, fringe, crystal, eyes and spores have separate Looks. Crystal and eye colors also set their light. **Crystal** tints the shrooms and **Spores** the balls.

## Combat

| Move | Counterplay and timing |
| --- | --- |
| Strides | A step that would land beside the hero lands on them instead. His body moves only while the foot is in the air. Feet throw up stone, dust and spores and leave a fading dent, or splash in water. |
| Stomp | Knee up to the hip, both arms out. A guard doesn't stop it. Afterwards he sags with his head low, a good opening. |
| Whip | The arm coils at head height, then sweeps low from his left to his right. Guard, parry or step out of reach. It passes over anyone close to his legs, so he stomps there. |
| Slap combo | He creeps after the hero. Each slap hits once and can be guarded. The slam always follows and breaks a guard. Slaps pass over anyone at his feet, the slam does not. Backing out early avoids all of it. He slumps after, a good opening. |
| Shrooms | He squats, plants his arms and his crystal throbs. A bigger shroom bursts wider and each burst casts light and shadows. They wilt harmlessly when he dies. With brawlers out they come up anywhere within his leash of home, as thick on the ground as his other phase two crops, and each crop is gone before the next. |
| Spore balls | One rock back, then a nod for each of three balls. The first flies at the hero, the others to either side. The gas builds [confusion](SYSTEMS.md#ailments). |
| Brawlers | Half health unlocks the call. It takes priority at the next attack choice with the hero in front, in range, on the same level and clear of cover. One quick brawler and one slow one rise on the hero's side. While either stands he keeps back, slants along walls and stays near home, raising shrooms whenever he can and spitting balls in between. Footfalls still hurt. When the last falls he rears up and stamps, and the long wait for the next pair starts. They wither when he dies or goes home. |

- **Tiring.** Each chained attack takes slightly longer to recover from. After enough attacks or time he folds over and heaves for breath, the longest opening of the fight. A stun or a trip home also rests him. [`Chain`](../src/fungal_warden.zig) holds both limits.
- **Choosing.** He leans toward the attack in reach that he has gone longest without. Past a set wait the most neglected goes next, and he strides back to make room for it. If the hero stays out of reach he holds his ranged attacks for a while and hunts with longer, quicker strides.
- **Being hit.** Melee lands anywhere around his legs, from the ground up to his trunk, including the gap between them, which the hero can still walk through. Arrows and Firebolts also hit body and cap. Pushes and blows do not move him.

## Editing him

- **Object** sets yaw, scale, seed and spawn time. Scale changes stride, reach and hit zones but not damage or health.
- **Generator** adjusts build, cap, hem, spots, crystal, eyes, neck, torso, arms, legs and growths. Hold **Stomp**, **Whip**, **Slaps**, **Spores**, **Shrooms** or **Summon** to see him mid-attack. Play replaces the held pose and keeps shape and colors.
- Isolation changes the shared defaults. The map keeps overrides for each placement. **Set boss** links him to fog doors.

## Code

- [`posed`](../src/fungal_warden.zig) turns state and progress into one rig for the model, contacts, trails and tests.
- [Movement and attacks](../src/fungal_warden_ai.zig) plan each footfall and sweep the posed arm between ticks.
- [Shrooms and balls](../src/fungal_hazards.zig) live in `Game.fungi` and end with him. [Drawing](../src/fungal_hazard_art.zig)
- [Fight and rig tests](../src/fungal_warden_test.zig) set up each attack directly and check clearance, jumps during turns and folds along the arms.
- [Study a stride in six frames](CREATURES.md#neruj-in-stride) and compare the [attack stills](VERIFY.md#creature-shots) with the [clips](VERIFY.md#clips).
