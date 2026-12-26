# How rough real castles are, and how rough ours is

Test your own part (about a minute, runs on the Dell):

    Tools/measure.sh Build/Form/try/<part>.vmsh

It prints every row below for your mesh, with **low** or **high** where it falls outside the real range. Add `most=80` for more wall faces or `box=x0,y0,z0,x1,y1,z1` for one corner of the world.

The numbers come from eight real sites, measured by the same program as ours ([measure.py](../../Tools/Form/scan/measure.py)).

## How to read "bend"

**Bend at 20 cm** means: take three points in a row, 20 cm apart. The bend is how far the middle one lies off the straight line between the other two. "Typical" is the middle value; one place in ten is rougher than "roughest tenth". It works the same on ground, faces, corners, foot lines and tops, and a plain slope counts as zero.

## What to aim at

Our castle is lived in and kept up, not a ruin. **Aim for the column "Kept-up castle" in the tables at the end.** In short:

| What | Which end of the real range | Why |
|---|---|---|
| Slow swelling of a face | the middle | kept walls swell as much as ruined ones (21 mm against 26) |
| Stones, joints, pits | the low end, up to the middle | mortar is renewed; kept castles have half the depth of ruins |
| Corners, small steps | the low end | kept 3.6 mm, middle 4.6 |
| Corners, how worn | the middle | kept corners are worn as much as ruined ones |
| Wall foot, 10 m rise and fall | below the middle | kept 0.44 m, middle 0.71 m |
| Wall foot, steps over 25 cm | the low end | kept 0.2 in 10 m, middle 1.6 |
| Wall tops | the low end, up to the middle | capping stones are put back |
| Yards and paths | the low end | trodden flat, but never smooth |
| Ground outside the walls | the middle | nobody levels it |
| Outworks, old walls, breaches | the middle and above | these are the ruins |

Two warnings. The kept castles are only two, both repaired in modern times, and their scans are coarser, so at 20 cm and below their numbers come out somewhat too smooth. That is why the aim runs from the kept value up to the real middle.

## The curtain: "right at 28 mm" and "too flat at 1.1 mm" are both true

They look through windows of different size. Over the whole face (6 to 16 m) the curtain lies 28 mm off a flat plane, and real walls 11 to 76. Inside half-metre squares, each against its own plane, the same curtain lies 0.8 mm off, and real walls 2.9 to 12.6, middle 8.1; kept castles 3.2. The wireframe audit's 1.1 against 6 to 11 is that second measure, done its own way. So the curtain has the right slow bulge and is missing its stones: it needs about 3 to 8 mm of relief inside every half metre, and the bulge should stay as it is. Both rows are now in the table below, and the table is the one to use.

**Ground beside walls (Learned ground, lead)**

| Distance | Typical bend, real | Roughest tenth, real | Ours, round 1 |
|---|---|---|---|
| 5 cm | 2.6 mm | 11 mm | 0.0 / 0.4 mm |
| 20 cm | 9 mm | 44 mm | 0.5 / 8 mm |
| 50 cm | 22 mm | 129 mm | 5 / 40 mm |
| 2 m | 127 mm | 543 mm | 58 / 330 mm |

- Rule of thumb: the typical bend is about one twentieth of the distance at every size from 5 cm to 2 m. The roughest tenth is about a quarter of it. Real ground has no size at which it goes smooth.
- Ours is smooth below 50 cm and about half as rough as it should be at 2 m.
- Sites differ by three to five times, so ground should vary from place to place. The smoothest is the cleared yard at Hohenecken (5 mm at 20 cm), the roughest the rubble at Pustý hrad (15 mm at 20 cm).

**Where the wall meets the ground (every builder)**

- In 10 m of wall the foot line goes up and down by 0.7 m in the middle case, 0.22 to 1.6 m over all, after its slope is taken out. Ours: 0.39 m, inside the range.
- What is missing is the small wander: bend at 50 cm is 38 mm for real (13 to 100), ours 8 mm.
- Real foot lines jump by more than 25 cm about 1.6 times in 10 m, where a stone, a footing or fallen rubble meets the wall. Ours never does. The best-kept castle has no jumps either, so put them at rock, corners and old walls.

**Faces (Curtain walls, Towers, Gates, Keep, Wards)**

- Slow swelling: a real face lies 11 to 76 mm off a flat plane, middle 26. Highest to lowest over the face is 23 to 166 mm, middle 63. Ours: keep 0.6 mm and gates 1.2 mm off a plane, which no real wall is. Curtain (28 mm) is right. Towers (60 mm) are inside the range, but their highest to lowest is 202 mm, a little too much.
- Stones and joints: bend at 20 cm is 5 mm for real (1.2 on the restored castle to 13 on the ruin), ours 0.0 to 0.4 mm. At 5 cm it is 3 mm, ours 0.0.
- Pits: the deepest twentieth of a real face lies 11 to 59 mm behind the face, middle 26. 7 % of the face is more than 2 cm deep and 4 % more than 5 cm (kept castles 3.5 % and 1.6 %). Ours: 0 to 10 mm.
- Lean (corrected 24 December, two scans were themselves tilted): on the kept castles more than half the faces are within half a degree of upright, some leaning out and some back, and one in seven slopes back by 2 to 6 degrees. An earlier version of this line said -2.4 to 4.1 degrees for the middle; it is -0.8 to 4.1.

**Corners**

- A real corner is worn back 18 to 103 mm from the sharp edge, middle 44. Ours: 6 mm.
- Seen as a line going up, it wanders 24 mm from straight (7 to 88), and stone by stone it steps in and out: bend at 20 cm is 5 mm, roughest tenth 14 mm. Ours: 0.0 and 0.3 mm.

**Wall tops and merlons**

- Along one level stretch the top is uneven by 66 mm in the middle case, 50 mm on kept castles, 8 at the least. Ours: gates 0, towers 2.5, keep 2.8, curtain 37 mm.
- Bend at 20 cm along the top: 18 mm, kept castles 4 mm. Ours 0 to 0.9 mm.
- Only two sites still have whole merlons, both Spanish and both repaired. Their merlons are 0.72 to 0.81 m wide with gaps of 0.29 to 0.58 m. Do not copy those widths; they are a local fashion. Copy the unevenness: widths vary by about 10 % of the average (4 to 39 %), gaps by 12 % (7 to 47 %). Our gaps on the keep vary by 5 %, which is too regular.

**Putlog holes**

- Too few sites show regular rows, so these are examples and not a range.
- Pustý hrad, 11.5 m wide face: 28 holes. One row about 7.5 to 8 m up has ten holes, with neighbours 1.2, 0.6, 0.9, 4.1, 0.4, 0.7, 1.7 and 0.7 m apart (two of the ten sit one above the other). Over all its rows the holes lie about 90 mm off a straight line. The next row down that can be made out is 4.6 m lower, with odd holes between.
- Holes measure 8 to 45 cm across, most 10 to 25 cm, and many have lost an edge.
- Hohenecken, Burg Dill, Enciso and Alhama show 2 to 11 holes a face with no full rows; most were blocked or have weathered away.
- For ours: keep the builder's rows, but drop or block a third or more of the holes, move each by up to 9 cm up or down, and vary the gaps by at least half of the average. The curtain's 16 holes in round 1 vary by 30 % and wander 65 mm. The one-third figure is my judgement from the pictures, not a measurement.

## Cliffs and rock faces (Rock up close, lead, River and canyons)

Five real faces measured the same way as ours: San Jacinto 8 and 13, San Gabriel 1706 (California, broken granite), Obergurgl (Alps, gully side), Granier (limestone cliff, coarser, so only its longer rows count). Ours is all the rock of round 1. "Straight piece" means how far a line up or across the face runs before it leaves a straight line by 5 cm.

| Measure | Real, low to high | Ours, round 1 | |
|---|---|---|---|
| Straight piece at 5 cm, middle | 0.46 to 0.67 m | 1.4 to 1.5 m | **pieces too long, about three times** |
| Turn from one piece to the next, middle | 21 to 33 degrees | 14 | **too gentle** |
| The same, sharpest tenth | 56 to 69 degrees | 34 | **no sharp breaks** |
| Straight piece at 25 cm, middle | 1.3 to 2.0 m (Granier 3.0) | 2.9 | too long |
| Ledges in 10 m of height | 1.6 to 4.2 | 1.5 | low |
| Ledge depth, middle | 0.46 to 0.54 m | 1.35 m | **far too deep** |
| Ledge depth, deepest tenth | 1.0 to 1.4 m | 2.8 m | **far too deep** |
| Bend at 20 cm, typical | 9 to 29 mm | 0 | **smooth** |
| Bend at 20 cm, roughest tenth | 35 to 124 mm | 16 | **smooth** |
| Bend at 50 cm, typical | 23 to 98 mm | 7 | **smooth** |
| Bend at 1 m, typical | 44 to 200 mm | 44 to 47 | at the low end |
| Bend at 2 m, typical | 104 to 390 mm | 157 to 160 | right |
| Bend at 5 m, typical | 350 to 920 mm | 510 to 550 | right |
| Share of rock overhanging (over 90 degrees) | 19 to 28 % | 5 % | **far too little** |
| Share at 80 to 90 degrees | 12 to 17 % | 6 % | low |
| Share at 65 to 80 degrees | 16 to 37 % | 18 % | right |
| Share at 50 to 65 degrees | 13 to 23 % | 42 % | **far too much** |

- In one line: our rock has the right shape from 2 m up and is empty below 1 m. It needs many short pieces (half a metre) that meet at sharp angles, more and shallower ledges, and undersides.
- The slope share matters as much as the roughness. Two fifths of our rock lies at the same 50 to 65 degrees. Real faces are steps: near upright or overhanging, then a ledge, then upright again.
- Real rock is about as rough up the face as across it, except the two San Jacinto faces, which are rougher across (upright cracks and ribs) by about two times from 1 m up.
- Scree lies at 32 to 40 degrees (Granier, averaged over 3 m).
- Limits: only the faces themselves, not the hill between them. Sizes below 10 cm are not measured on cliffs. Boulders and loose blocks lying on a ledge count as overhang where they stick out.
- Test your own rock on the Dell, a minute or two: `py/bin/python -I scan/cliff.py <mesh.vmsh> <out.json> [box=x0,y0,z0,x1,y1,z1]` in `~/.t3/scratch/vesper-form/scans`.

## How far to trust each site

Every castle's size was checked again on 24 December against outside sources: national air-laser heights, air photos, map outlines and published sizes.

| Site | What it is | Triangle or point size | Scale |
|---|---|---|---|
| hohenecken | large ruin, Germany | 4.7 cm | true metres (survey) |
| beilstein | ruin, Germany; only its ground is used | 1.3 cm | true metres (survey) |
| perlenberg | one weathered wall, Germany | 0.7 cm | true metres (survey) |
| enciso | one tower wall, Spain | 1 cm | true metres, checked to about 3 % |
| aragon | kept, repaired castle, Spain | 7.6 cm | true metres, checked to about 2 % |
| alhama | kept, repaired castle, Spain | 22 cm | 1 % small, checked to about 2 % |
| burg-dill | ruin, Germany | 12.6 cm | 0.7 % large, checked to 0.3 % against the state laser survey |
| pusty-gate | ruined gate tower, Slovakia | 6.2 cm | right to about 2 % |

- The scales are no longer a doubt. None moves a number here by more than about 3 %.
- Two models were tilted as a whole, aragon by 2.4 and alhama by 2.8 degrees. That is taken out of the "batter" row. The other rows take the slope out anyway.
- A row uses a site only if its triangles are fine enough for it. The 5 cm rows therefore rest on surveyed sites only, and all of those are ruins.
- The 5 cm rows still hold some scanner noise, perhaps 1 to 2 mm. That is my estimate and I have not measured it.
- "Real, low to high" leaves out the wildest tenth at each end. "Kept-up castle, aim for" runs from the middle of aragon and alhama to the middle of all sites; where those two are too coarse, it starts a third of the way up from the low end.
- Ground slopes over 60 degrees are in the cliff table and not in the ground tables.

## What numbers cannot show

A mesh can pass every row and still look made. Real ground also has stones that sit in it and not on it, with sharp upper edges and buried lower ones, slopes steeper on one side, flat-topped slabs, and runs with gaps between. Even noise of the right size has none of that. The blind tests are there to catch it.

## Every row, real against round 1

"All of it" is the middle value over all measured faces of round 1. A blank means that nothing there could be measured.
