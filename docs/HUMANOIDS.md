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

### Weapons

- Attach each weapon to a grip frame and derive handle, palm, striking edge and second grip from it. Use one posed edge for the mesh, swept contact and [swipe trail](FOES.md#shape-and-combat).
- Put the shoulder on the turning rib cage. Fit the grip to arm reach before solving the elbow, with the pole out, down and back. See `melee.fitGrip` and `hero.Arm`. Check wrist and forearm too.
- Swing the loaded arm in a smaller arc than a free arm. A walking axe hangs clear of the shin. A shield in pursuit protects the chest and absorbs most of the swing. Check both hands after the shield breaks.
- Use one guard weight for the visible shield and the block window. Lowering the shield must open the guard. Check the facing of incoming hits. A shove follows the shield face, which stays clear of the axe during a cut.
- Plant a support foot, turn hips and ribs into the windup, then let shoulder, hand and edge follow.
- Lead with the cutting edge. From shaft toward edge must have a positive dot product with the head's travel. Turn the grip between contacts on a reversing cut.
- Preserve the finishing grip and shoulder rotation across a combo link. No snap back to rest.
- For a two-handed blow, choose two points on one shaft and check both shoulder spans through lift, apex, contact and recovery. Keep the shaft clear of the face. If a grip exceeds reach, adjust the shaft or slide the support hand.
- Hold a stuck weapon's world transform steady as the hands release.
- For an airborne strike, sample the matching jump height at each point along the trail.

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
