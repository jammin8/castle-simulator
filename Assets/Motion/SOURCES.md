# Where the motion comes from

`motion.bin` is baked from two kinds of source. No other material was used.

## Motion capture

Carnegie Mellon University Graphics Lab Motion Capture Database, in the 2010 BVH conversion by B. Hahne, downloaded from the public mirror github.com/una-dinosauria/cmu-mocap. The files used, with the index and the conversion's READMEFIRST, are in `Build/motion-src`.

Licence, as quoted in READMEFIRST: "This data is free for use in research and commercial projects worldwide". The converter adds no restriction. This is a permissive notice, not CC0. Requested acknowledgment:

"The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."

| Take | Clips |
|---|---|
| 02_01 | walk |
| 02_03 | jog, guardRun |
| 08_01 | walkFast |
| 09_01 | sprint, flee (mirrored) |
| 16_33 | stop |
| 35_22 | run |
| 69_16 | turnLeft, turnRight, turnAround |
| 69_50 | walkBack |
| 74_16 | uphill |
| 77_02 | idleA |
| 79_68 | idleCold |
| 82_05 | sit |
| 82_06 | pushRam |
| 82_08 | idleE, start |
| 83_27 | stairs |
| 91_10 | walkSlow |
| 91_14 | walkTired |
| 91_24 | limp |
| 104_02 | downhill, guardWalk, sneak |
| 104_19 | march |
| 111_28 | idleC |
| 111_36 | carryWalk |
| 113_21 | idleB |
| 113_24 | throwStone |
| 137_28 | idleF |
| 137_32 | idleTired |
| 137_41 | idleD |
| 140_01 | rise |
| 141_16 | wave |
| 143_40 | stepLeft, stepRight |

All takes were cut, looped, retargeted to our skeleton and changed for posture, foot contact and joint speed.

## Our own synthesis

Everything else: guards, strikes, blocks, shoves, recoils, hits, bow work, climbing, cheering, shouting, drumming, help, cower and carried arms are posed and solved by `Build/motion/parts`. The twelve deaths are physical simulations of a jointed body, started from a posed blow.

The 31 waiting clips (`waitX`, `restX`) and `pick`, `tamp` and `weave` are also our own: posed by hand in `f_wait.swift` and `f_work.swift` and solved by the same program. No captured motion and no outside data is in them.
