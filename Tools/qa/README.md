# Test kit for the running app

`Tools/qa/build.sh <build>` takes `Build/Keep/src-<build>`, adds the probes in `Tools/qa/probe` to it as files of the same program, and builds `Build/QA/<build>/plain/qa` with the shared `Tools/app.sh`. No game file is changed. It is optimized file by file, not in one piece like the shipped app, so its step times are a little high. Never use `app.sh --from` for this: it would replace everybody's last good copies with older files. `Tools/qa/build-sanitized.sh <build> thread|address` is the old, heavy way, only for those two checks.
`Tools/qa/camp.sh <build>` runs the untouched app with, without and with the camp in a quiet window.
`Tools/qa/night.py <build>` runs a whole night at normal speed. It holds one picture lane, freezes and gives it back when a quiet window or a timing run comes, and writes `night.txt` and `night-pauses.txt`. When no new picture comes for 2 s it takes a `sample` into `logs/freeze-<time>.txt`.
After a night: `reel.py` (views, lengths, cuts), `Build/QA/venv/bin/python Tools/qa/missed.py <reel> <tale csv>` (which events the camera missed), then the sheets by eye: the wall test in `reel.py` uses the same poor data as the camera and misses blocked views. `Build/QA/views-25.json` is the fixed test set of 85 views.
The kit writes its diary to `Build/QA/<build>/nights-of-the-test.json`, never to the player's own.

`Tools/qa/round.sh <build> [build|battles|plain|fog|film|quiet|people|sound|screen|night]` runs the parts; logs go to `Build/QA/<build>/logs`.

**One job at a time, and always in the lane.** `Tools/qa/show.sh <build> <probe> [options]` runs a probe through `Tools/render.sh picture`, which waits for its turn and for quiet windows. Every probe that plays the game refuses to start any other way. Only `proof` and `stuck` run outside it: they are pure arithmetic and draw nothing. Do not start them while `Build/QUIET` exists. A game without a visible window still draws once its window is ordered in, so "no window" is no excuse to skip the lane.

| Probe | Needs a window | Finds |
|---|---|---|
| motion | no | company jumps, turns, speed, walls, houses, ground contact, overlaps, stuck, pops |
| people | no | the same for each soldier in Crowd, and sliding feet, marching in step, clones, men left behind |
| camera | no | jumps, snaps, ground and walls, look-distance leaps; `--random=<seed>` flies 60 random legs |
| hands | no | UX.md section 2 with real events, then odd input |
| listen | no | writes sound files offline, nothing is played aloud; `sound.py` measures them |
| proof | no | many battles from both seats: stops, numbers that are not numbers, feet off the ground, leaps |
| stuck | no | whole nights: companies that stand for over 90 s, sorted into fighting, at their goal, and faults; `--trace=<company> --from= --to=` follows one |
| fog | no | whether anything betrays a hidden enemy company, from both seats |
| film | no | the film camera left alone, then Space, orbit, resume; real time |
| restarts | yes | battles started one after another; counts pictures that stand still over half a second |
| cycle | yes | restarts, both sides, difficulties, speeds, memory growth, stalls |
| smooth | yes | whether each picture shows a new step; `--lump` tries one transaction a tick |
| windows | yes | sizes, resize, Dock, hide, sleep notices, focus; `--full` adds full screen |
| night | yes | a whole night in Watch, a line every 10 s; stops over 0.3 s with minute and view; graphics and program memory each minute; a picture every few seconds into `reel`; beasts into `beasts.csv` |
| tale | no | the battle alone as numbers, no picture and no lane: `--seeds=7,8 --out=<prefix>` writes `<prefix>-<seed>.csv`, when the court before the keep is reached, gates, walls, beasts |
| orders | hidden | real clicks for wings and engines on every kind of target from both seats; whether each order gets a visible answer; `--minute=5 --out=<folder>` for pictures |
| sheets | no | contact sheets of a reel, to be judged by eye |

`plain.sh <build> --siege` runs the untouched binary with system logging on. `sampled.sh` adds a stack sample.
On a busy Mac trust "longest still picture" before the stall list. Until 21:39 on 24 December the stall list joined several passes of the main loop into one, so older stall lengths may be too long.
Stalls over 25 ms are listed with the main thread's stack at that moment.

## The interface (for `hands` and `orders`)
The view is `HUD` and the first responder. Chosen companies: `hud.command?.chosen`. Engines: `hud.command?.engines`. Orders under way: `hud.command?.wishes`. Target pointed at: `hud.pointed`. Buttons: `hud.controls`. Bars: `hud.shown`. Calm view: `hud.calm`.
Start screen: `watch`, `command`, then `attack`, `defend`, `back`; during a battle also `continue`. In battle: `wing <id>`, `engines`, `back` (fall back), `leave`, `send`, `pause`, `faster`, `menu`, `calm`, `map`, `best`.
Test choosing in Attack or Defend, never in Watch. A box under 44 points each way is a click. A slide under 16 does nothing. With nothing showing, a click on a hidden button only brings the buttons back. `spectating` stays true on purpose.
Keys: 1 to 4 choose a wing and the same key again goes there, Tab is the map, H is the calm view, Space stops, Command-Z takes an order back.
