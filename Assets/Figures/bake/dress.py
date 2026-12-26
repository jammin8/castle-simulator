import sys, os, pickle, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from forge import *
args = sys.argv[sys.argv.index("--") + 1:]; out, lod, zoom = args[0], int(args[1]), args[2]
parts = {}
want = [w for a in args[3:] for w in [a.split("/")[0]]]
for f in glob.glob(HOME + "/work/parts-*.pkl"): parts.update(pickle.load(open(f, "rb")))
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
COL = dict(skin=(.42, .27, .20), eye=(.6, .6, .6), hair=(.09, .06, .04), wool=(.16, .17, .20), linen=(.42, .38, .30), leather=(.14, .08, .045), fur=(.18, .13, .09), steel=(.42, .43, .45), mail=(.24, .25, .27), wood=(.26, .16, .09), bone=(.6, .53, .4), string=(.45, .38, .25), iron=(.2, .19, .18), brass=(.55, .38, .16), cloth=(.3, .1, .08), quilt=(.30, .27, .20))
TC = dict(clothA=(.10, .15, .20), clothB=(.20, .10, .07), clothC=(.25, .22, .17), device=(.30, .08, .06)); mats = []
for n in MAT:
    m = bpy.data.materials.new(n); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; at = m.node_tree.nodes.new("ShaderNodeVertexColor"); at.layer_name = "c"; m.node_tree.links.new(at.outputs[0], b.inputs["Base Color"])
    metal = n in ("steel", "mail", "iron", "brass"); b.inputs["Metallic"].default_value = .9 if metal else 0; b.inputs["Roughness"].default_value = .45 if metal else .8; mats.append(m)
gap = .95; xs = []
for i, a in enumerate(args[3:]):
    p, rest_ = a.split("/"); ms = []
    for q in rest_.split("+"):
        m = parts.get(f"{p}/{q}")
        if m is None: print("missing", p, q); continue
        if m[lod] is not None: ms.append(m[lod])
    m = join(ms); print(a, len(m.F), len(m.P)); me = bpy.data.meshes.new("f"); me.from_pydata(m.P.tolist(), [], m.F.tolist()); me.polygons.foreach_set("material_index", m.mat[m.F[:, 0]]); me.polygons.foreach_set("use_smooth", np.ones(len(m.F), bool))
    c = np.array([COL[n] for n in MAT])[m.mat]; tn = list(TINT)
    for t, v in TC.items(): c[m.tint == TINT[t]] = v
    c = c * m.ao[:, None] * (1 + .5 * m.wear[:, None]); l = me.color_attributes.new("c", "FLOAT_COLOR", "POINT"); l.data.foreach_set("color", np.column_stack([np.clip(c, 0, 1), np.ones(len(c))]).ravel())
    for x in mats: me.materials.append(x)
    me.normals_split_custom_set_from_vertices(unit(m.N).tolist()); o = bpy.data.objects.new("f", me); sc.collection.objects.link(o); o.rotation_euler = (np.pi / 2, 0, np.radians(float(os.environ.get("TURN", "20")))); 
    n = len(args[3:]); g = {"head": .42, "half": .8}.get(zoom, 1.15); o.location = ((i - (n - 1) / 2) * g, 0, -(rest(p)[5][1] - 1.585) if zoom == "head" else 0); xs.append(g)
w = sc.world = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.35, .42, .55, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .7
for e, r, c in ((3.5, (.9, .1, .7), (1, .93, .8)), (1.5, (1.1, 0, -2.3), (.6, .75, 1))): s = bpy.data.objects.new("s", bpy.data.lights.new("s", "SUN")); s.data.energy = e; s.data.color = c; s.rotation_euler = r; sc.collection.objects.link(s)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = "ORTHO"; W = sum(xs); H = {"head": .5, "half": .95}.get(zoom, 2.35); cam.data.ortho_scale = max(W, H); cam.location = (0, -8, {"head": 1.60, "half": 1.35}.get(zoom, 1.02)); cam.rotation_euler = (np.pi / 2, 0, 0)
sc.render.engine = "CYCLES"; sc.cycles.samples = 20; sc.cycles.use_denoising = False; sc.render.threads_mode = "FIXED"; sc.render.threads = 2; sc.cycles.max_bounces = 2
pw = int(os.environ.get("PX", "1700")); sc.render.resolution_x = pw; sc.render.resolution_y = int(pw * H / W); sc.view_settings.view_transform = "AgX"; sc.view_settings.exposure = .5; sc.render.filepath = out; bpy.ops.render.render(write_still=True)
