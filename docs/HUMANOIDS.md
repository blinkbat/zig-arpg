# Humanoid locomotion and weapon use

Start with the [hero’s motion](../src/hero_motion.zig), [rig](../src/hero.zig) and [weapon poses](../src/melee.zig). Watch the hero and the new foe cover the same stretch of ground at the same speed. Compare them from the play camera first, then in profile. Give each fighter a distinct stance and carry while keeping the same rules for balance, reach and contact.

## Locomotion

### Drive the stride from travel

One cycle takes a foot from one landing to its next landing. Advance the cycle by horizontal distance traveled divided by cycle length. Use the movement that cleared collision. A blocked actor should stop stepping. Exclude knockback, shoves, jumps and other motion with its own pose.

Use `forwardCycle` for straight travel. The hero stores `Motion.gait` in cycles. Most foes store `Foe.stride` in radians. Convert once at the rig boundary. Sample the other leg half a cycle later. Use the actual travel speed for the walk and run blend. Keep the blend into and out of movement separate from speed. A fully moving patrol still walks.

### Plant the feet and carry the weight

1. **Contact.** Reach with the heel. Keep the foot under its hip in front view. In profile, the forward leg should be nearly straight with a little bend left in the knee.
2. **Load.** Move the pelvis over the supporting leg. As the body advances, move the planted foot back by the same distance in local space. Check the world position against a ground mark. Keep the sole level until the heel lifts.
3. **Pass.** Let the free foot clear the ground and pass the supporting ankle. Walks have a short overlap with both feet down. Runs have a flight interval. Increase the knee fold and heel lift with speed.
4. **Push off.** Roll onto the toes. Account for ankle pitch and toe length when placing the heel. Swing the foot through and match its ground speed at the next contact.

Use `stride` for leg flexion, `Motion.bob` for height and `Motion.stepSway` for weight transfer. Turn the pelvis toward the advancing leg and counterturn the ribs. Keep the gaze steady. The opposite arm comes forward with the leading foot. Use `Motion.armSwing` to keep them in phase.

Measure the thigh and shin from joint to joint on the standing model. Move the hip socket with the pelvis. Solve the knee with [`paper.twoBone`](../src/paper.zig) and a forward pole. Use its `middle` for the knee and `end` for the ankle. Drawing to an unreachable target stretches the shin. Adjust the pelvis, stride or foot target until the sole reaches the ground. A permanent deep squat often means the chain is too long for the hip height.

For a worked example, trace the [Skeleton Warrior](../src/skeleton_warrior.zig) from `Gait.of` through `Gait.foot` and `Leg.of`. During stance, the foot moves backward by the distance traveled. During recovery, it moves forward by one cycle length with easing at both ends. His legs keep separate landing times and stance lengths for the limp. Keep lengths in the same units. The rig converts metres to model units before solving the joints.

Use `Sidestep` for lateral motion, reverse the forward phase for backing up and target ladder rungs during a climb. Blend back to the stance when movement stops. Keep both feet planted during a stationary look around.

## Weapon use

### Carry and guard

Attach each weapon to a grip frame. Derive the handle, palm, striking edge and second grip from that frame. Place the shoulder on the turning rib cage. Fit the grip to arm reach before solving the elbow, with the pole out, down and back. See `melee.fitGrip` and `hero.Arm` for the hero’s proportions. Check the wrist and forearm as well as the hand.

Let the loaded arm travel in a smaller arc than a free arm. A walking axe hangs beside the thigh with the blade clear of the shin. During pursuit the shield protects the chest and absorbs most of the arm swing. The axe still moves opposite its leg. Check both hands after the shield breaks.

Use the same guard weight for the visible shield and the block window. Check the facing of incoming hits. Lowering the shield must open the guard. A shove follows the shield face. Pull it clear of the axe during a cut. In the [warrior rig](../src/skeleton_warrior.zig), `Rig.of` places the haft and shield. `Pose.blade` and `Pose.shieldCenter` convert those local points to world space for combat.

### Load, strike and recover

Plant a support foot, turn the hips and ribs into the windup, then let the shoulder, hand and edge follow. Put the cutting edge into the direction of travel. Preserve the finishing grip and shoulder rotation across a combo link. Check the transition frame by frame for a snap back to rest.

For a two-handed blow, choose two points on one shaft. Check both shoulder spans through the lift, apex, contact and recovery. Keep the shaft clear of the face. If a grip exceeds reach, adjust the shaft or slide the support hand along it. When a weapon sticks in the ground, hold its world transform steady as the hands release.

Use the same posed edge for the mesh, swept contact and [swipe trail](FOES.md#shape-and-combat). Test the first and last active frames, interruption, recovery, a sidestep and a hit from behind. Check that the return cut can land after the first hit’s immunity expires.

Check which edge leads by sampling the weapon head at successive poses. The direction from the shaft toward the cutting edge should have a positive dot product with the head’s travel during the strike. On a reversing cut, turn the grip between contacts. For an airborne strike, sample the corresponding jump height at each point along the trail.

## Review at game speed

Review a slow patrol, full pursuit, a stop and a turn from front, rear and profile. Follow one sole across a fixed mark for a full stance. Then check the silhouette at play zoom with the hero on all four sides. Watch the weapon hand, shield rim and head through a complete attack and recovery. Repeat without the shield.

Use CPU fixtures to measure foot drift, sole clearance, segment lengths, grip reach and the distance covered per cycle. Check bounds and the [triangle budget](CREATURES.md#triangle-counts-by-size) across poses. Follow the [verification guide](VERIFY.md) for builds and captures.

Run the warrior’s movement, reach and combat fixtures with `.\test.cmd "-Dtest-filter=skeleton warrior" --summary all`.
