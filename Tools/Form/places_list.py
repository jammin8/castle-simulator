import json, math, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); FORM = os.path.join(HERE, "../../Build/Form")
P = []

def put(id, name, kind, owner, x, z, radius, size, made, reason, use, level=None, turn=0.0):
    P.append(dict(id=id, name=name, kind=kind, owner=owner, at=[x, z], level=level, radius=radius, size=list(size), turn=turn, made=made, reason=reason, use=use))

W, R, G, T, F, O = "wild", "rock", "geology", "terrain", "forest", "outworks"

put("wp-tarn", "Cold Eye", "tarn", W, 176, -214, 13, (26, 15, 2.5), "ice", "Ice dug a bowl behind a rock lip; it still holds the water that feeds the river.", "Water for a column on the heights; the lip is a lookout over the pass.", 88.5)
put("wp-lantern", "Lantern Force", "waterfall", W, 128, -158, 7, (4, 9, 13), "water", "A thick hard bed crosses the stream; the soft bed under it wears back faster, so the lip hangs over.", "Ledge behind the water hides eight scouts; its noise covers men passing below.", 34)
put("wp-stair", "The Long Stair", "cascade", W, 117, -146, 12, (5, 26, 13), "water", "Steep stream over jointed beds: each joint block makes one step and one basin.", "Boulder steps can be climbed one at a time beside the water; slow, wet, unseen from the castle.", 25)
put("wp-kettles", "The Kettles", "potholes", W, 92, -106, 5, (4, 11, 1.8), "water", "Stones spinning in floods drilled round holes into the hard bar.", "Only dry-shod crossing above the gorge: men can step between the holes in single file.", 8.4)
put("wp-headbar", "Upper stones", "gravel bar", W, 86.5, -88, 5, (4, 12, 0.6), "water", "The stream slackens where the ditch joins and drops its load.", "Firm landing for the stepping stones; a small party can gather out of sight.", 5.4)
put("wp-force", "Wallfoot Force", "waterfall", W, 84.6, -67, 6, (4, 7, 4.2), "water", "Hard bed of the castle bar; the river has cut back through it from the south and is still cutting.", "Roars under the unclimbable wall, so nobody on it hears men in the gorge.", 1.6)
put("wp-behind", "Behind the water", "alcove", W, 84.8, -69, 3, (4.5, 2.6, 2.3), "water", "Spray and frost eat the soft bed under the lip.", "Room for ten men who cannot be seen or heard; way into the Dripping Stair.", -1.0)
put("wp-dripstair", "Dripping Stair", "cave", W, 95, -65, 10, (2.0, 34, 2.4), "water", "An older, higher course of the stream, left dry when the gorge deepened.", "Leads from behind the fall up to the crag path in single file: a sheltered way to the East crags, easy to block with stones.", 6)
put("wp-gorge", "The Narrows", "gorge", W, 84.4, -50, 14, (6, 32, 9), "water", "River cut down through the rock bar along two joint directions.", "Dead ground below walls 4 and 5; bad footing, no shield line, stones from above kill.", -2.4)
put("wp-undercut", "The Long Undercut", "undercut", W, 87.4, -45, 4, (2.2, 11, 2.4), "water", "The river leans on its outer bank and has cut under it.", "Shelter from anything dropped from the wall; twenty men can stand dry in it.", -2.6)
put("wp-chock", "Wedged Stone", "chockstone", W, 83.6, -55, 2, (3, 2.5, 2), "rock", "A block of the east cliff fell and jammed between the walls.", "Bridge for one light man, five metres over the water.", 3.5)
put("wp-lowerbar", "Gorge-mouth shingle", "gravel bar", W, 82.5, -27, 7, (5, 17, 0.9), "water", "Water leaving the gorge spreads and drops everything it carried.", "Where men form up after the gorge; the stepping stones start here.", -3.2)
put("wp-slumpbank", "Fresh Bank", "cut bank", W, 97.5, -9, 5, (2, 13, 2.6), "water", "Outer side of the first free bend; turf blocks slide in after every flood.", "Low wall for archers facing the gorge mouth.", -3)
put("wp-millpool", "Miller's Deep", "pool", W, 107, 27, 5, (6, 14, 1.4), "water", "Scour on the outside of the bend below the mill.", "Too deep for men in mail; closes the river between mill and ford.", -5.4)
put("wp-ford", "Farm Ford", "ford", W, 98, 53, 6, (9, 5, 0.35), "water", "Riffle between two pools, floored with fist-sized gravel; people have used it since before the mill.", "The one place carts and engines can cross to the east side.", -5.4)
put("wp-slipbend", "Pushed Bend", "river bend", W, 91, 66, 7, (6, 20, 1.2), "water", "The river had to go round the tongue of the landslip.", "Cut bank under the farm covers a crossing from below.", -5.7)
put("wp-island", "Thorn Island", "gravel island", W, 72, 95, 6, (6, 17, 1.0), "water", "A bar that floods stopped covering; thorns took hold.", "Hiding place for a few men in the middle of the river.", -5.2)
put("wp-terrace", "The High Bank", "river terrace", W, 72, 66, 18, (6, 58, 3.5), "water", "Edge of the older, higher valley floor, left when the river cut down.", "Natural breastwork south of the farm; hides men on the lower meadow from the castle.", -2)
put("wp-lowterrace", "Lower Step", "river terrace", W, 63, 84, 12, (4, 36, 1.2), "water", "A second, younger floor between the high bank and the river.", "Dry standing for a hidden reserve.", -4.6)
put("wp-meet", "Waters-meet", "confluence", W, 30, 142, 7, (12, 14, 1.6), "water", "Hollow Beck joins the river at a slack angle, with a bar in the corner between.", "Muddy corner: engines must stay on the road.", -7.2)
put("wp-deadwater", "Dead Water", "oxbow", W, 13, 232, 9, (4, 30, 1.0), "water", "Loop the river gave up when it broke through its own neck.", "Boggy crescent that splits a column leaving the road.", -7)
put("wp-gate", "Moraine Gate", "river cut", W, 25, 181, 8, (10, 20, 7), "water", "The river broke the end moraine and drained the old lake.", "Bluff over the road in: the first place to delay an army.", -8.2)
put("wp-beckfall", "Kestrel Spout", "waterfall", W, -131, 40.5, 6, (2.5, 5, 9.5), "water", "The beck drops off the edge of the high bench the ice left.", "Marks the only gap in the lower west cliff; a side chimney lets climbers pass it.", 26)
put("wp-cleave", "The Cleave", "slot canyon", W, -115, 48, 12, (1.6, 30, 9), "water", "The beck sawed down a single joint, too fast to widen it.", "One file, knee-deep, out of sight from castle and camp: a hidden way to the west heights.", 10)
put("wp-beckstair", "Side Chimney", "chimney", W, -128, 38, 2, (0.9, 1.4, 8), "rock", "Joint beside the fall, opened by frost.", "Links the Cleave to the high bench; hands needed, no shields.", 21)
put("wp-beckmarsh", "Alder Bottom", "wet flat", W, -66, 82, 10, (13, 26, 0.4), "water", "The beck slows on the old lake floor and wanders.", "Soft ground between camp and sheep track; hides men, slows all.", -2)
put("wp-bog", "Cotton Moss", "bog", W, -47, 82, 11, (19, 25, 0.8), "water", "Last hollow of the lake, filled with peat; the ravine spring feeds it.", "Swallows engines and stops horses; a plank or hurdle path would be worth having.", -0.6)
put("wp-rill", "Ravine Rill", "stream", W, -57, 34, 5, (0.8, 52, 0.4), "water", "Water lost under the shoulder comes out at the ravine mouth and runs to the bog.", "Drinking water close to the west gate; both sides will want it.", 0.8)
put("wp-ravinespring", "Cold Mouth", "spring", W, -57, 7, 3, (2.4, 3, 1.0), "water", "Shaly bed under the limestone forces the water out here.", "Nearest clean water to the field.", 1.3)
put("wp-swallet", "The Swallow", "sinkhole", W, -65.6, -111.4, 5, (8, 6, 4), "water", "Pasture water meets a crack and goes underground; that is why the ravine is dry.", "Cover for a dozen men at the foot of the spur, thirty metres from the old tower.", 16)
put("wp-winterhall", "Winter Hall", "cave", W, -76, -62, 9, (15, 9, 5.5), "water", "Old water passage; the roof fell until it formed a stable arch.", "Forty men can wait here warm and unseen between pasture and ravine.", 9.6)
put("wp-hallmouth", "Lower Mouth", "cave mouth", W, -67, -64, 2.5, (2.2, 2.4, 2.1), "water", "The ravine cut into the cave from the side.", "Way out to the foot of wall 2, two abreast at most.", 8.6)
put("wp-hallfall", "Upper Mouth", "cave mouth", W, -88, -55, 4, (4, 5, 2.4), "rock", "Roof fall opened the back of the cave to the pasture; blocks make a ramp.", "Entry from the West shoulder; a few defenders with stones can shut it.", 18)
put("wp-squint", "The Squint", "slot canyon", W, -97, -7, 16, (1.3, 32, 5), "rock", "A slab of the shoulder crept downhill and left a gap along the joint behind it.", "Hidden file beside the sheep track, up to the back of the watch hut.", 13)
put("wp-lockstone", "Lockstone Slot", "slot canyon", W, 121, -8, 11, (1.5, 24, 20), "water", "Meltwater from the high east side cut one joint to the valley floor.", "Dark entry from the river to the Rooks' Well; three stones wedged in it can be levered down.", 0)
put("wp-rookwell", "Rooks' Well", "fallen cavern", W, 136, -14, 9, (15, 13, 22), "water", "Roof of a cavern fell in and left a round shaft open to the sky.", "Forty men can hide within a minute of the mill; no other way out for anyone in armour.", 4)
put("wp-eave", "The Long Eave", "rock shelter", W, 114, 22, 6, (4, 15, 3.4), "rock", "Soft bed at the cliff foot weathered back under a hard one.", "Dry quarters for thirty; looks straight at the mill.", -2)
put("wp-eastspring", "Mossy Spout", "spring", W, 113, 34, 2, (1.5, 2, 0.8), "water", "Water from the joints above runs out over the shaly bed.", "Quarrymen's water; keeps the ford track muddy.", -2)
put("wp-slip", "The Slip", "landslip", W, 119, 74, 24, (32, 46, 17), "rock", "Till and rock slid off the undercut east side in one wet spring.", "Humps and hollows give cover right down to the river; loose footing.", 8)
put("wp-scar", "Slip Scar", "landslip scar", W, 135, 74, 13, (30, 6, 12), "rock", "Bare back wall where the ground tore away.", "Cannot be climbed when wet; stones still fall.", 30)
put("wp-slippond", "Slip Pond", "pond", W, 121, 80, 4, (8, 5, 0.7), "water", "Hollow behind a tilted block holds rain.", "Water for men hiding in the slip.", 9)
put("wp-pinch", "The Pinch", "slot canyon", W, -45, -184, 13, (1.8, 26, 11), "water", "North Burn cut down a fault to meet the deepened pass valley.", "Hidden way from the pass road to the high combe and the Scree saddle; one file.", 20)
put("wp-burnspout", "Burn Spout", "waterfall", W, -57, -181, 4, (2, 4, 6), "water", "Step in the fault rock at the head of the slot.", "A ledge climbs past on the right side.", 31)
put("wp-springline", "Shoulder Spring", "spring", W, -106, -87, 3, (2.0, 9, 1.2), "water", "Water from the whole ridge runs out of a low cave where limestone meets a tight shaly bed.", "Only sure water on the west side heights.", 21)
put("wp-moss", "The Waiting Moss", "bog", W, -87.6, -165.1, 5, (10, 12, 0.4), "ice", "Rain and snow water stands on the clay floor of the hollow and has no way out; peat and sedge grew in.", "Guards the low side of the Hollow of the Pass: slow, loud and full of footprints. One firm strip, 3 m wide, passes it on the south.", 32.9)
put("wp-peatpool", "Saddle Pools", "bog pools", W, -112, -106, 7, (12, 9, 0.5), "ice", "Hollows in ice-smoothed rock filled with peat.", "Water at the Ridge shelter; the ground between is soft.", 42)
put("wp-thief", "Thieves' Chimney", "chimney", W, 60, -59, 1.8, (0.8, 1.2, 8), "rock", "Two joints meet at the corner of the crag and the wedge fell out.", "Not a way: it ends blind three metres under the rim, so a goblin climber can hide there and no more.", 3)
put("wp-tension", "The Gapes", "crevices", W, 108, -48.5, 6, (0.7, 15, 6), "rock", "The gorge took away the foot of the cliff, so it leans out and splits behind the edge.", "Trap in the dark; levering here could drop a slab into the gorge.", 15)
put("wp-ridgecrack", "Crowbar Crack", "crevice", W, -133.9, -69.3, 5, (1.0, 8, 5), "rock", "Ridge edge easing toward the valley.", "Shelter from wind for a watch post.", 44)

put("rk-erratic", "Grandfather Stone", "perched boulder", R, -41, 38, 3, (4.2, 3.4, 3.0), "ice", "Ice carried it from the pass and set it down; it is not the rock of the valley.", "Cover for ten bowmen in the west field.")
put("rk-pair", "The Quarrel", "split boulder", R, 47, 50, 3, (3.6, 3.2, 2.2), "ice", "One boulder, split by frost, halves a step apart.", "Two archers can shoot through the gap.")
put("rk-back", "Whaleback", "ice-smoothed rock", R, -24, -146, 9, (11, 23, 2.8), "ice", "Ice rode over it from the north: smooth side up-valley, broken side towards the castle.", "Broken south side hides men from wall 3.")
put("rk-pavement", "The Flags", "limestone pavement", R, -103, -88, 9, (13, 19, 0.8), "ice", "Ice swept the bed clean; rain has opened the joints since.", "Ankle-breaker at night; horses refuse it.")
put("rk-fallbridge", "Broken Arch", "collapsed roof", R, -62, -84, 5, (6, 7, 2.6), "water", "Last piece of roof over the ravine when it was still a cave; it fell and the stumps show on both sides.", "Blocks in the ravine floor are the only cover in it.")
put("rk-boulderfield", "Tumble", "boulder field", R, 70, -52, 9, (10, 24, 2), "rock", "Falls from the crag under wall 4.", "Cover on the gully path, sharp and slow.")
put("rk-westblocks", "Shieldbreakers", "fallen blocks", R, -57, -14, 5, (6, 11, 1.6), "rock", "Corner of the scarp under wall 1 came down and rolled to the ravine mouth.", "Cover close to the west wall for climbers.")
put("rk-pinnacle", "The Crooked Man", "pinnacle", R, 109, -47, 3, (3, 3.5, 9), "rock", "Two joints left one column standing when the slabs beside it fell.", "Landmark at night for the crag path; can be pulled down onto it.")
put("rk-ridgeteeth", "Ridge Teeth", "rock towers", R, -131, -72, 8, (4, 22, 5), "rock", "Bed ends standing up along the ridge where weaker beds wore away.", "Windbreak and screen for men on the ridge.")
put("rk-table", "Anvil Rock", "ledge outcrop", R, -72, -6, 5, (8, 6, 3), "rock", "Hard bed sticks out of the slope above the ravine.", "Slingers on it can reach the top of wall 1.")

put("ge-moraine", "The Old Dam", "end moraine", G, -12, 176, 26, (84, 26, 9), "ice", "Heap the ice pushed up at its last halt; it held the lake that made the flat field.", "First high ground on the road in.")
put("ge-kettle", "Kettle Pond", "kettle pond", G, -33, 184, 7, (13, 10, 1.6), "ice", "A buried lump of ice melted and left a hole.", "Water for the camp.")
put("ge-screewest", "The Long Scree", "scree cone", G, -112, -56, 17, (30, 24, 15), "rock", "Gully above feeds it; big stones at the foot.", "Loud and loose: nobody crosses it unheard.")
put("ge-screeeast", "Rattle Scree", "scree cone", G, 118, 8, 9, (14, 18, 9), "rock", "Foot of the east cliff.", "Slows a landing on the east bank.")
put("ge-combe", "Hollow of the Pass", "combe", G, -96, -166, 24, (44, 38, 16), "ice", "Small side glacier sat here longest.", "A whole company can wait out of sight above the pass road.")
put("ge-avalanche", "White Lane", "avalanche track", G, 66, -160, 13, (15, 58, 3), "ice", "Snow comes down here most winters and takes the trees.", "Open lane from the heights to the pass road.")
put("ge-notch", "Wind Notch", "ridge notch", G, -127, -48, 5, (5, 9, 4), "rock", "A weak joint band crosses the ridge.", "Where a column on the ridge shows against the sky.")
put("ge-knoll", "Lookout Knoll", "drumlin", G, 38, 108, 11, (13, 30, 4), "ice", "Till smoothed by the moving ice; long side follows the valley.", "Natural stand for a commander or a stone-thrower.")

put("te-hollow", "The Holloway", "sunken track", T, -61, 35, 8, (3, 26, 1.3), "people", "Feet, hooves and rain wore the sheep track into the bank.", "Hides crouching men up to the Sheep track.")
put("te-ridges", "Old Ploughland", "ridge and furrow", T, 56, 52, 12, (22, 30, 0.25), "people", "Ploughed in strips before the last war.", "Furrows run with water after rain and slow a charge.")
put("te-headland", "Field Bank", "lynchet", T, 45, 60, 6, (2, 32, 0.9), "people", "Soil crept down the ploughland and stopped at the edge.", "Knee-high line for bowmen.")
put("te-ruts", "The Splashes", "wet ruts", T, 6, 118, 8, (7, 24, 0.3), "people", "Every cart takes a new line round the mud.", "Slows wagons at the bridge.")
put("te-westditch", "Dry Drain", "old ditch", T, -22, 58, 9, (1.4, 18, 0.7), "people", "Dug to drain the west field into this hollow, now half full.", "Lying men are hidden in it.")
put("te-fan", "Beck Fan", "stream fan", T, -82, 58, 12, (24, 20, 2.5), "water", "The beck drops its stones where it leaves the hill.", "Dry gravelly ground, good for a small camp.")

put("fo-alders", "Beckside Alders", "wet wood", F, -70, 74, 12, (14, 40, 11), "water", "Alder and willow stand where the beck floods.", "Hides a company between camp and hill; will not burn.")
put("fo-millwillows", "Mill Willows", "pollard row", F, 106, 36, 7, (4, 26, 7), "people", "Cut every few years for hurdles.", "Hurdles, fascines, cover along the river.")
put("fo-oldwood", "The Old Wood", "old forest", F, -104, 44, 30, (56, 50, 24), "wood", "Steep broken ground nobody could clear.", "Home of the wardens; timber, cover, danger.")
put("fo-gorgetrees", "Hanging Rowans", "cliff trees", F, 90, -52, 7, (6, 24, 6), "wood", "Seeds lodge in ledges where sheep cannot reach.", "Handholds, and screen from the wall.")
put("fo-sloes", "Sloe Brake", "thorn thicket", F, 62, 12, 7, (9, 15, 2.6), "wood", "Spread from an old hedge after the field was left.", "Closes the ground between field and gully; burns badly.")
put("fo-eastfield", "Bramble Bank", "brush", F, 52, 74, 6, (6, 19, 1.3), "wood", "Nobody grazes the steep edge of the terrace.", "Hides men at the top of the High Bank.")
put("fo-hazels", "Hazel Coppice", "coppice", F, 124, 58, 9, (18, 13, 5), "people", "Cut in turn for the lime kiln and hurdles.", "Good rods; thick enough to lose a pursuer.")
put("fo-juniper", "Juniper Slope", "brush", F, -96, -44, 9, (15, 21, 1.7), "wood", "Thin dry soil on the shoulder; sheep leave it.", "Knee-to-chest cover toward the Shepherd's door; burns fast and black.")
put("fo-loneash", "The Meeting Ash", "lone tree", F, 14, 66, 5, (11, 11, 16), "people", "Left when the field was cleared, as shade for beasts.", "Everyone's landmark on the camp road.")
put("fo-windpines", "Leaning Pines", "wind-bent trees", F, -120, -86, 9, (12, 25, 5), "wood", "West wind over the ridge has pruned one side.", "Only wood on the ridge.")
put("fo-passpines", "Toll Pines", "small wood", F, 38, -148, 10, (17, 22, 15), "wood", "Sheltered pocket behind the toll house.", "Hides a party beside the Pass road.")
put("fo-snags", "Broken Wood", "dead trees", F, 58, -176, 10, (18, 24, 8), "ice", "Avalanche snapped them; trunks lie downhill.", "Barricade timber; slow to cross.")
put("fo-birches", "Slip Birches", "young wood", F, 116, 66, 9, (22, 18, 6), "wood", "First trees on the bare slip; many lean.", "Light cover all the way to the river.")
put("fo-gorse", "Yellow Banks", "brush", F, -66, 20, 7, (11, 17, 1.6), "wood", "Dry south-facing slope above the ravine mouth.", "Hides a file on the sheep track; goes up like a torch.")
put("fo-ivywall", "Ravine Tangle", "brush", F, -60, -28, 7, (5, 26, 2), "wood", "Damp, deep and never cut.", "Slows anyone in the ravine, covers them from the wall.")
put("fo-bridgewillow", "Bridge Willows", "thicket", F, -9, 128, 6, (8, 17, 5), "water", "Willow takes the wet corners by the bridge.", "Ambush at the bridge.")
put("fo-hedge", "Gapped Hedge", "old hedge", F, 58, 24, 9, (3, 30, 3.5), "people", "Farm boundary nobody has laid for years.", "Broken screen along the edge of the east field.")
put("fo-wardenring", "Warden Ring", "clearing", F, -106, 58, 7, (13, 12, 0), "wood", "Nothing grows where the oldest trees stand.", "Where the wardens can be met.")
put("fo-heather", "Ridge Heather", "low brush", F, -124, -6, 10, (16, 22, 0.5), "wood", "Peat over smooth rock.", "Quiet footing for a night march, unlike the scree.")
put("fo-reeds", "Moss Reeds", "reeds", F, -42, 90, 8, (10, 21, 1.9), "water", "Open water edge of the bog.", "Hides crouching men, shows where not to step.")
put("fo-orchard", "Farm Orchard", "orchard", F, 94, 40, 7, (12, 17, 4.5), "people", "Planted out of the wind behind the farmhouse.", "Cover for the farm garrison.")
put("fo-uproot", "Root Wall", "fallen trees", F, -78, -118, 8, (13, 16, 3), "wood", "One storm, shallow soil on rock: root plates stand up like shields.", "Ready-made breastwork above the pass.")

put("ow-quarry", "Castle Quarry", "quarry", O, 121, 24, 10, (22, 15, 11), "people", "The castle's own stone; the best beds are across the ford.", "Loose blocks for the stone-throwers.")
put("ow-mine", "Rust Hole", "mine mouth", O, -111, 22, 4, (1.6, 12, 1.9), "people", "Iron in a fault; the seep gives it away.", "Bolt hole for a dozen; sappers know such rock.")
put("ow-spoil", "Miners' Tip", "spoil heap", O, -105, 25, 5, (9, 14, 3), "people", "Waste thrown downhill from the mine.", "Bare platform looking over the cabin.")
put("ow-kiln", "Lime Kiln", "kiln", O, 114, 52, 3, (5, 5, 4.5), "people", "Quarry waste burned for mortar.", "Lime for the walls, or for enemy eyes.")
put("ow-charcoal", "Black Hearths", "charcoal clearing", O, -104, 66, 7, (14, 12, 0.4), "people", "Level hearths near water, cut into the slope.", "Fuel for either side; angers the wood if the fires go in again.")
put("ow-shack", "Burner's Shack", "shack", O, -98, 70, 2.5, (4, 3, 2.6), "people", "Lived in from spring to first snow.", "Six men out of the rain.")
put("ow-bothy", "Spring Bothy", "bothy", O, -101, -68, 3, (5, 3.4, 2.8), "people", "Herders slept by the only sure water.", "Post for ten on the way to the pasture.")
put("ow-shrine", "Wayside Shrine", "shrine", O, -93, -74, 1.5, (1.4, 1.2, 1.9), "people", "Thanks for water on a dry hill.", "Guards leave a lamp here: a light to watch for.")
put("ow-fallenbridge", "Fallen Bridge", "ruined bridge", O, 80, 88, 7, (3, 18, 4), "people", "The slip moved the river; the next flood took the middle span.", "Could be planked by an hour's work.")
put("ow-archbridge", "Beck Arch", "old bridge", O, -66, 78, 4, (1.9, 7, 2.6), "people", "Packhorse way to the mine, set on rock on both sides.", "Dry crossing for a file.")
put("ow-washing", "Washing Stones", "washing place", O, -58, 11, 3, (3, 4, 0.5), "people", "Flat stones by the ravine spring.", "Women of the castle came here; the garrison knows every step.")
put("ow-fieldwall", "Broken Wall", "field wall", O, -38, 60, 12, (0.7, 38, 1.1), "people", "Stones cleared from the field, unrepaired for years.", "Ready breastwork for the camp's flank.")
put("ow-slipwall", "Torn Wall", "field wall", O, 115, 61, 8, (0.7, 22, 1.2), "people", "The slip cut it: the two ends no longer meet.", "Cover on the slip's edge.")
put("ow-sliphut", "Drowned Hut", "ruined hut", O, 113, 74, 3, (4.5, 4, 2.4), "people", "Rode down on the slip and stopped tilted.", "Lookout over the ford.")
put("ow-cairn1", "First Cairn", "cairn", O, -112, 3, 1, (1.2, 1.2, 1.5), "people", "Marks the ridge path in cloud.", "Guides a night column; moving it misleads one.")
put("ow-cairn2", "Saddle Cairn", "cairn", O, -118, -111, 1.2, (1.8, 1.8, 2.1), "people", "Where three paths part.", "Rallying mark on the Scree saddle.")
put("ow-cairn3", "Crag Cairn", "cairn", O, 124, -60, 1, (1.1, 1.1, 1.3), "people", "Top of the crag path.", "Beacon spot in sight of the keep.")
put("ow-fold2", "Lambing Pen", "sheep pen", O, -72, -100, 4, (7, 6, 1.2), "people", "Out of the wind above the ravine head.", "Low cover facing the north-west corner.")
put("ow-peat", "Peat Cuttings", "peat cutting", O, -40, 74, 6, (8, 13, 0.9), "people", "Winter fuel, cut in steps.", "Trench ready dug, but wet.")
put("ow-milestone", "Pass Stone", "marker stone", O, 3, -170, 0.8, (0.5, 0.35, 1.3), "people", "Half way between toll house and next valley.", "Range mark for the north wall's archers.")
put("ow-graves", "The Six Slabs", "graves", O, 22, -158, 5, (7, 5, 0.6), "people", "Travellers the snow took.", "Quiet ground nobody likes to camp on.")
put("ow-hide", "Fowler's Hide", "hide", O, 118, -70, 1.5, (2, 1.6, 1.4), "people", "For watching the crags and their eagles.", "Two scouts can see the whole gorge.")
put("ow-weir", "Mill Weir", "weir", O, 101.5, 1, 4, (6, 2, 0.8), "people", "Holds water back for the wheel.", "Breaking it drops the pool and stops the mill.")
put("ow-steppings", "Shepherd's Stones", "stepping stones", O, 85.4, -29, 4, (1, 7, 0.4), "people", "Dry way to the crag path.", "One man at a time, under the wall.")
put("ow-beehives", "Bee Wall", "wall niches", O, 77, 50, 2, (0.8, 6, 1.6), "people", "South-facing niches for straw hives.", "Hives have been thrown over walls before.")
put("ow-trackwest", "Sheep Trods", "sheep tracks", O, -100, -52, 13, (0.4, 60, 0.1), "people", "Sheep follow the slope at one height, one above another.", "Light troops can use them where no path is drawn.")
put("ow-woodpile", "Felled Rides", "timber stack", O, 46, -160, 5, (6, 10, 1.6), "people", "Avalanche wood dragged to the road.", "Rams, ladders, fire.")
put("ow-gibbet", "Toll Post", "post", O, 9.8, -140, 1, (0.4, 0.4, 3.2), "people", "Where the bar across the road was hung.", "Marks bowshot from the Pass gate.")

put("wp-highfall", "Thread Fall", "waterfall", W, 158, -72, 5, (1.4, 4, 17), "water", "A snow-fed trickle over the edge of the hanging valley the great ice left above.", "Seen from the keep; when it stops, the heights have frozen.", 60)
put("wp-hanging", "Hanging Valley", "hanging valley", W, 184, -78, 18, (24, 44, 14), "ice", "A side glacier too small to dig as deep as the main one.", "Quiet ground for eagles and scouts.", 80)
put("wp-coldcave", "Cold Breath", "cave", W, -148, 96, 5, (4, 11, 3), "water", "Upper end of an old passage; the air in it is always winter.", "Meat store for the hill clans; mist hangs at its mouth on warm nights.", 75)
put("wp-southgully", "Ladder Gully", "gully", W, 78, 172, 9, (3, 34, 5), "water", "Rain follows one joint straight down the mountain, step by step.", "Climbers' way to the south-east heights.", 40)
put("ge-southcirque", "Empty Chair", "cirque", G, 176, 132, 22, (46, 40, 22), "ice", "Snow sat here after the valley was free of ice.", "Bowl that throws every horn call back twice.")
put("ge-westtor", "The Sentinel", "summit crag", G, -186, -92, 9, (14, 12, 18), "rock", "Hardest bed of the mountain left standing.", "Landmark of the western skyline; eagles' perch.")
put("ow-highbothy", "Clansmen's Bothy", "bothy", O, -150, -152, 3, (5.5, 3.5, 2.6), "people", "Hunters' night quarters on the old way over the west mountain.", "Where hill clans meet before a raid.")
put("ow-snowwall", "Snow Wall", "drift wall", O, 32, -206, 6, (0.8, 18, 1.4), "people", "Keeps drifts off the pass road.", "First cover north of the toll house.")
put("ow-eyrie", "Signal Hearth", "beacon hearth", O, 168, 62, 2, (2.4, 2.4, 0.9), "people", "Seen from keep and south valley both.", "Whoever holds it can call help or lie.")
put("fo-highlarch", "Last Larches", "tree line", F, -158, 62, 13, (20, 30, 9), "wood", "Where wind and frost end the wood.", "Edge of cover on the south-west mountain.")
put("fo-southwood", "Slope Wood", "steep wood", F, 66, 158, 17, (24, 40, 18), "wood", "Too steep to graze, so the trees came back.", "Hides an ambush above the road in.")

MOVED = {
    "wp-tarn": dict(at=[180.6, -212.6], level=81.5, radius=8, size=[16, 10, 2.4]), "wp-lantern": dict(at=[132.8, -162.6], level=37.4, size=[4, 9, 14.5]), "wp-force": dict(at=[87.5, -69.6], level=4.3, size=[4, 7, 5.9]), "wp-behind": dict(at=[87.9, -71.3]),
    "wp-dripstair": dict(at=[103, -68], level=9.6, size=[2.4, 43, 2.1]), "wp-beckfall": dict(at=[-141, 20.8], level=42.2, size=[2.5, 5, 13.3], use="Marks the top of the west gully; spray and noise cover men on the Side Chimney."), "wp-beckstair": dict(at=[-140, 34], level=24.4, radius=9, size=[1.3, 21, 5], reason="Joint beside the gully, opened by frost; blocks jammed in it make rough steps.", use="Links the Cleave to the high bench in single file; hands needed, no shields."),
    "wp-winterhall": dict(at=[-76.4, -61.9], level=8.6), "wp-hallmouth": dict(at=[-66.6, -63.7], level=6.1), "wp-hallfall": dict(at=[-87.2, -52.6], level=17.8), "wp-squint": dict(at=[-96.6, -12], level=12.6), "wp-lockstone": dict(at=[123.4, -9.6], level=.9), "wp-rookwell": dict(at=[136.6, -13.8], level=3.9), "wp-slippond": dict(level=5.7),
    "wp-burnspout": dict(at=[-67.6, -182.6], level=37.6, size=[2, 4, 7.5]), "wp-highfall": dict(at=[172.2, -75], level=78.8, size=[1.4, 4, 13.2]), "wp-coldcave": dict(at=[-148, 95.4], level=31), "wp-thief": dict(at=[61.7, -59.2]), "wp-swallet": dict(level=15.8),
}
put("wp-foxhole", "Fox Hole", "cave mouth", W, -146.2, -86.3, 2.5, (1.4, 3, .9), "water", "Mouth of an old passage under a low ledge; one slab has slid down in front of it.", "Hidden start of the secret way: it faces west, to the flat saddle, and a man must crawl round the slab to see it.", 46.2)
put("wp-longdrop", "Long Drop", "pit in a cave", W, -114.1, -82.0, 1.2, (1.1, .9, 3.4), "water", "The old water fell over a hard bed here; four holds were cut later.", "One man at a time, lantern in his teeth; the drip above is heard before the edge is reached.", 22.5)
put("wp-secret", "The Secret Way", "tunnel", W, -74, -77.6, 40, (1.0, 147, 1.8), "water", "Water opened the upper half along joints; men cut the lower half under the ravine and up through the castle rock.", "Single file from the mountain to a trapdoor in the castle; slow, wet at the bottom, easy to block.", 6.9)
put("wp-breath", "Breath Chamber", "cave", W, -96.6, -78.2, 3.5, (6, 4.4, 2.7), "water", "The last wide place before the hand-cut rock begins.", "Ten men can gather here; the last place to turn round.", 15.0)
put("wp-breathcrack", "Smoking Crack", "air shaft", W, -97.6, -79, .6, (.5, .4, 6), "rock", "Joint that reaches the chamber below.", "A thread of steam shows here on cold mornings and gives the secret way to a sharp eye.")
put("wp-neck", "Neck Gate", "narrow place", W, -54.6, -78.3, 1, (.9, 1, 1.55), "people", "The miners left the hardest bed narrow and set a frame in it.", "One man with a spear, or one load of stones, closes the secret way here.", 4.2)
put("wp-sally", "Sally Tunnel", "tunnel", W, -78, 8, 36, (1.1, 78, 1.75), "people", "Dug outward by an older garrison to get men behind a camp.", "From the ravine to the Rill below the log cabin in single file; its props can be pulled.", 2.0)
put("wp-sallyin", "Shepherd's Hole", "tunnel mouth", W, -68.6, -33, 1.5, (1.3, 2, 1.75), "people", "Looks like a sheep shelter from the ravine path.", "Upper end of the Sally tunnel.", 3.05)
put("wp-sallyout", "Alder Hole", "tunnel mouth", W, -67.0, 36.8, 1.5, (1.3, 2, 1.65), "people", "Comes out in the west bank of the Rill among alder roots.", "Lower end of the Sally tunnel, below the log cabin and behind the west side of a camp.", .47)
put("wp-drift", "Old Trial Drift", "mine", W, -18, 6, 5, (1.2, 8, 1.75), "people", "Sappers of an earlier siege started here and hit hard rock.", "A ready start for miners under the front wall.", 3.8)
put("wp-blindlead", "Blind Lead", "cave", W, -79.8, -71, 6, (1.0, 14, 1.5), "water", "Side passage of the Winter Hall, choked by a stone fall.", "Whoever clears the fall breaks into the secret way.", 9.3)
put("wp-drypot", "Dry Pot", "sinkhole", W, 218, -122, 6, (12, 9, 6), "water", "Closed hollow in the limestone; its water leaves through the floor.", "Shelter from the wind for a watch on the east heights.", 60.96)
put("wp-ladder", "Lantern Stair", "mountain path", W, 146, -190, 30, (.8, 149, 0), "people", "Hunters pieced ledges and block steps together beside the falls.", "The only way up from the river to the east heights without a rope; one person at a time.", 55)

put("wp-rookwall", "Rook Fold", "sheep wall", W, 142.4, -11.5, 6, (12, .6, .9), "people", "Shepherds walled the uphill edge of the shaft after losing sheep; frost has pulled half of it down.", "Warns a man in the dark; behind it the ground drops 12.9 m or more. The rooks rise when anybody comes within 12 m.")
put("wp-ravblocks1", "The Lower Tumble", "fallen blocks", W, -56, -4, 6, (12, 6, 1.4), "rock", "A piece of the scarp above came down and lies right across the ravine.", "Breaks the easy gravel path: carts stop, men in line must climb.")
put("wp-ravblocks2", "The Middle Tumble", "fallen blocks", W, -62.5, -61, 6, (12, 6, 1.4), "rock", "Frost opened two joints in the side and the block between them fell.", "Cover for ten men and the end of any ride through the ravine.")
put("wp-ravblocks3", "The Upper Tumble", "fallen blocks", W, -58, -93, 6, (11, 6, 1.4), "rock", "Fresh scar above, sharp blocks below.", "The narrow end of the ravine; noise when anybody crosses at night.")
put("wp-notchpath", "Notch Path", "mountain path", W, -117, -55, 16, (1.5, 48, 0), "people", "Shepherds cut one ledge through the steep side to reach the notch.", "Single file from the west pasture to the shoulder.")
put("wp-overwest", "West Goat Ledges", "mountain path", W, -183, 4, 22, (.9, 73, 0), "people", "Goats found the ledges, people widened them.", "The start of the long way over the west mountain; slow, open to wind.")
put("wp-overwestlow", "Hollow Steps", "mountain path", W, -124, -158, 24, (.8, 160, 0), "people", "Steps cut where the old path slid away.", "Way down from the west heights to the Pinch.")
put("wp-overeast", "East Goat Ledges", "mountain path", W, 144, -38, 26, (.8, 118, 0), "people", "Ledges joined with a few cut steps.", "Way down from the east heights to the crags; one at a time.")
put("wp-beaconpath", "Beacon Path", "mountain path", W, 152, 68, 26, (.9, 78, 0), "people", "Trodden by whoever carried wood up to the hearth.", "Climb to the Signal Hearth; seen from the field.")
SECRET = {"wp-foxhole", "wp-secret", "wp-breathcrack", "wp-neck", "wp-blindlead", "wp-longdrop"}
SOUND = {"wp-longdrop": dict(what="drip", heard=9), "wp-rookwall": dict(what="rooks rise", within=12)}

REST = {"wp-lantern": ([131, 40.7, -169], "Great tower"), "wp-eave": ([115.5, -1.8, 22], "Mill tower"), "wp-hallmouth": ([-66, 7.1, -70], "Ravine tower")}
SPOTS = os.path.join(FORM, "wild-ways.json"); SPOTS = json.load(open(SPOTS)).get("spots", {}) if os.path.exists(SPOTS) else {}
for p in P:
    if p["owner"] == W and p["name"] in ("Cold Breath", "Alder Hole", "Shepherd's Hole", "Fox Hole") and p["name"] in SPOTS: q = SPOTS[p["name"]]; p["at"], p["level"] = [q[0], q[2]], q[1]
    if p["id"] in MOVED: p.update(MOVED[p["id"]])
    if p["id"] in SECRET: p["secret"] = True
    if p["id"] in SOUND: p["sound"] = SOUND[p["id"]]

def merge():
    own = {"outworks": "places-outworks.json", "forest": "places-forest.json", "rock": "places-rock.json", "geology": "places-geology.json", "terrain": "places-terrain.json"}
    out = [p for p in P if p["owner"] == W]
    for who, name in own.items():
        path = os.path.join(FORM, name); base = {p["id"]: p for p in P if p["owner"] == who}
        if os.path.exists(path):
            theirs = json.load(open(path)); theirs = theirs["places"] if isinstance(theirs, dict) else theirs
            for q in theirs:
                old = base.get(q["id"], {}); m = {**dict(level=None, radius=max(q.get("size", [2])[:2]) / 2, turn=0.0, made="people", reason="", use="", kind="", size=[]), **old, **q, "owner": who}
                base[q["id"]] = m
            drop = {q["id"] for q in theirs if q.get("dropped")}; base = {k: v for k, v in base.items() if k not in drop}
        out += base.values()
    return out

def ground():
    import numpy as np
    for d in ("now", "wildwork/ground", "land"):
        f = os.path.join(FORM, d, "inner.f32")
        if os.path.exists(f): break
    else: return None
    h = np.fromfile(f, "<f4").reshape(1153, 1025)
    return lambda x, z: float(h[int(round((z + 312) * 2))][int(round((x + 256) * 2))]) if abs(x) < 256 and -312 < z < 264 else None

if __name__ == "__main__":
    out = merge(); g = ground()
    for p in out:
        p["x"], p["z"] = p["at"]
        if g and p["level"] is None and g(*p["at"]) is not None: p["level"] = round(g(*p["at"]), 1); p["level_from"] = "ground"
        p["height"] = p["size"][2] if len(p["size"]) > 2 else None
    ids = [p["id"] for p in out]; assert len(ids) == len(set(ids)), [i for i in ids if ids.count(i) > 1]
    names = [p["name"] for p in out]; assert len(names) == len(set(names)), [i for i in names if names.count(i) > 1]
    for q in out if isinstance(out, list) else out["places"]:
        if q["id"] in REST: q["rest"], q["view"] = REST[q["id"]]
    json.dump(out, open(os.path.join(FORM, "places.json"), "w"), indent=1)
    near = lambda p: math.hypot(p["x"], p["z"] + 45)
    gaps = [min(math.hypot(p["x"] - q["x"], p["z"] - q["z"]) for q in out if q is not p) for p in out]
    area = 330 * 400; mean = sum(gaps) / len(gaps); expect = 0.5 / math.sqrt(len(out) / area)
    count = {}
    for p in out: count[p["owner"]] = count.get(p["owner"], 0) + 1
    print(len(out), "places", count, "within 120 m of the castle middle", sum(near(p) < 120 for p in out), "nearest-neighbour ratio %.2f (1 random, over 1 even)" % (mean / expect))
