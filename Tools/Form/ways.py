import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import plan
ROAD = {r["name"]: r["points"] for r in plan.ROADS}

def road(name, surface, a=0, b=None, back=False):
    p = [list(q[:3]) for q in ROAD[name][a:b]]
    if back: p = p[::-1]
    p[0] = p[0] + [surface]
    return p

WILD = json.load(open(os.path.join(HERE, "../../Build/Form/wild-ways.json")))["ways"]
FIT = os.path.join(HERE, "../../Build/Form/ways-fit.json")
FIT = json.load(open(FIT)) if os.path.exists(FIT) and not os.environ.get("RAW") else {}
CLEAR = {}

TRACKS = os.path.join(HERE, "../../Build/Form/cuts.json")
TRACKS = json.load(open(TRACKS)) if os.path.exists(TRACKS) else {}

HELD = set()
LANE = min((p[0] for p in TRACKS.get("lane", [])), default=0) < -20
RAMP = False

def track(name, surface, back=False, keep=None):
    from findway import thin
    q = [(v[0], v[-1], 0.0) for v in TRACKS.get(name) or [p[:2] for p in ROAD[name]]]
    if back: q = q[::-1]
    if keep: q = [v for v in q if keep(v)]
    q = [list(v) for v in thin(q, 0.7)]; HELD.update((v[0], v[1]) for v in q); q[0].append(surface); return q

def held(points):
    HELD.update((v[0], v[1]) for v in points); return [[v[0], v[1], 0.0, *v[2:]] for v in points]

def mine():
    q = track("mine", "turf")
    for v in q:
        s = "turf" if v[0] > -50 else "road" if v[0] > -72 else "soil" if v[1] > 66 else "forest" if v[1] > 28 else "soil"; v[3:] = [s]
    return q

def wild(name, flat, steep="broken", back=False, skip=None, wet=None):
    from findway import thin
    q = [(v[0], v[2], v[1], v[3], v[4] if len(v) > 4 else 9.0) for v in WILD[name]["points"]]
    if back: q = q[::-1]
    if skip: q = [v for v in q if skip(v)]
    keep = [tuple(v) for v in thin([v[:3] for v in q], 0.6)]; at = [i for i, v in enumerate(q) if tuple(v[:3]) in keep]; out = []
    for a, b in zip(at, at[1:] + [at[-1]]):
        part = q[a:b + 1]; l = math.dist(q[a][:2], q[b][:2]) or 1; grade = abs(q[b][2] - q[a][2]) / l
        CLEAR[(q[a][0], q[a][1])] = [round(min(v[3] for v in part), 2), round(min(v[4] for v in part), 2)]
        out.append([q[a][0], q[a][1], q[a][2], "shallow" if wet and wet(q[a]) else steep if grade > 0.4 else flat])
    return out

DROPPED = {"old-tower-strip"}
MEASURED = {"block-fan": [[-60, -93, 10.6, "boulders"], [-57.6, -93.7, 10.9], [-57.1, -91.5, 11.8], [-57.5, -89, 13.1], [-55.6, -88, 14.3], [-54.8, -84.8, 15.0], [-54.2, -83.3, 16.3], [-51.8, -82.5, 17.2], [-51.6, -80.8, 18.1, "turf"]],
    "stream-bed": [[104, 18, -5.15, "shallow"], [107, 16, -4.78], [107, 11, -4.51], [106, 4, -4.22], [102, -4, -3.87], [98.7, -6.2, -4.31], [98.1, -10.1, -4.3], [96.2, -13.6, -4.31], [93.6, -16.6, -4.32], [91, -19.7, -4.33], [88.7, -23, -4.33], [86.6, -26.4, -4.33], [85.8, -28.2, -3.85], [85.2, -31.1, -3.94], [85, -35.1, -4.04], [84, -38, -3.74], [85, -41, -3.3], [85.5, -44, -3.02], [86.2, -47, -1.96], [85, -50, -2.49], [84.5, -52.3, -1.9], [86, -55, -2.49], [86.3, -57.5, -1.76], [85, -60, -1.94], [83.2, -62, -1.81], [83.6, -64.2, -0.98], [85, -66.2, -1.1]]}

WAYS = [
 dict(id="crown-road", name="Crown road", kind="approach", side="south", links=["bridge", 0, 2, 12], width=6.5, points=road("crown", "road"), users="army company file one troll horse cart engine",
  cover="none", hidden_from=[], noise="loud", cause="The only dry line up the gate slope, worn and mended for centuries.",
  opens="Crown gate broken or opened", closes="Bridge at (0,131) broken; burning wrecks between the gate towers",
  attack="Fastest and widest, and the only way in for carts, trolls, rams and towers (gate 7 x 4.6 m). Trolls must haul the engines up the 14% stretch at (4, 18).", defend="Every bow and engine on the south front reaches it.", answer="Obvious: the front is always manned."),
 dict(id="west-road", name="West gate road", kind="approach", side="south", links=[0, 1, 11], width=1.9, points=road("west", "road"), users="file one horse",
  cover="none", hidden_from=[], noise="soft", cause="Beasts are driven from the road to the ward in single file.", opens="West gate broken, or unbarred from inside", closes="Gate blocked from inside in minutes: it is only 2.4 x 2.6 m",
  attack="Splits the front from the Crown gate. Two men abreast at the gate, no ram bigger than four men carry. Sappers go for the patched filling round it, the weak point of the whole wall.", defend="Lip tower and Sheep tower shoot along it from both sides; a sally in single file comes out here.", answer="Crossfire from two towers, and a gate that a cartload of stone shuts."),
 dict(id="east-road", name="East gate road", kind="approach", side="south", links=[0, 3, 13], width=2.7, points=road("east", "road"), users="company file one horse cart",
  cover="none", hidden_from=[], noise="loud", cause="Track for grain and flour from the mill.", opens="East gate broken; the 1.6 m everyday leaf lets people and led horses through, the mill cart (1.8 m) only with the large leaf open", closes="Gate blocked from inside",
  attack="Lowest sill of the three gates, nearest to the barn for cover. A ram on poles fits the 3.2 x 3.4 m arch, no engine does.", defend="Rock turret and Mill tower flank it.", answer="The ward behind is the lowest and is shot into from the terrace."),
 dict(id="till-bank", name="Below the West road", kind="approach", side="south", links=[0, 1, "ravine-mouth"], width=5, points=[[-14, 82, 0, "turf"], [-31, 73, 0.4], [-47, 64, 0.8], [-55, 54, 1.6], [-57, 40, 1.0], [-59, 30, 0.2], [-58, 20, 0.2], [-60, 12, 0.6, "soil"], [-58, 3, 1.4, "broken"], [-58, -2, 1.8]], users="company file one troll horse",
  cover="Broken Wall, Dry Drain, Grandfather Stone, a clay bank", hidden_from=["west road", "camp"], noise="soft", cause="Ice left a long low hump of clay and stones here when it went.", places=["Broken Wall", "Dry Drain", "Grandfather Stone"],
  opens="always", closes="Burning brush; soft after eight minutes of heavy rain",
  attack="By night or in smoke a company waits under the road's steep west side, 45 m from the wall, then goes round the rock under the Sheep tower into the ravine.", defend="A sally from the West gate takes it from behind.", answer="Sheep tower and Great tower see all of it by day; no engine can follow; Cotton Moss lies behind it."),
 dict(id="terrace-edge", name="Under the High Bank", kind="approach", side="south", links=[0, 3, 4], width=5, points=track("shelf", "soil", back=True, keep=lambda q: q[1] > 58) + (held([[90, 55, "soil"], [91, 48], [85, 43, "turf"]]) + [[76, 48, -2.4]] if RAMP else [[84.5, 58.2, -3.4, "turf"], [78, 57.8, -1.6]]) + [ [72, 57.5, -2.5], [62, 59, -4.0], [57.5, 58, -3.5], [56.6, 53, -2.9], [56.8, 48, -2.4], [57, 40, -2.4], [55, 28, -0.8], [53, 16, 0.4], [51, 8, 1.7, "broken"]], users="company file one troll horse",
  cover="bank 3.5 m high, barn, Field Bank, Gapped Hedge", hidden_from=["south"], noise="soft", cause="The stream once ran higher and cut this step in its own silt.", places=["The High Bank", "Lower Step", "Field Bank", "Gapped Hedge", "Bramble Bank"],
  opens="always", closes="Barn on fire lights it all; silt turns to mud in rain",
  attack="Hidden to the barn, 45 m from the Mill tower.", defend="Mill garrison stops it at the barn walls.", answer="Whoever holds barn and mill owns it."),
 dict(id="sunk-lane", name="Sunk lane", kind="approach", side="south", links=[0, 2, 3], width=2.3, points=track("lane", "soil") + held([[-9, 32.5, "turf"], [-8.5, 26], [-8, 18]]) if LANE else [[20, 56, 0.5, "soil"], [20.4, 47, 2.4], [18, 38, 4.7, "road"], [16.2, 29, 5.6, "soil"], [17.8, 21, 6.8, "gravel"], [16, 13, 3.8, "broken"]], users="file one",
  cover="1 to 2 m deep, narrow, with two bends: hides crouching men in its bottom from part of the south wall", hidden_from=[], noise="soft", cause="The approach trench of the old siege, half filled since; rain and feet keep it open.",
  opens="always", closes="Knee-deep mud and water after rain; two carts block it",
  attack="Sappers creep from the Crown road round the west to z 36, then go on under shields.", defend="The south wall looks into its bends; a post there sees who enters.", answer="Slow, muddy, and it ends 30 m short of the wall."),
 dict(id="secret-tunnel", name="The secret way", kind="secret", side="west", links=["ice-channel", "keep-cellar"], width=0.9, points=[[-147, -84, 46.1, "gravel"]] + wild("Secret_way", "slab", "broken") + wild("Secret_way_below", "slab", "stairs", wet=lambda v: v[2] < 3.95) + [[-15.8, -79.6, 18.0, "paving"], [-15.0, -76.2, 18.0, "paving"]], users="one file", cover="rock overhead", hidden_from=["all"], noise="echo", cause="A natural rift behind the ridge, joined to the cellar by hand when the first keep stood here.", places=["Winter Hall", "The Swallow", "Cold Mouth"],
  opens="Known only to a few; the trapdoor opens upwards into the old store", closes="Gate frame in the neck; store door barred from the cellar; hidden beck over the knees after eight minutes of storm; collapse",
  attack="A few come up inside the keep.", defend="A sally or a flight out behind the ridge.", answer="One at a time through a hole 0.8 m wide: a warned guard of six ends it."),
 dict(id="sally-tunnel", name="Sally tunnel", kind="secret", side="west", links=["ravine-floor", "brook-wood"], width=1.0, points=[[-61, -34, 3.0, "rubble"]] + wild("Sally_tunnel", "slab") + [[-72, 65, -0.6, "soil"]], users="one file", cover="rock overhead", hidden_from=["all"], noise="echo", cause="Dug from the ravine's foot along the bed where the sunk beck runs.", places=["Cold Mouth", "Beckside Alders"],
  opens="Bushes and a hurdle pulled away", closes="Water after rain; a dozen stones", attack="Once found, a covered way to the foot of the west wall.", defend="Comes out behind the diggers and the west flank of the camp.", answer="It still begins outside the wall: the Shepherd's door must open first."),
 dict(id="trial-drift", name="Old trial drift", kind="secret", side="south", links=["sunk-lane", "lip-tower-foot"], width=1.0, points=wild("Trial_drift", "rubble"), users="one file", cover="rock overhead", hidden_from=["south field"], noise="hammering carries", cause="Quarrymen tried the bed for good stone and gave up.", opens="always", closes="Counter-mine; stones and fire from Lip tower",
  attack="Sappers start four metres in, under Lip tower.", defend="They know the noise of picks.", answer="Dust, spoil and hammering tell the defenders."),
 dict(id="sheep-track", name="Sheep track", kind="flank", side="west", links=[0, 5, 6, 7, 10], width=2.6, points=track("sheep", "soil"), users="company file one troll horse",
  cover="little", hidden_from=[], noise="soft", cause="Flocks walked it between field, shoulder and pasture.", opens="always", closes="Rocks rolled from the shoulder; a felled tree at (-81,-18)",
  attack="The one way a whole company with ladders reaches the west and north sides.", defend="In bow range of the west wall for 90 m; twenty hold the bend at (-81,-18).", answer="Slow, seen, and strung out in pairs."),
 dict(id="cabin-wood", name="Cabin wood", kind="flank", side="west", links=[5, 6, 19], width=8, points=[[-68, 26, 4.4, "turf"], [-75, 33, 5.6, "forest"], [-86, 33, 7.4], [-94, 26, 8.6], [-99, 16, 10.5], [-106, 2, 14.5], [-105, -12, 16.6], [-101, -20, 17.0], [-100, -31, 17.0], [-94, -37, 16.6], [-84, -35, 16.0, "turf"]], users="company file one",
  cover="trees, convex slope", hidden_from=["west", "south"], noise="dry leaves and twigs", cause="Wood kept for the log cabin; too steep for sheep to clear.", opens="always", closes="Fire in dry wind",
  attack="A loose company gains the shoulder without being shot at.", defend="Watch hut hears it: leaves and dead wood crack.", answer="No order on arrival: a rock lip leaves one gap of 2.5 m under the Watch hut, and eight people hold it."),
 dict(id="squint", name="The Squint", kind="hidden", side="west", links=[5, "watch-hut"], width=1.2, points=wild("The_Squint", "gravel", skip=lambda v: v[1] > -28.2) + held([[-99.0, -29.6, "gravel"], [-98.5, -31.0], [-97.5, -31.4, "rubble"]]), users="file one", cover="slot 3 to 5 m deep", hidden_from=["west", "south"], noise="echo", cause="A slab of the shoulder crept downhill and left a gap behind it.", places=["The Squint"],
  opens="always", closes="One stone rolled in at the top", attack="Comes up behind the Watch hut.", defend="Gets the hut's men away.", answer="Whoever is in it cannot turn round."),
 dict(id="mine-way", name="Mine way", kind="flank", side="west", links=["beck-arch", "old-wood", 5, "ridge-path"], width=2.2, points=mine(), users="company file one horse", cover="old wood", hidden_from=["castle", "camp after the arch"], noise="twigs", cause="Pack ponies carried iron from the Rust Hole over the Beck Arch.", places=["Beck Arch", "Burner's Shack", "Black Hearths", "The Old Wood", "Miners' Tip", "Rust Hole"], opens="always", closes="Arch broken; fire in the wood",
  attack="Comes on to the ridge path above the sheep track's defenders.", defend="Long way back from the bridge to the shoulder.", answer="80 m longer than the sheep track; the wardens live there."),
 dict(id="ravine-floor", name="Dry ravine", kind="flank", side="west", links=[1, "ravine-crossing", "ditch-west"], width=3.5, points=[[-54, 16, 0.6, "gravel"], [-55, 2, 1.4, "boulders"], [-57, -10, 2.4, "gravel"], [-58, -18, 3.2], [-62, -38, 5.4], [-63, -55, 7.2, "boulders"], [-62.5, -67, 8.8, "gravel"], [-62, -80, 10.6], [-59, -88, 12.0, "boulders"], [-57, -98, 13.6, "gravel"], [-45, -106, 15.6, "rubble"]], users="file one",
  cover="walls 4 to 8 m", hidden_from=["camp", "west shoulder", "pass"], noise="stones clatter and echo", cause="Meltwater ran here beside the ice and left it dry.",
  opens="always", closes="Runs knee-deep after eight minutes of storm; defenders drop stones and fire",
  attack="Dead ground under the west wall: bows on the walk cannot reach the near foot.", defend="Best sally route, and Ravine tower stands over it.", answer="Noise and dropped stones."),
 dict(id="postern-path", name="Shepherd's path", kind="link", side="west", links=[6, "ravine-crossing", 11], width=1.8, points=track("postern", "soil"), users="file one", cover="ravine sides", hidden_from=["south", "north"], noise="soft",
  cause="Herdsmen's short cut to the bench.", opens="Door opened from inside or forced", closes="Door walled up; the path cut at the ravine",
  attack="A few who win the door open the West ward.", defend="Sallies, messengers, wounded.", answer="1.5 m wide, watched by Ravine tower and Shoulder turret."),
 dict(id="winter-hall", name="Through Winter Hall", kind="hidden", side="west", links=[6, "ravine-floor"], width=1.8, points=held([[-84, -50, "turf"], [-88, -59]]) + wild("Winter_Hall", "gravel", "boulders", back=True) + [[-62.5, -62, 5.2, "boulders"]], users="file one", cover="rock overhead", hidden_from=["all"], noise="echo", cause="Old water passage under the shoulder.", places=["Winter Hall", "Upper Mouth", "Lower Mouth"],
  opens="always", closes="Stones rolled on the upper ramp", attack="Forty wait warm, 12 m from the foot of the west wall.", defend="A sally comes out on the shoulder behind the besiegers.", answer="Two mouths, each held by five."),
 dict(id="rib-side", name="Behind the rib", kind="flank", side="west", links=[6, 7], width=6, points=[[-88, -38, 16.2, "turf"], [-98, -48, 17.6], [-100.5, -62, 21.5, "brush"]] + held([[-101.4, -68, "brush"], [-103.8, -72.5], [-104, -77], [-103.2, -83]]) + [[-101, -90, 23.3], [-95, -98, 20.6, "turf"], [-86, -102, 20.4], [-79, -98, 20.2]], users="company file one",
  cover="rock rib 3 to 4 m high", hidden_from=["west"], noise="soft", cause="Ice smoothed the bench and left one hard bed standing.", opens="always", closes="Sheepfold walls held against it",
  attack="Passes the west wall outside its sight.", defend="Hides the reserve that strikes a column on the sheep track.", answer="15 m longer and overlooked from the ridge."),
 dict(id="ridge-path", name="Ridge path", kind="flank", side="west", links=[5, 19, 20], width=1.4, points=track("ridge", "turf"), users="file one", cover="broken", hidden_from=["south after the first bend"], noise="soft",
  cause="Watchmen's path to the ridge shelter.", opens="always", closes="Three people in the narrows at (-131,-70)",
  attack="Height over bench and wall; signals; stones to roll.", defend="Watch fires see the whole camp.", answer="Slow and thin: whoever is there is missing below."),
 dict(id="shoulder-path", name="Shoulder path", kind="link", side="west", links=[19, 6], width=1.4, points=track("shoulder", "gravel"), users="file one", cover="broken", hidden_from=[], noise="gravel", cause="Zigzags to bring hay down.", opens="always", closes="Stones rolled from the ridge",
  attack="Down on the Watch hut from behind.", defend="Quick way to man the ridge.", answer="Loose stones give it away."),
 dict(id="scree-path", name="Scree path", kind="link", side="west", links=[20, 7], width=1.4, points=track("scree", "fineScree"), users="file one", cover="none", hidden_from=[], noise="loud scree", cause="Runs down the cone below the saddle.", opens="always", closes="Slides after rain",
  attack="Down in a rush, 30 seconds.", defend="Climbing it tires men out.", answer="One way only in practice: down."),
 dict(id="scree-traverse", name="Scree traverse", kind="flank", side="north", links=[20, 10], width=1.4, points=track("screepass", "coarseScree"), users="file one", cover="folds", hidden_from=["west"], noise="scree", cause="Goat line where the coarse blocks lie still.", opens="always", closes="Rockfall",
  attack="Reaches the Pass road without touching High pasture.", defend="Links the saddle watch to the pass.", answer="Across loose blocks in the dark: sprains and noise."),
 dict(id="cleave", name="The Cleave", kind="hidden", side="west", links=["beck", "channel-south"], width=1.2, points=[[-74, 64, -0.2, "soil"]] + wild("Cleave, in the stream", "shallow", "shallow") + wild("Side_Chimney", "boulders") + track("cleave-out", "turf"), users="one file",
  cover="slot 9 m deep, trees", hidden_from=["castle", "west shoulder", "camp"], noise="drowned by falling water", cause="The beck sawed down one joint; a chimney beside the fall leads out.", places=["The Cleave", "Kestrel Spout", "Side Chimney", "Beck Fan"], opens="low water", closes="Beck in flood fills the slot",
  attack="Ropes in the chimney bring a file up to the bench behind the ridge.", defend="One watcher with a horn at the top is enough.", answer="Knee-deep, hands needed in the chimney; no shields."),
 dict(id="ice-channel", name="Ice-edge channel", kind="hidden", side="west", links=["channel-south", "notch", 20], width=8, points=[[-153, 29, 41.5, "turf"], [-148, 14, 42.3], [-150, -18, 43.7, "bog"], [-147, -47, 45.0, "turf"], [-152, -71, 45.6, "fineScree"], [-145, -98, 45.9, "turf"], [-138, -107, 46], [-133, -118.5, 46], [-122, -118, 46]], users="company file one",
  cover="own walls 4 to 7 m, but open to the castle for 22 m where the west stream breaks through (z 8 to 30)", hidden_from=["castle", "west shoulder", "high pasture"], noise="soft", cause="A stream ran here between the ice and the mountain.", places=["Saddle Pools"], opens="always", closes="Held at the Wind Notch or at the saddle",
  attack="Eighty can gather behind the ridge without a tower seeing them, if they cross the gap by the stream in the dark or in ones and twos.", defend="So can a flanking reserve.", answer="Only thin paths lead in and out."),
 dict(id="notch", name="Wind Notch", kind="choke", side="west", links=["ice-channel", 19, "long-scree"], width=1.4, points=[[-147, -47, 44.4, "turf"], [-140, -47, 43.0, "gravel"]] + track("notch-east", "coarseScree"), users="file one", cover="notch 4 m deep, then none", hidden_from=[], noise="loud scree", cause="A weak joint band across the ridge, widened by spill water; its scree lies below.", places=["Wind Notch", "The Long Scree"], opens="always", closes="Three people or a rolled block",
  attack="From behind the ridge straight down on the sheepfold and the rib.", defend="Three hold it against a hundred.", answer="Against the sky at the top, loud at the bottom."),
 dict(id="burn-side", name="Hollow and Pinch", kind="flank", side="north", links=[7, "hollow", "burn", "pass-north"], width=1.4, points=[[-75, -90, 20.2, "turf"], [-79, -100, 20.4], [-85, -108, 22.9, "forest"], [-77, -121, 24.7], [-73, -126, 26.0], [-64, -136, 25.5], [-59, -142, 26.5, "turf"], [-56, -148, 26.0], [-53, -155, 28.7], [-48, -161, 29.1, "brush"], [-52, -167, 30.8]] + held([[-56, -172, "broken"], [-57.4, -174.5], [-58, -177], [-59, -179]]) + wild("Pinch, in the stream", "shallow", "shallow", back=True, skip=lambda v: -60 < v[0] < -36) + track("pinch-out", "gravel"), users="file one",
  cover="combe, birch, slot 11 m deep", hidden_from=["castle", "pass gate", "toll house"], noise="drowned by the burn", cause="A small side glacier's bowl, drained by a burn that cut down a fault.", places=["Root Wall", "Hollow of the Pass", "Burn Spout", "The Pinch"], opens="low water", closes="Held at the mouth of the Pinch; burn in flood",
  attack="A company waits in the Hollow; a file at a time comes out on the Pass road behind whoever defends it.", defend="Relief slips past a blocked road.", answer="The mouth of the Pinch is 40 m of open ground from the road."),
 dict(id="pass-road", name="Pass road", kind="approach", side="north", links=["north", 10, 16], width=5.0, points=road("pass", "road", back=True), users="army company file one troll horse cart",
  cover="none", hidden_from=["south"], noise="loud", cause="Lowest gap in the range, cut by the ice.", opens="Pass gate", closes="Planks of the ditch bridge lifted; toll house held",
  attack="Shuts the castle in and takes it at its highest, thinnest ward.", defend="Relief and food come this way.", answer="One bridge 3.5 m wide over the ditch."),
 dict(id="burn-bank", name="Under the burn bank", kind="flank", side="north", links=["north", "burn", 10], width=2, points=[[-22, -300, -1.5, "gravel"], [-32, -256, 4.0], [-21, -222, 7.6, "boulders"], [-27, -198, 11.0], [-34, -178, 15.6, "broken"], [-40, -158, 17.6, "brush"], [-30, -140, 18.4, "turf"], [-8, -132, 18]], users="file one",
  cover="bank 3 to 6 m", hidden_from=["pass road", "toll house"], noise="drowned by the burn", cause="The burn has cut below the road.", opens="always", closes="Flood",
  attack="An ambush beside the relief column.", defend="Scouts ahead of the relief see who waits at the pass.", answer="Dead end if the burn crossing is held."),
 dict(id="white-lane", name="Broken Wood", kind="flank", side="north", links=["pass-north", 10, 9], width=2.5, points=[[-4, -214, 12.2, "turf"], [16, -204, 15.5, "brush"], [34, -188, 21, "forest"], [52, -174, 25], [58, -158, 23, "coarseScree"], [60, -138, 19, "turf"], [68, -118, 13.4, "coarseScree"], [78, -102, 9.0, "soil"], [82, -92, 7.5]], users="file one",
  cover="fallen trunks, Toll Pines", hidden_from=["pass gate", "toll house"], noise="dead wood", cause="Snow breaks the trees here most winters and carries stones with them.", places=["Snow Wall", "Broken Wood", "White Lane", "Toll Pines", "Felled Rides"], opens="always", closes="Fire in dry wind",
  attack="Sixty lie among trunks 40 m from the Pass road.", defend="Bowmen here rake the road.", answer="Nobody gets out of it quickly, least of all in armour."),
 dict(id="ditch-floor", name="Ditch floor", kind="link", side="north", links=["ditch-west", "ditch-east"], width=3, points=[[-41, -110.5, 12.6, "rubble"], [-28, -110, 11.4], [8, -109.5, 11.0], [30, -112, 10.6], [47, -112, 8.6, "broken"], [58, -106, 7.4], [72, -97, 5.6, "rubble"], [85, -80, 4.2, "boulders"]], users="file one",
  cover="5 to 7 m deep", hidden_from=["pass road"], noise="rubble", cause="Cut by the builders for the wall's stone.", opens="always", closes="A turret looks along it",
  attack="Sappers go to work on the north wall's foot.", defend="Moves men between ravine and gorge out of sight of the pass.", answer="Ditch turret and Stream tower look along it."),
 dict(id="mill-road", name="Mill road", kind="approach", side="east", links=[0, 3, 4], width=4.5, points=road("mill", "road"), users="army company file one troll horse cart engine", cover="barn, walls", hidden_from=[], noise="loud", cause="Corn in, flour out.", opens="always", closes="Farm buildings held",
  attack="Engines reach the Mill meadow and the south-east corner.", defend="Three stone buildings to hold.", answer="House by house."),
 dict(id="gully-path", name="Gully path", kind="flank", side="east", links=[4, 8, 9, 10], width=2.2, points=track("gully", "soil"), users="file one company horse", cover="gorge side, brush", hidden_from=["south", "pass"], noise="water covers it", cause="Millers and washerwomen up the stream; drovers beyond.",
  opens="always", closes="Rockfall or two carts at (76,-62)", attack="A company in pairs reaches the Water gate and the Pass road unseen by the south.", defend="Everything from the wall above falls on it.", answer="Under the highest cliff and wall: one alarm and it is a trap."),
 dict(id="stream-bed", name="In the stream", kind="hidden", side="east", links=[4, 8, "falls"], width=3, points=[[104, 18, -4.9, "shallow"], [102.5, 5, -4.7], [93, -8, -4.3], [87, -22, -3.8], [84, -34, -3.5], [82, -48, 1.8, "boulders"], [80.5, -58, 2.2]], users="file one",
  cover="banks and gorge", hidden_from=["castle but Eagle tower"], noise="drowned", cause="Knee-deep between pools.", opens="low water", closes="Thigh-deep and fast after eight minutes of storm",
  attack="Not heard, not seen, no tracks.", defend="Water carriers.", answer="Cold and slow, slippery stones, ends at the falls unless you know the tunnel."),
 dict(id="dripping-stair", name="Dripping Stair", kind="hidden", side="east", links=["falls", 21], width=1.2, points=held([[84, -38, "shallow"], [85, -41], [85.5, -44], [86.2, -47], [85, -50], [84.5, -52.3], [86, -55], [86.3, -57.5], [85, -60], [83.2, -62], [83.6, -64.2], [85, -66.2], [86.2, -68.8, "slab"]]) + wild("Dripping_Stair", "slab", "broken") + held([[99.4, -67.6, "broken"], [100.2, -67.0]]), users="file one", cover="rock overhead", hidden_from=["all"], noise="echo, water outside", cause="An older, higher course of the stream, left dry when the gorge deepened.", places=["Wallfoot Force", "Behind the water", "Dripping Stair"],
  opens="low water", closes="The fall closes the way in when in flood; one person can block it", attack="From the stream to the crag path without a stone from above.", defend="Same, to the rear of a gully attack.", answer="Black dark, one at a time, wet stone."),
 dict(id="crag-path", name="Crag path", kind="flank", side="east", links=[8, 21], width=1.4, points=track("crags", "broken"), users="file one", cover="trees and rock", hidden_from=["south"], noise="stones", cause="Way to an eagle's nest and a watch rock.", opens="always", closes="Held at the hairpins",
  attack="Archers at Fowler's Hide shoot down on the gully path; the terrace is out of reach but in full view.", defend="Watch over the whole gorge.", answer="80 m from the wall: long shots, slow supply. Bows at Fowler's Hide reach the gully path, not the terrace."),
 dict(id="crag-stream-path", name="Crag to stream", kind="link", side="east", links=[21, 9], width=1.4, points=track("cragstream", "broken"), users="file one", cover="trees and rock", hidden_from=["south"], noise="stones", cause="Down to water from the watch rock.", opens="always", closes="Held at the stones over the stream",
  attack="Round the gully without entering it.", defend="Same.", answer="Slow."),
 dict(id="east-bank", name="East bank", kind="flank", side="east", links=[4, "rowan-foot", 8], width=5, points=[[110, 52, -4.0, "turf"], [113, 30, -3.4, "soil"], [111, 8, -3.4, "forest"]] + held([[102, -10, "gravel"], [92, -18], [85, -31, "broken"]]), users="company file one", cover="alder and bank", hidden_from=["south", "mill tower"], noise="soft", cause="Flood shelf on the outside of the farm's land.",
  opens="Ford or stones passable", closes="Flood cuts it off", attack="Round the mill without fighting for it.", defend="Strike the mill from behind.", answer="Two crossings, both easy to watch."),
 dict(id="slip-way", name="The Slip", kind="flank", side="east", links=["farm-ford", "quarry", "east-bank"], width=2, points=[[78, 88, -5, "gravel"], [90, 84, -3.6, "boulders"], [106, 78, 0, "brush"], [109, 69, 5], [114.5, 66.5, 5, "broken"], [121, 64, 5], [121, 58, 4, "forest"], [119, 46, 0, "rubble"], [110, 42, -3, "soil"], [112, 34, -4.0, "soil"]], users="file one", cover="humps, birches, hazel", hidden_from=["castle", "mill"], noise="stones", cause="Till and rock slid off the undercut side in one wet spring.", places=["Fallen Bridge", "The Slip", "Slip Birches", "Hazel Coppice", "Castle Quarry"], opens="Fallen Bridge planked, or low water", closes="Moves again after a storm",
  attack="Reaches quarry and east bank without passing the farm.", defend="Raids on the stone-carts.", answer="Loose, wet, slow."),
 dict(id="rooks-well", name="Lockstone Slot and Rooks' Well", kind="hidden", side="east", links=["east-bank", "high-shelf", 21], width=1.1, points=[[111, 2, -3.2, "coarseScree"]] + wild("Lockstone_Slot", "slab") + wild("Rooks_Well_climb", "boulders", "cliff") + track("over-east-down", "turf", keep=lambda q: q[0] < 147), users="one", cover="slot 20 m deep", hidden_from=["castle", "mill"], noise="echo", cause="Meltwater cut one joint; a cavern roof fell in behind it.", places=["Rattle Scree", "Lockstone Slot", "Rooks' Well"], opens="always", closes="Three wedged stones levered down",
  attack="Forty hide in the well; a climber gets out at the top and reaches the crags from above.", defend="Same.", answer="A trap with one door for anyone in armour."),
 dict(id="old-tower-strip", name="Round the Old tower", kind="link", side="north", links=["ravine-floor", 10], width=1.5, points=held([[-46, -104, "rubble"], [-42, -107], [-36, -102, "turf"], [-15, -102], [-2, -97], [8, -101]]), users="file one",
  cover="none", hidden_from=["south"], noise="rubble", cause="The builders left a shelf between the ditch they quarried and the wall they set back from it.", opens="always", closes="Stones and fire from the Old tower; not to be tried in a storm",
  attack="Goes round the head of the ditch when the bridge planks are up, one behind the other.", defend="Sappers and wounded move along the wall's foot.", answer="First 14 m are loose rubble under two towers, 6 to 8 m below the wall walk."),
 dict(id="block-fan", name="Fallen blocks", kind="link", side="west", links=["ravine-floor", 7], width=1.2, points=[[-60, -93, 10.5, "boulders"], [-52, -80, 18.4, "turf"]], users="one file",
  cover="the blocks themselves", hidden_from=["south", "ravine crossing"], noise="stones", cause="One bay of the ravine's side let go and left a pile of blocks.", opens="dry weather", closes="Slippery and moving in a storm",
  attack="A second way out of the ravine, away from the crossing that twelve can hold.", defend="A sally climbs down here behind whoever is in the ravine.", answer="Hands needed at two steps; Ravine tower and Old tower look at its top."),
 dict(id="beacon-path", name="Beacon path", kind="flank", side="far east", links=["east-bank", "signal-hearth"], width=0.8, points=held([[114, 64, "brush"], [120, 62.5]]) + track("beacon-path", "brush")[1:], users="one file",
  cover="birch and hazel, then none", hidden_from=["castle until the last 20 m"], noise="soft", cause="Whoever keeps the hearth carries wood up here.", places=["Signal Hearth"], opens="always", closes="Held at the top by three",
  attack="Whoever holds the hearth can call the relief, or lie to it.", defend="The keep and the south valley both see its fire.", answer="Six minutes up, and everybody sees who won."),
 dict(id="water-path", name="Water gate path", kind="link", side="east", links=[8, 13], width=2.0, points=track("water", "stairs", back=True), users="file one", cover="cliff", hidden_from=["south"], noise="soft", cause="Rock-cut steps to fetch water.", opens="Water gate forced or opened", closes="Steps blocked",
  attack="Smallest gate, straight into the East ward.", defend="Water and sallies.", answer="Steps under Eagle tower."),
 dict(id="brook-wood", name="Alder Bottom", kind="flank", side="south", links=["ravine-mouth", 5, "bridge"], width=4, points=[[-54, 18, 0.8, "turf"], [-58, 32, 0, "soil"], [-62, 48, 0], [-67, 57, 0], [-70, 65, -0.8, "forest"]] + held([[-73.2, 74, "bog"], [-73.4, 81]]) + [[-68, 91, -2], [-60, 101, -3, "forest"], [-50, 106, -3.2], [-40, 115, -3.8, "brush"], [-30, 119.5, -4], [-18, 122, -5]] + held([[-12, 127.8, "gravel"], [-8, 128], [-3, 128]]), users="company file one", cover="alder, willow, reeds", hidden_from=["camp", "south field"], noise="twigs, wet ground", cause="The beck slows on the old lake floor and wanders; too wet to plough.", places=["Cold Mouth", "The Holloway", "Beckside Alders", "Alder Bottom", "Moss Reeds", "Bridge Willows"], opens="always", closes="Flooded in long rain",
  attack="Hides those who wait for a sally.", defend="A sally from the Shepherd's door reaches engines, stores and the bridge from behind.", answer="Way back is longer than the way out."),
 dict(id="stream-bank", name="Lower river bank", kind="flank", side="south", links=[4, "farm-ford", "bridge"], width=3, points=[[96, 32, -3.4, "turf"], [95, 52, -4.0, "gravel"], [86, 70, -4.6], [70, 86, -5.0, "turf"], [54, 104, -5.2, "gravel"], [34, 126, -5.6], [14, 131, -4.4, "turf"], [2, 128, -6.0, "gravel"]], users="company file one horse", cover="bank 1.5 to 2.5 m, Thorn Island", hidden_from=["camp", "south field"], noise="gravel, water", cause="Gravel bars on the inside of the bends.", places=["Farm Ford", "Pushed Bend", "Thorn Island", "Fallen Bridge"], opens="low water", closes="Bars drown in flood",
  attack="Brings wood and stores to the mill side unseen from the wall.", defend="A sally from the Water gate reaches the camp from the east.", answer="A watch at the ford ends it."),
 dict(id="moraine", name="The Old Dam", kind="lookout", side="south", links=["crown-road", "far-west-foot"], width=3, points=[[-58, 166, 6, "brush"], [-40, 170, 5, "turf"], [-24, 176, 4.5], [-12, 176, 4], [-6, 186, -3.4, "road"]], users="company file one", cover="brow", hidden_from=["castle behind it"], noise="soft", cause="The ice stood here last and heaped this up; it dammed the lake that made the flat field.", places=["The Old Dam", "Kettle Pond", "Moraine Gate"], opens="always", closes="nothing",
  attack="An army comes up the road unseen behind it; camp and captain are safe from the castle's engines.", defend="Taking it blinds the camp.", answer="Far from everything else."),
 dict(id="over-west", name="Over the mountain, west", kind="long", side="far west", links=["channel-south", "beck-head", "col", "bothy", "hollow"], width=0.8, points=track("over-west-up", "turf") + held([[-197, -20, "fineScree"], [-196, -31], [-201, -44, "slab"], [-203, -51], [-201, -68, "turf"], [-203, -72], [-201, -75], [-203, -81]]) + track("over-west-down", "broken") + track("over-west-low", "brush")[1:-1] + held([[-98.0, -172.6, "turf"], [-93.5, -171.9], [-89.7, -171.9], [-86.5, -172.0], [-83.6, -171.6], [-81.3, -170.7], [-71, -161, "broken"], [-68, -164], [-66, -170, "turf"], [-63, -167], [-58, -171], [-57, -164, "brush"], [-55, -165], [-51, -160], [-53, -155, "turf"]]), users="one file", cover="the mountain", hidden_from=["castle", "camp"], noise="soft", cause="High corrie, col and pasture above the trough.", places=["Last Larches", "The Sentinel", "Clansmen's Bothy", "Hollow of the Pass"], opens="always", closes="Cloud on the col",
  attack="A few come out behind the pass in half an hour.", defend="A messenger gets away.", answer="An hour of night gone for two dozen feet."),
 dict(id="over-east", name="Over the mountain, east", kind="long", going="hard ground, on foot only", most_step=1.0, side="far east", links=[9, "stream-head", "tarn", "hanging-valley", "high-shelf"], width=0.8, points=held([[82, -92, "soil"], [89, -99, "slab"], [100, -125, "boulders"]]) + track("lantern-stair", "broken")[:-1] + held([[177, -190, "fineScree"], [177, -196], [181, -194], [186, -190.5], [191, -186], [196, -180], [199, -176], [201, -170, "turf"], [201, -158], [200, -151], [198, -128], [198, -113, "brush"], [195, -111], [196, -107], [195, -95, "turf"], [197, -90], [194, -83], [195, -75], [188, -65], [190, -57, "coarseScree"], [188, -49]]) + track("over-east-down", "broken"), users="one file", cover="the mountain", hidden_from=["castle", "camp"], noise="stones", cause="Tarn basin of the stream and the hanging valley the side ice left.", places=["The Kettles", "The Long Stair", "Lantern Force", "Cold Eye", "Hanging Valley", "Thread Fall"], opens="always", closes="Cloud; stream in flood",
  attack="Joins the crags from above, or climbs down Rooks' Well behind the mill.", defend="Same.", answer="Time."),
 dict(id="west-ramp", name="West ramp", kind="inside", side="terrace", links=[11, 14], width=5.0, points=[[-27.2, -19.51, 11.2, "paving"], [-24.61, -23.18, 12.23], [-23.59, -28.03, 13.6], [-24.28, -30.94, 14.43], [-27.52, -38.25, 16.81], [-27.9, -40.21, 17.4], [-28.0, -43.2, 17.4], [-29, -50, 17.6]], users="company file one troll horse", cover="none", hidden_from=[], noise="loud", cause="Goods for the upper stores, unloaded in the court at (0,-22) and hauled up on sledges or carried.", opens="Taken", closes="Barricade", attack="Widest way up to the west terrace.", defend="Curves, so the terrace wall sees its side as well as its head.", answer="Two loaded wagons."),
 dict(id="east-ramp", name="East ramp", kind="inside", side="terrace", links=[13, 15], width=5.0, points=[[27.9, -15.41, 10.15, "paving"], [28.04, -39.9, 16.9], [28.0, -43.4, 17.0], [29, -50, 17.0]], users="company file one troll horse", cover="none", hidden_from=[], noise="loud", cause="Grain for the upper granary, unloaded in the court at (0,-22) and carried up.", opens="Taken", closes="Barricade", attack="Widest way up to the east terrace; a side stair on its east flank joins half way.", defend="Straight: bolts run its whole length.", answer="Two loaded wagons."),
 dict(id="west-walk", name="West wall walk", kind="inside", side="terrace", links=[11, "ravine-tower", 14], width=1.6, points=[[-51.7, -20, 14.6, "paving"], [-51.2, -30, 15.6], [-54.4, -44, 17.5, "stairs"], [-53.2, -58, 20.2, "paving"], [-49.4, -72, 20.2, "stairs"], [-44, -70, 12.6, "paving"]], users="file one", cover="parapet", hidden_from=[], noise="soft", cause="The guard's round.", opens="Ravine tower doors", closes="Tower doors barred", attack="Won ladders on the lower wall lead to the terrace through the tower.", defend="Men move without crossing the ward.", answer="Two doors and a turning stair, two abreast at best."),
 dict(id="east-walk", name="East wall walk", kind="inside", side="terrace", links=[13, "eagle-tower", 15], width=1.6, points=[[48.7, -17, 13.4, "paving"], [51, -32, 14.8], [56, -52, 18.6, "stairs"], [56.2, -62, 19.2, "paving"], [50.3, -74, 19.8, "stairs"], [44, -72, 12.0, "paving"]], users="file one", cover="parapet", hidden_from=[], noise="soft", cause="The guard's round.", opens="Eagle tower doors", closes="Tower doors barred", attack="As the west walk.", defend="As the west walk.", answer="Tower doors."),
 dict(id="keep-door", name="Keep door", kind="inside", side="keep", links=[18, 17], width=3.0, points=[[0, -46.5, 12.4, "paving"], [0, -51, 12.6, "stairs"], [0, -57.7, 17.0, "paving"], [0, -66, 17.0]], users="company file one", cover="none", hidden_from=[], noise="loud", cause="Main door.", opens="Broken", closes="Bars", attack="Short and deadly.", defend="Four towers on it.", answer="Ram must climb steps."),
 dict(id="keep-stair", name="Keep stair", kind="inside", side="keep", links=[16, 17], width=1.4, points=[[-9.2, -90, 16.4, "paving"], [-9.2, -84.6, 17.0, "stairs"], [-9.2, -78, 17.0, "paving"]], users="file one", cover="wall", hidden_from=["south"], noise="soft", cause="Kitchen stair to the north ward.", opens="Forced or betrayed", closes="Bars", attack="From the Pass gate, two rooms from the hall.", defend="Way out for the household.", answer="One at a time."),
 dict(id="second-tower-walk", name="Second tower walk", kind="inside", side="keep", links=[14, "second-tower", 17], width=1.0, points=[[-25, -84, 14.6, "stairs"], [-20, -87, 20.5, "stairs"], [-19.4, -84.8, 22, "stairs"], [-16, -80, 17, "paving"]], users="file one", cover="none", hidden_from=[], noise="soft", cause="Timber stair for the lord's watch, meant to be thrown down.", opens="always", closes="Timber stair burnt or dropped", attack="Third way into the keep if taken before it falls.", defend="Last men off the terrace use it.", answer="An axe."),
]

LOOKOUTS = [
 ["ridge-south", "South knob of the West ridge", -127, -20, 40, "field, camp, bridge, west wall"], ["ridge-north", "Ridge shelter", -126, -114, 46.2, "pass, high pasture, north ward"], ["watch-rock", "Crag Cairn", 124, -60, 36, "gorge, east terrace, mill"], ["knoll", "Lookout Knoll", 38, 108, 3, "field, south front"],
 ["old-dam", "The Old Dam", -12, 176, 4, "field, camp, road both ways"], ["hide", "Fowler's Hide", 118, -70, 28, "whole gorge"], ["col", "High col", -209, -70, 104, "both valleys; the whole battle small below"], ["shelf", "End of the high shelf", 155, -38, 53, "castle from above"], ["hearth", "Signal Hearth", 177.0, 75.8, 36.8, "Great tower, bridge, Old Dam, the whole field"], ["great-tower", "Great tower", 12.6, -76, 49.8, "everything but dead ground"],
]
HIDES = [
 ["till-lee", "Below the West road", -55, 40, 120, "company", ["west road", "camp"]], ["high-bank", "Under the High Bank", 76, 77, 150, "company", ["south"]], ["barn-yard", "Barn and farmyard", 78, 42, 80, "company", ["south"]], ["channel", "Ice-edge channel", -149, -36, 80, "company", ["towers", "west shoulder"]], ["rib-hollow", "Behind the rib", -101, -64, 90, "company", ["west"]],
 ["winter-hall", "Winter Hall", -76, -62, 60, "forty", ["all"]], ["hollow-pass", "Hollow of the Pass", -100, -166, 260, "company", ["pass road", "towers"]], ["broken-wood", "Broken Wood", 56, -172, 90, "half a company", ["north", "toll house"]], ["behind-water", "Behind the water", 85, -69, 10, "ten", ["all"]], ["undercut", "The Long Undercut", 87, -45, 24, "twenty", ["east wall"]],
 ["rooks-well", "Rooks' Well", 136, -14, 60, "forty", ["all"]], ["alder", "Beckside Alders", -70, 74, 100, "company", ["south", "camp"]], ["old-dam-lee", "South of the Old Dam", -20, 196, 900, "an army", ["towers", "ridge"]], ["swallow", "The Swallow", -65.6, -111.4, 16, "a dozen", ["north"]], ["slip", "Humps of the Slip", 112, 74, 80, "half a company", ["towers", "farm"]],
]
CHOKES = [
 ["cabin-lip", "Rock lip in Cabin wood", -101, -19, 2.5, 8, "cabin-wood"], ["ravine-cross", "Ravine crossing", -62, -39, 1.8, 12, "postern-path"], ["track-bend", "Bend of the sheep track", -79.3, -15.5, 2.5, 12, "sheep-track"], ["old-tower-gap", "Between ditch head and Old tower", -53.5, -110.6, 4.5, 25, "sheep-track"], ["rubble-strip", "Rubble round the Old tower", -41, -103.5, 1.5, 6, "old-tower-strip"], ["ditch-bridge", "Ditch bridge", 8, -109.5, 3.5, 15, "pass-road"], ["wind-notch", "Wind Notch", -127, -48, 1.4, 3, "notch"],
 ["ridge-teeth", "Ridge Teeth", -131, -72, 1.0, 3, "ridge-path"], ["gully-narrows", "Under wall 4", 76, -62, 2.2, 8, "gully-path"], ["behind-water", "Behind the water", 85, -69, 1.2, 1, "dripping-stair"], ["crag-hairpins", "Crag hairpins", 101, -62, 1.4, 5, "crag-path"], ["moraine-gate", "Gap for road and river", 10, 180, 26, 150, "crown-road"],
 ["pinch-mouth", "Mouth of the Pinch", -40, -185, 1.4, 4, "burn-side"], ["beck-arch", "Beck Arch", -66, 78, 2.2, 8, "mine-way"], ["west-ramp-head", "Head of the West ramp", -28, -43.2, 5.0, 25, "west-ramp"], ["east-ramp-head", "Head of the East ramp", 28, -43.4, 5.0, 25, "east-ramp"],
 ["crown-gate", "Crown gate", 0, -1.3, 7.0, 40, "crown-road"], ["west-gate", "West gate", -30, 0.95, 2.4, 6, "west-road"], ["east-gate", "East gate (large leaf 3.2 m, everyday leaf 1.6 m)", 30, 0.3, 3.2, 8, "east-road"], ["east-leaf", "East gate, everyday leaf only", 30, 0.3, 1.6, 4, "east-road"],
 ["west-track", "West track, bench on the slope", -48, 38, 1.9, 10, "west-road"], ["east-track", "East track, bench on the slope", 33, 15, 2.7, 12, "east-road"], ["unloading", "Unloading court behind the Crown gate", 0, -22, 10.0, 40, "crown-road"], ["ward-street-west", "Street between guard lodge and old hall", -13, -16, 5.0, 20, "crown-road"], ["ward-street-east", "Street between arrow store and dyer", 13, -15, 6.5, 25, "crown-road"],
]
CROSSINGS = [
 ["south-bridge", "Stone bridge", 0, 131, 4.5, "army, engines", "Broken by engines or picks in about 10 minutes; then the shallows beside it"], ["farm-ford", "Farm Ford", 98, 53, 5, "company, horses, carts, engines", "0.35 m deep; 0.6 m and fast after eight minutes of storm"], ["weir", "Mill Weir", 102, 1, 0.8, "one at a time", "Slippery; broken, it empties the pool"],
 ["stones-low", "Shepherd's Stones", 85, -29, 0.6, "one at a time", "Awash in flood"], ["stones-high", "Upper stones", 86, -88, 0.6, "one at a time", "Awash in flood"], ["kettles", "The Kettles", 92, -106, 0.7, "one at a time", "Dry except in flood"], ["wedged-stone", "Wedged Stone", 84, -55, 0.6, "one bold person", "Never; 5 m over the water"], ["fallen-bridge", "Fallen Bridge", 80, 88, 1.2, "file", "Closed until planked: 12 minutes for twenty people with timber at hand"],
 ["ditch-bridge", "Ditch bridge", 8, -109.5, 3.5, "army, carts", "Middle planks lift out in 2 minutes"], ["ravine-steps", "Ravine crossing", -62, -39, 1.8, "file", "Path cut away in 15 minutes"], ["beck-arch", "Beck Arch", -66, 78, 2.2, "company, horses", "Broken in 10 minutes"],
]
TARGETS = [
 ["South wall and gates", ["crown-road", "west-road", "east-road", "till-bank", "terrace-edge", "sunk-lane"]], ["West wall and Shepherd's door", ["sheep-track", "cabin-wood", "ravine-floor", "postern-path", "block-fan"]], ["North wall and Pass gate", ["sheep-track", "gully-path", "pass-road", "ditch-floor", "scree-traverse", "white-lane", "old-tower-strip"]],
 ["East wall and Water gate", ["gully-path", "stream-bed", "crag-stream-path", "east-bank"]], ["West shoulder", ["sheep-track", "cabin-wood", "squint", "shoulder-path", "winter-hall"]], ["High pasture", ["sheep-track", "rib-side", "scree-path", "burn-side", "notch"]], ["Pass road", ["pass-road", "sheep-track", "gully-path", "scree-traverse", "burn-side", "white-lane"]],
 ["West ridge", ["ridge-path", "shoulder-path", "notch", "mine-way"]], ["East crags", ["crag-path", "crag-stream-path", "dripping-stair", "rooks-well"]], ["Mill and farm", ["mill-road", "terrace-edge", "east-bank", "slip-way", "stream-bank", "gully-path"]], ["Attackers' camp and bridge", ["crown-road", "brook-wood", "stream-bank", "moraine"]],
 ["Terrace", ["west-ramp", "east-ramp", "west-walk", "east-walk"]], ["Keep", ["keep-door", "keep-stair", "second-tower-walk", "secret-tunnel"]], ["Upper stream", ["gully-path", "crag-stream-path", "white-lane", "ditch-floor", "over-east"]],
]
LOOPS = [
 ["West loop", ["sheep-track", "ridge-path", "shoulder-path"]], ["Pasture loop", ["sheep-track", "rib-side", "scree-path", "shoulder-path", "ridge-path"]], ["Hidden west loop", ["cleave", "ice-channel", "notch", "shoulder-path", "cabin-wood"]], ["North loop", ["burn-side", "pass-road", "scree-traverse"]],
 ["Crag loop", ["crag-path", "crag-stream-path", "gully-path"]], ["Water loop", ["stream-bed", "dripping-stair", "crag-stream-path", "gully-path"]], ["Sally loop", ["postern-path", "ravine-floor", "brook-wood", "crown-road"]], ["Castle's outside", ["ravine-floor", "ditch-floor", "gully-path", "terrace-edge", "till-bank"]],
 ["Great round", ["cleave", "over-west", "burn-side", "white-lane", "over-east", "rooks-well", "east-bank", "stream-bank"]], ["Cave loop", ["winter-hall", "ravine-floor", "postern-path"]], ["Wood loop", ["mine-way", "ridge-path", "sheep-track"]],
]

BODIES = {
 "one": dict(width=0.7, height=1.9, note="one person"), "file": dict(width=0.8, height=1.9, note="one behind the other"), "company": dict(width=2.4, height=1.9, note="three abreast"), "army": dict(width=4.5, height=1.9, note="six abreast and more"),
 "horse": dict(width=1.0, height=2.3, note="led by hand; a rider needs 2.7 m of height"), "cart": dict(width=1.8, height=2.4, note="mill cart"), "troll": dict(width=2.6, height=3.6, note="stooped; 4.0 to 4.6 m standing"),
 "engine": dict(width=3.4, height=4.4, note="ram, tower base, stone thrower"), "warden": dict(width=7.0, height=12.6, note="never through a gate: works from outside or through a breach at least 7 m wide"),
}
BARS = {0: ("ward", 12, "Loose beams. Stone and earth stacked behind it shut it for good in minutes. The filling round it is weaker than the wall: a troll tears it out to 6.0 x 3.8 m."), 1: ("ward", 60, "Grille from the winding room above, then leaves with beams."),
 2: ("ward", 16, "Beams. The 1.6 m leaf opens alone."), 3: ("ward", 6, "One bar."), 4: ("ward", 40, "Grille from the winding room above, then leaves with beams."), 5: ("ward", 8, "Beam."), 6: ("terrace", 30, "Leaves with beams on the terrace side; the timber head can be torn out."), 7: ("terrace", 30, "Leaves with beams on the terrace side; the timber head can be torn out."),
 8: ("keep", 20, "Bars on the keep side, against the terrace. A troll must break it."), 9: ("keep", 4, "One bar on the keep side.")}
RAISED = {6: 4.0, 7: 4.0}
CLOSED = {0: ["cart"], 8: ["troll", "cart", "horse"]}
THROUGH = {"crown-road": 1, "west-road": 0, "east-road": 2, "pass-road": 4, "postern-path": 3, "water-path": 5, "west-ramp": 6, "east-ramp": 7, "keep-door": 8, "keep-stair": 9}
DOORS = [dict(id="store-door", name="Old store under the keep", at=[-14.9, 18.0, -76.2], width=0.85, height=1.9, bar="cellar", holders=6, note="Barred against whoever comes up the secret way.", bodies=["one", "file"]),
 dict(id="trapdoor", name="Trapdoor of the secret way", at=[-15.87, 18.0, -79.64], width=0.8, height=0.8, bar="none", holders=6, note="Opens upwards; barrels on it hold it down.", bodies=["one", "file"])]

def doors():
    out = []
    for k, g in plan.GATES.items():
        k = int(k); side, men, note = BARS[k]; high = max(g["height"], RAISED.get(k, 0)); fit = [b for b, q in BODIES.items() if q["width"] <= g["width"] and q["height"] <= high and b not in CLOSED.get(k, [])]
        out.append(dict(id=k, name=g["name"], at=[g["at"][0], g["sill"], g["at"][1]], width=g["width"], height=high, bar=side, holders=men, note=note, bodies=fit))
    return out + DOORS

CLEARING = {"crown-road": 8, "west-road": 12, "east-road": 12, "sheep-track": 6, "sunk-lane": 4, "squint": 10, "secret-tunnel": 12, "sally-tunnel": 5, "trial-drift": 10, "postern-path": 10, "winter-hall": 8, "gully-path": 8, "rooks-well": 12, "water-path": 6, "pass-road": 4, "west-ramp": 5, "east-ramp": 5}

INSIDE = {"west-walk", "east-walk", "keep-door", "keep-stair", "second-tower-walk"}
RAV = [q[:3] for q in plan.RAVINE]; DIT = [q[:3] for q in plan.DITCH]

def data():
    ways = []
    for w in WAYS:
        if w["id"] in DROPPED: continue
        if w["id"] in FIT: w = {**w, "points": FIT[w["id"]]}
        if w["id"] in MEASURED: w = {**w, "points": MEASURED[w["id"]]}
        s, pts = None, []
        w = {**w, "points": [q for i, q in enumerate(w["points"]) if i + 1 == len(w["points"]) or math.dist(q[:2], w["points"][i + 1][:2]) > 0.05]}
        for p in w["points"]:
            s = p[3] if len(p) > 3 else s; pts.append([p[0], p[1], round(p[2] + (plan.LIFT if w["id"] in INSIDE else 0), 2), s])
        for i, q in enumerate(pts):
            if FIT: break
            if w["id"] == "ravine-floor": q[2] = min(RAV, key=lambda r: (r[0] - q[0]) ** 2 + (r[1] - q[1]) ** 2)[2]
            if w["id"] == "ditch-floor": q[2] = min(DIT, key=lambda r: (r[0] - q[0]) ** 2 + (r[1] - q[1]) ** 2)[2]
        gate = THROUGH.get(w["id"])
        if gate is not None:
            fit = next(q for q in doors() if q["id"] == gate)["bodies"]
            assert set(w["users"].split()) <= set(fit), (w["id"], w["users"], fit)
        clear = [CLEAR.get((q[0], q[1])) for q in w["points"]]
        ways.append({**w, "users": w["users"].split(), "points": pts, **({"clear": clear} if any(clear) else {}), **({} if gate is None else {"through": gate}), **({"clearing": CLEARING[w["id"]]} if w["id"] in CLEARING else {})})
    return dict(note="x east, z south, metres. y in points is read from the ground by Tools/Form/refit.py, except inside the castle, on bridges and under rock", ways=ways, bodies=BODIES, doors=doors(),
        lookouts=[dict(zip(["id", "name", "x", "z", "y", "sees"], [*q[:4], FIT.get("lookouts", {}).get(q[0], q[4]), q[5]])) for q in LOOKOUTS], hides=[dict(zip(["id", "name", "x", "z", "area", "holds", "hidden_from"], q)) for q in HIDES],
        chokes=[dict(zip(["id", "name", "x", "z", "width", "holders", "on"], q)) for q in CHOKES if q[6] not in DROPPED], crossings=[dict(zip(["id", "name", "x", "z", "width", "users", "changes"], q)) for q in CROSSINGS],
        targets=[dict(name=a, ways=[i for i in b if i not in DROPPED]) for a, b in TARGETS], loops=[dict(name=a, ways=[i for i in b if i not in DROPPED]) for a, b in LOOPS])

if __name__ == "__main__":
    d = data(); ids = {w["id"] for w in d["ways"]}
    for t in d["targets"] + d["loops"]:
        for i in t["ways"]: assert i in ids, i
    json.dump(d, open(sys.argv[1], "w"), indent=1)
    for w in d["ways"]:
        p = w["points"]; L = [math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(p, p[1:])]; g = [(b[2] - a[2]) / l for a, b, l in zip(p, p[1:], L)]
        print("%-18s %4.0f m  climb %4.0f  steepest leg %4.0f%% at (%.0f,%.0f)" % (w["id"], sum(L), sum(max(0, b[2] - a[2]) for a, b in zip(p, p[1:])), max(map(abs, g)) * 100, *p[max(range(len(g)), key=lambda i: abs(g[i]))][:2]))
