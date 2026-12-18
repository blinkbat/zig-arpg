# Mother Lantern and HUD checkpoint

Read [Feeling and discovery](DISCOVERY.md) first. Keep the boss bar free of hints. Let the player discover what the tail does. Preserve the other agents' working changes, including untracked boss files.

## In source

- [Mother Lantern](MOTHER_LANTERN.md) lies spent longer after her flash. Two larvae follow after a short opening, on a timer that a stun does not cancel. Her brood call brings four. Each flash leaves room for a brood call or threads, and she alternates when both are ready. The sweep is wider, longer and slower to tell. Her wounds spray and pool a luminous blood.
- Larvae are smaller, glossier and die to two light blows.
- V or left stick click toggles the lock point independently of enemy cycling. No cue on the boss bar.
- The lower-left equipment cross follows the sibling's staggered frame layout with Wanderer's simple icons: spell above, hands either side, flask below. Frames stay when empty. Bows keep their arrow count in their own slot, with no separate ammunition box and no permanent button labels. Status meters shift right to clear the flask.
- The scene loses much of its color while blinded. The dial shades through muted time-of-day colors.

## Verified

- `build.cmd check test install -Doptimize=ReleaseFast --prefix zig-out-dev` passes. The earlier test compiler exit code 5 did not recur.
- CPU captures cover the equipment states, controller prompts, blindness, lock markers, blood, encounter beats and larvae.

## Left to the owner

- Play the fight and judge difficulty, timing and variety.
- Illustrated item art and a separate ammunition box are deferred.
