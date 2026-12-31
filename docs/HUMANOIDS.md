# Humanoid locomotion and weapon use

Work from the [hero's motion](../src/hero_motion.zig), [rig](../src/hero.zig) and [weapon poses](../src/melee.zig). Give each fighter a distinct stance and carry, with the same rules for balance, reach and contact.

## Rules

### Stride

- Advance the cycle by horizontal distance traveled divided by cycle length, using the movement that cleared collision. A blocked actor stops stepping.
- Exclude knockback, shoves, jumps and other motion with its own pose.
- Sample the other leg half a cycle later.
- Drive the walk and run blend from actual speed. Keep the blend into and out of movement separate, so a fully moving patrol still walks.
- The hero stores `Motion.gait` in cycles and most foes store `Foe.stride` in radians. Convert once at the rig boundary, and metres to model units before solving joints.
- Use `forwardCycle` for straight travel, `Sidestep` for lateral motion, a reversed phase for backing up and ladder rungs as targets on a climb.
- Blend back to the stance when movement stops. Keep both feet planted during a stationary look around.

### Feet and weight

1. **Contact.** Reach with the heel, foot under its hip in front view. The forward leg is nearly straight with a little bend left.
2. **Load.** Move the pelvis over the supporting leg. The planted foot moves back in local space by exactly the distance the body advances. Keep the sole level until the heel lifts.
3. **Pass.** The free foot clears the ground past the supporting ankle. Walks briefly overlap with both feet down. Runs have a flight interval. Knee fold and heel lift grow with speed.
4. **Push off.** Roll onto the toes, allowing for ankle pitch and toe length. Match ground speed at the next contact.

- Turn the pelvis toward the advancing leg and counterturn the ribs. Keep the gaze steady.
- The opposite arm comes forward with the leading foot. Use `Motion.armSwing` for phase, `stride` for leg flexion, `Motion.bob` for height and `Motion.stepSway` for weight transfer.
- Measure thigh and shin joint to joint on the standing model. Move the hip socket with the pelvis. Solve the knee with [`paper.twoBone`](../src/paper.zig) and a forward pole, drawing to its `middle` and `end`.
- Never draw to an unreachable target, which stretches the shin. Adjust pelvis, stride or foot target. A permanent deep squat means the chain is too long for the hip height.

### Ladder study

The old climb leaves the buckler between the glove and ladder. The sword hand never takes a rung. At the lip the whole figure crosses both rail ends in one tick. The [study of ladder limb sequences](https://pmc.ncbi.nlm.nih.gov/articles/PMC7215462/) distinguishes paired moves from staggered reaches. Offset the hands from the foot cycle, close both gloves on the wood and withdraw each boot before lifting it past a rung. Shift the hips over the loaded foot and turn the reaching shoulder forward. Use height as the clock so pausing and reversing work at any point. Lead the last step with one knee, lift the body clear and carry the camera across with the traveler.

### Weapons

- Attach each weapon to a grip frame and derive handle, palm, striking edge and second grip from it. Use one posed edge for the mesh, swept contact and [swipe trail](FOES.md#shape-and-combat).
- Put the shoulder on the turning rib cage. Fit the grip to arm reach before solving the elbow, with the pole out, down and back. See `melee.fitGrip` and `hero.Arm`. Check wrist and forearm too.
- Swing the loaded arm in a smaller arc than a free arm. A walking axe hangs clear of the shin. A shield in pursuit protects the chest and absorbs most of the swing. Check both hands after the shield breaks.
- Let empty gloves hang beside the coat in loose fists, with the fingers tucked under the thumb. Check both empty hands and each hand on its own. The hero carries a spear or poleaxe in front of the coat so both hands can reach the shaft. The staff rests vertically beside the hip in one hand.
- Use one guard weight for the visible shield and the block window. Lowering the shield must open the guard. Check the facing of incoming hits. A shove follows the shield face, which stays clear of the axe during a cut.
- Plant a support foot, turn hips and ribs into the windup, then let shoulder, hand and edge follow.
- Lead with the cutting edge. From shaft toward edge must have a positive dot product with the head's travel. Turn the grip between contacts on a reversing cut.
- Preserve the finishing grip and shoulder rotation across a combo link. No snap back to rest.
- For a two-handed blow, choose two points on one shaft and check both shoulder spans through lift, apex, contact and recovery. Keep the shaft clear of the face. If a grip exceeds reach, adjust the shaft or slide the support hand.
- Hold a stuck weapon's world transform steady as the hands release.
- For an airborne strike, sample the matching jump height at each point along the trail.

## Hero weapon motions

Read the silhouette at play zoom. Watch the feet and rib cage first, then follow the hand and the weapon tip separately. The hit, sound and trail should agree about when the weapon moves fastest. A miss still has to shed that momentum.

For a melee step, the foot on the attacking side goes first. Lower the hips as the stance opens. Land the leading boot before the rear boot lifts, then rise as the feet come back under the hips. Drive the stride from the [distance the hero actually moved](../src/game_attack.zig). Against a wall the knees still bend, but the feet stay put.

| Weapon | Load and delivery | Finish and reason to choose it |
| --- | --- | --- |
| Sword | Wind the ribs, lead with the elbow and let the wrist turn the edge through alternating level cuts. For the heavy cut, lift over the crown and fold forward. | Recover promptly to a low carry. Fast changes of direction and a free hand suit close exchanges. |
| Mace | Gather the head beside the shoulder. Start the turn while the head is still high, then let it fall across the body. Raise it higher for a committed downward blow. | Sink through contact and take time to lift the head out of the low finish. Short reach buys strong stagger with a shield available. |
| Spear | Carry point forward. Draw the hands back into the waist, push from the back leg and extend the front arm. Load deeper and step farther on the heavy thrust. | Withdraw along the entry line and keep the point trained forward between thrusts. Reach a distant foe in a narrow lane and miss a neighbor off that line. |
| Poleaxe | Turn with a wide grip. Steer the head with the forward hand and draw the butt across with the rear hand. Sweep across a group or raise both hands for a descending chop. | Let the head carry the torso beyond contact. Space control and displacement cost time, stamina and both hands. |
| Bow | Lift the bow arm, open the chest and draw toward the cheek. Keep the arrow on its sight line through the anchor. | The string hand travels back along the jaw while the bow stays up. A quick shot interrupts the draw early. Full draw trades time for range and damage. Keep the ready star visible over the hero from every heading until release. |
| Wand | Raise one hand outside the brim, point the wand skyward and hold it still while fire gathers. Drive the elbow forward and flick the wrist as the bolt breaks free. Mirror the gesture in the other hand. | Let the wrist settle before lowering the arm. A short channel leaves the other hand available. |
| Staff | Carry it upright at the side with one hand. Bring it clear of the brim before the free hand closes below the other. Load the knees and raise the shaft vertically with both hands. | Cast from high above the head. Keep the staff upright as the knees catch the weight. Lower it, open the lower hand and settle beside the hip. |
| Hookshot | Square the launcher to the line, brace before firing and take the kick through the elbow. | Keep tracking the hook through payout and return. Reach and stun make up for low damage and the wait for the chain. |
| Buckler | Bring the rim in front of the chest. Turn into a parry, sweep out and yield at the elbow on a block. | Bring the rim back as the parry closes. Guard protects the facing side and a timed deflection opens a counter. |

Use [fencing lunge mechanics](https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0171578) for the order of extension, [hammer loading](https://pubmed.ncbi.nlm.nih.gov/28166882/) for the effort of braking a weighted head, [Le Jeu de la Hache](https://www.selohaar.org/CW2010/Jeu_de_la_Hache_handout.pdf#page=4) for two-handed cuts and [World Archery's release exercises](https://extranet.worldarchery.sport/documents/index.php/Coaches/Accreditation/Coaching_Levels/MANUAL_COACHING_LEVEL_1.pdf#page=203) for follow-through. The casting gestures are invented. Keep a distinct beat at the top even on a tap. Holding extends that beat without another payment or extra damage.

Freeze the first frame of Firebolt flight. The hand should already be extended, the burning tip pointing down the shot line. For a held cast, releasing starts the same forward motion as a tap. Check that the bow's cool white star remains distinct from fire when seen over the hat.

Compare [move costs and timing](../src/hero_action.zig) at equal attributes. Check time to contact, damage per second over complete cycles, damage per stamina spent, distance gained during the step and the width of the hit separately. Check the [posed weapon](../src/melee.zig) at both ends of the active interval. Check Firebolt against nearby cover and a locked target, then release, hold and cancel each ranged action.

Run the focused CPU checks before a play review.

```powershell
.\test.cmd "-Dtest-filter=weapon tradeoffs" "-Dtest-filter=spear lunge" "-Dtest-filter=weighted swings" "-Dtest-filter=heavy weapons stay" "-Dtest-filter=the spear reaches" "-Dtest-filter=spear thrusts" --summary all
.\test.cmd "-Dtest-filter=wand and staff channel" "-Dtest-filter=Firebolt" "-Dtest-filter=bow star" "-Dtest-filter=bow at full draw" "-Dtest-filter=turn at full draw" "-Dtest-filter=stationary casts" "-Dtest-filter=committing to a heavy" --summary all
```

## Second reel study and corrections

Use `shots/weapon-motion-v2.mp4` at 30 fps as the baseline. It shows stationary practice from selected angles. The camera hides the string hand on release, the buckler never takes a blow and none of the cuts meets resistance. Check these again with the play camera.

| Where to look | Movement reference and correction to try |
| --- | --- |
| Wand and staff, 0–3.7 s | The little ring sits nearly still, then both weapons pitch down in the same beat. Borrow the breath before a [conductor's cue](https://api.pageplace.de/preview/DT0400.9781000789645_A43607893/preview-9781000789645_A43607893.pdf#page=33) for the wand. Open the free hand away from the ribs, gather from outside the hat and let the wrist rebound. Give the staff a deeper knee load and a longer two-handed press. Draw embers inward, flare at the crown, stretch the flame along the flight line and let fragments outlive the core. |
| Spear, 3.7–5.6 s | The heavy thrust folds down and pops upright with the withdrawal. In [Hōzōin-ryū](https://budojapan.com/kenjutsu-iai/20240421hzi/) the front hand guides while the rear hand drives and retrieves. Keep the point level as the hips drop, let the hands retreat first and keep the front foot under load longer. |
| Mace and poleaxe, 5.6–10.1 s | The head traces back toward carry as soon as it lands. [Hammer kinematics](https://pmc.ncbi.nlm.nih.gov/articles/PMC2901240/) suggest delaying the wrist after shoulder and elbow extension. Carry the mace across and down before gathering it in. Keep the same hand forward as in [the axe treatise](https://www.hroarr.com/manuals/01-polearms/Jeu%20de%20la%20Hache/Smith-Jason-Le-Jeu-de-la-Hache-translation.pdf#page=5), pull the butt under the opposite arm and let the knees catch the descending head. |
| Sword, 10.1–12.3 s | The edge skips across the front in a couple of frames, then hangs at full reach. Use [alternating sabre cuts](https://hemamisfits.com/2019/11/02/the-sabre-lesson-of-messieurs-billes-and-wachter/) as a guide. Ease the arm into a longer cutting arc, turn the edge during the link and gather the elbow for the next load. Check the transition into a heavy too. |
| Buckler, 12.3–13.8 s | The rim sweeps past the face, then floats back. [Forward coverage](https://www.hema101.com/post/sword-and-buckler-102-i33-part-4-defence) comes from extension. Present the boss early, deflect across the line, yield through the elbow and ribs under impact, then recover under cover. |
| Hookshot, 13.8–15.2 s | The chain returns to an almost motionless wrist. Adapt the ordered trunk and arm pull of a [rowing drive](https://www.britishrowing.org/indoor-rowing/go-row-indoor/how-to-indoor-row/british-rowing-technique/) to the fictional launcher. Keep the muzzle on the line under tension, catch the chain before lowering. |
| Bow, 15.2–18.1 s | The star survives the rear view. Retain its screen projection. Separate lift from draw and keep the bow extended while the string hand passes the jaw as in [Archery New Zealand's follow-through](https://www.archery.org.nz/wp-content/uploads/2024/09/Foundation-Coaching-Manual-2023v2.pdf#page=31). |

Two game references inform the checks. [Diablo IV's moving hit regions](https://news.blizzard.com/en-us/article/23746639/diablo-iv-quarterly-updatedecember-2021) suggest comparing first and last damage ticks with the visible edge. [God of War's throw and recall](https://blog.playstation.com/2018/03/19/god-of-war-first-hands-on-report/) give the return its own beat. Check whether the hook's catch can be read with the chain hidden behind the hero.

### What changed in the next takes

Follow the [software captures](VERIFY.md#clips) in `shots/wanderer-arms-and-sorcery.mp4`. Start with the play camera, then compare the close views at the same input tick. Check the reverse angle for the feet hidden by the cape. The brim can hide the entire shoulder from above.

- In v2 the sword crossed the front again on the way to carry. Study [Hutton's moulinets](https://amhebatesta.fr/wp-content/uploads/2018/09/atelier-sabre-hutton-1889-cold-steel.pdf#page=14) for the turn past the target. The elbow now folds after the edge crosses. An early return cut or overhead picks up the finish of the last cut. Compare the edge with the first stagger in play. The Pib can answer a slower windup.
- Use [two-handed guards](https://www.selohaar.org/CW2010/SpearPrimer2010.pdf#page=2) for hand spacing and [axe grips and passing steps](https://www.hroarr.com/manuals/01-polearms/Jeu%20de%20la%20Hache/Smith-Jason-Le-Jeu-de-la-Hache-translation.pdf#page=6) for the pull of the lower hand. The first trial pushed the axe head into the ground and the heavy thrust pulled the body upright too soon. Check the point during withdrawal and the knees as the head slows. The rear foot gathers after the drive.
- The v2 guard floated back without a hit. Compare the paired hands in [Sword and buckler](https://www.therionarms.com/articles/Schwert_Buckler_v050606.pdf) with the moment the incoming blow reaches the boss. The ribs give with the elbow and the knees take the load. The hook borrows from [rope pulling posture](https://tugofwarindia.in/wp-content/uploads/2023/05/Rulebook_Chapter-3_Indian-TW-C-Code-2013_3rd-Edition_2016_Revised.pdf#page=13). Its return pulls against the torso. At short range the hook can be out and back in a handful of frames.
- Turning at anchor used to spin both soles together. A stationary turn now alternates steps around a planted boot. Watch the white cue pass over the brim, then the string hand pass the cheek. The play take turns through a full circle while the close comparison repeats the shorter v2 turn.
- The wand uses [overarm throwing](https://pubmed.ncbi.nlm.nih.gov/8784962/) as a guide for sequencing the trunk and wrist. The staff leans into the lower grip. The old trail read as disconnected beads. A continuous taper now follows the core, with a separate flare at the crown and a rising spray on impact. A foreground wall can hide the burst. Check the open shot as well as the wall.
- Use [God of War's contact poses](https://blog.playstation.com/2022/10/04/game-developers-explain-what-makes-god-of-war-2018s-combat-tick/) to judge the instant of contact. Check shake and controller response separately. On a miss look for the hand to slow after the edge passes the target. Verify a direction change with both the chain window open and the weapon at rest.

### Follow-up after the third reel

At play scale the light thrust settles all the way back to its angled carry between attacks. Retain a forward guard for the next thrust. Check the opposite grip while turning the shaft and keep the point from bobbing below the line of attack. The hook's pull vanishes exactly when the head returns. Give the loaded wrist a short catch before lowering. Follow the planted leg through the change of weight on the sword, mace and axe. For the bow keep the white core readable against a bright surface and check the draw from the string side. Compare the two casting tools in motion as well as against the wall, particularly the off-hand wand.

### What changed in the fourth reel

- The last light stroke now leaves the hands in guard. The next light or heavy stroke starts from that guard, including the previous cut direction. Switching hands or weapons breaks the link. Compare the spear point between lunges and the low position of the mace head before it comes back across the body.
- In the first close cast the core dimmed between the staff's forward stop and visible flight. The final flash swells over the compressed core and overlaps the first flight frame. The bolt starts at the posed crown and accelerates away. The visible trail grows only over ground already covered. Check the flash against stone, the impact out in the clearing and the quiet fade at maximum range.
- The play view shows the bow turning through a complete circle at anchor. The white center stays over the brim when the bow passes behind the head. The string hand draws back past the jaw on release. Check the hook wrist for a second, smaller response when the chain seats and the buckler for a turn into the incoming blow.
- On a ladder, both hands leave the equipment and take the rungs. The first trial put the hands above the rungs by the distance traveled during the reach. Keep the reach ahead of the foot cycle and compensate for that extra height. Both heels used to slide over the lip together. The knees now clear the edge in sequence as the camera follows the body onto the landing. Simulation still exits at the original endpoint.
- Follow the dust behind a roll. The first push still lifts a full cloud. The settling steps leave a few small grains and very little haze. Water keeps its own splash count.

### Staff correction after the fourth reel

The side and rear captures show the problem. The shaft lies across the body in idle and pivots into a horizontal aiming pose on release. That reads like a short spear. Keep the staff plumb in the world even when the traveler leans. Both hands should close before the lift, stay spaced on the shaft until the release has settled, then separate. Let the knees preload the lift and absorb its return. Keep the high crown as the visible source of the flame. Check the brim, glove contact, foot of the staff, release height and empty hand at rest.

### Study for the sixth reel

Read the 30 fps sequences left to right. In v2 the sword covers most of the target in frames 312–314, then waits for the return. The wand burns like a stationary ring at frames 12–33. The later builds already join cuts, plant the boots and keep the staff vertical. Compare against those as well. In the current close take the staff hardly moves between frames 29 and 35, the axe comes back across during recovery and the bow turns away before we see the loose.

| Reference | Correction to check in the next take |
| --- | --- |
| [Hutton's horizontal cuts](https://amhebatesta.fr/wp-content/uploads/2018/09/atelier-sabre-hutton-1889-cold-steel.pdf#page=14) turn the hand after the crossing. | Spend more of the stroke moving through the line. Start with the ribs, turn the edge past the target, fold the elbow into the next load. Check for a false return cut on the way to idle. |
| [Hōzōin spear](https://budojapan.com/kenjutsu-iai/20240421hzi/) uses low hips, an upright back and a horizontal shaft. | Spread the hands during the draw. Drive the butt through the guiding hand, withdraw before standing up. Hold the rear boot through the lead plant. |
| [Hammer motion](https://pmc.ncbi.nlm.nih.gov/articles/PMC2901240/) puts wrist action after the arm drive. [The axe manual](https://www.hroarr.com/manuals/01-polearms/Jeu%20de%20la%20Hache/Smith-Jason-Le-Jeu-de-la-Hache-translation.pdf#page=21) works both ends of the haft. | Leave the mace head high behind the hand, then let it fall outside the knee. Keep a wider lever on the axe, brake the sweep across the far side and lift the head clear on recovery. Sink under a chop after the forward step. |
| [Sword and buckler](https://thearma.org/essays/falling-under-sword-and-shield.html) uses the boss offensively as well as to cover the weapon hand. [Rope pulling](https://tugofwarindia.in/wp-content/uploads/2023/05/Rulebook_Chapter-3_Indian-TW-C-Code-2013_3rd-Edition_2016_Revised.pdf#page=23) uses back and leg extension. | Punch out along the parry line, turn the rim and fold under a block. Set the launcher low, level it before launch and let the body pull against the returning chain. |
| [Archery follow-through](https://newyorkbowhunters.com/wp-content/uploads/2022/06/NY-Bowhunters-FullDraw-Summer-2022-Final.pdf#page=17) separates the drawing hand from a steady bow arm. | Raise first, then open the ribs and take the nock to the cheek. Relax the string faster than the hand travels back. Check the white star on the brim and against sunlit ground. |
| [Baton preparation](https://api.pageplace.de/preview/DT0400.9781000789645_A43607893/preview-9781000789645_A43607893.pdf#page=23) and the [two-handed overhead lift](https://www.acefitness.org/resources/everyone/exercise-library/182/overhead-slams/) give the two imaginary casts different sources of effort. | Sweep the wand up and out, lead the release with the elbow, flick and rebound. For staff, compress under the high hold, drive upward through both legs and catch the weight after the flash. Keep the crown plumb. |

At play zoom, apply [Diablo IV's effects hierarchy](https://news.blizzard.com/en-us/article/23746639/diablo-iv-quarterly-updatedecember-2021) and [Ghost of Tsushima's attack timing](https://blog.playstation.com/2020/06/23/ghost-of-tsushima-mastering-the-katana/). Keep the first response prompt, check the moving edge against first damage and reserve the brightest value for the release and hit. Draw fire inward from an uneven perimeter, break the ring at release, follow the actual bend away from the crown and throw fragments back from impact. Preserve the quiet range fade.

### Corrections after the first capture

The heavy spear had a real discontinuity. As the rear hand passed too close to the shoulder the fitted grip moved 35 cm in one simulation tick. Lowering the draw and correcting the pitch brought the largest jump below 6 cm in that take. The forward glove now guides the moving shaft. Derive the point, trail and contact from the same shaft even as the hands draw closer.

Keep the lead sole at the distance measured on planting if a collision stops the body partway through a stride. Lift it again to gather. On the sword, follow the turn of the ribs through the second cut and watch the hand fold before the overhead. On the mace and axe, compare the low finish on a miss with the start of the next light attack. The head should still be traveling after the hand starts braking.

The quick arrow originally left daylight between the nock and drawing glove. Check the nock before release and the separate hand and string positions afterward. The first reverse take also showed a gray charge star despite correct placement. Draw it with the other unlit glows so lighting direction cannot shade the white center. Keep the depth test and the projection onto the arrowhead.

Check the buckler against the staged blows. Watch the elbow yield on the first and the turned rim on the second. For the hook, watch the knees take up the slack as the head returns. For Firebolt, the wand's old firing point fell nearly six centimeters short of the end. The mesh and the flash now share the same tip. Compare the wand's wrist rebound with the two-handed push under the staff and follow the tail down from the crown.

```powershell
.\test.cmd "-Dtest-filter=spear feeds" "-Dtest-filter=checked lunge" "-Dtest-filter=spear cannot score" "-Dtest-filter=weighted blows" "-Dtest-filter=weapon recovery" --summary all
.\test.cmd "-Dtest-filter=bow string clears" "-Dtest-filter=bow star" "-Dtest-filter=Firebolt leaves" "-Dtest-filter=Firebolt trail" --summary all
```

## Review at game speed

- Watch the hero and the new foe cover the same ground at the same speed, from the play camera first, then in profile.
- Review a slow patrol, full pursuit, a stop and a turn from front, rear and profile. Follow one sole across a fixed mark for a full stance.
- Check the silhouette with the hero on all four sides. Watch weapon hand, shield rim and head through a complete attack, then again without the shield.
- Test first and last active frames, interruption, recovery, a sidestep and a hit from behind. The return cut must be able to land after the first hit's immunity expires.
- Use CPU fixtures for foot drift, sole clearance, segment lengths, grip reach and distance per cycle. Check bounds and the [triangle budget](CREATURES.md#triangle-counts-by-size) across poses. [Verification](VERIFY.md)

## Worked example

Trace the [Skeleton Warrior](../src/skeleton_warrior.zig) from `Gait.of` through `Gait.foot` and `Leg.of`. In stance the foot moves backward by the distance traveled. In recovery it moves forward one cycle length, eased at both ends. Separate landing times and stance lengths make the limp. `Rig.of` places the haft and shield, and `Pose.blade` and `Pose.shieldCenter` convert them to world space for combat.

```powershell
.\test.cmd "-Dtest-filter=skeleton warrior" --summary all
```
