import bpy, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cast import *
args = sys.argv[sys.argv.index("--") + 1:]
out, count, only = args[0], int(args[1]), (args[2].split(",") if len(args) > 2 else PEOPLES)
bpy.ops.wm.read_factory_settings(use_empty=True)
S = bpy.context.scene
_, vt, faces, uvs, groups = base()
bodyF = [(f, u) for f, u, g in zip(faces, uvs, groups) if g == "body"]
W = rig()[1]

def skin(name):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(PACK + "/" + SKINS[name], check_existing=True)
    m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = .45
    b.inputs["Subsurface Weight"].default_value = .15; b.inputs["Subsurface Scale"].default_value = .01
    return m
mats = {k: skin(k) for k in SKINS}
eyev, eyet, eyef, eyeu = obj(PACK + "/makehuman_system_assets/eyes/high-poly/high-poly.obj")
em = bpy.data.materials.new("eye"); em.use_nodes = True
t = em.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(PACK + "/makehuman_system_assets/eyes/materials/brown_eye.png")
em.node_tree.links.new(t.outputs[0], em.node_tree.nodes["Principled BSDF"].inputs["Base Color"]); em.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = .05

def mesh(name, v, F, U, tex, mat, at):
    m = bpy.data.meshes.new(name)
    p = np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1)
    m.from_pydata(p.tolist(), [], F)
    l = m.uv_layers.new()
    l.data.foreach_set("uv", tex[np.concatenate([np.array(x) for x in U])].ravel())
    m.shade_smooth()
    o = bpy.data.objects.new(name, m); S.collection.objects.link(o); o.location = at; m.materials.append(mat)
    return o

for r, people in enumerate(only):
    for k in range(count):
        v, age = person(people, k)
        p = fit(v, people)
        e, _, _ = clothes(PACK + "/makehuman_system_assets/eyes/high-poly/high-poly.mhclo", v)
        J, D = heads(v), rest(people)
        s = 1.76 / 17 * BUILDS[people][6]
        ep = (e - J[5]) * s + D[5]
        keep = [(f, u) for f, u in bodyF if W[f].sum(0)[[4, 5]].sum() > .6 * len(f)]
        at = (k * .34, 0, -r * .4 - D[5][1])
        o = mesh(f"{people}{k}", p, [f for f, _ in keep], [u for _, u in keep], vt, mats["old" if age > .6 else "middle" if age > .3 else "young"], at)
        o.modifiers.new("s", "SUBSURF").render_levels = 1
        mesh(f"eye{people}{k}", ep, eyef, eyeu, eyet, em, at)
        for x in (o, S.objects[f"eye{people}{k}"]): x.rotation_euler = (0, 0, .45 * (k % 3 - 1))
S.render.engine = "CYCLES"; S.cycles.samples = 24; S.cycles.use_denoising = True
S.render.threads_mode = "FIXED"; S.render.threads = 4
w, h = count * .34, len(only) * .4
S.render.resolution_x = int(count * 260); S.render.resolution_y = int(len(only) * 306)
c = bpy.data.cameras.new("c"); c.type = "ORTHO"; c.ortho_scale = max(w, h); co = bpy.data.objects.new("c", c); S.collection.objects.link(co)
co.location = ((count - 1) * .17, -5, -(len(only) - 1) * .2 + .06); co.rotation_euler = (np.pi / 2, 0, 0); S.camera = co
for loc, e, size, col in (((-3, -4, 3), 220, 1, (1, .9, .8)), ((4, -1, 2), 120, 1.5, (.6, .75, 1))):
    L = bpy.data.lights.new("l", "AREA"); L.energy = e; L.size = size; L.color = col
    lo = bpy.data.objects.new("l", L); S.collection.objects.link(lo); lo.location = loc
    from mathutils import Vector
    lo.rotation_euler = (Vector((1, 0, -1)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
S.world = bpy.data.worlds.new("w"); S.world.use_nodes = True; S.world.node_tree.nodes["Background"].inputs[0].default_value = (.05, .06, .08, 1)
S.view_settings.view_transform = "Filmic"
S.render.filepath = out; bpy.ops.render.render(write_still=True)
