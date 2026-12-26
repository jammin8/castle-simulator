import bpy, sys, os
import numpy as np
from mathutils import Vector
HOME = os.path.expanduser("~/.t3/scratch/vesper-figures")
a = sys.argv[sys.argv.index("--") + 1:]
D = np.load(HOME + "/work/body.npz")
bpy.ops.wm.read_factory_settings(use_empty=True); S = bpy.context.scene
z = lambda p: np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1).reshape(-1, 3).tolist()
def mat(c, r):
    m = bpy.data.materials.new("m"); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs[0].default_value = (*c, 1); b.inputs["Roughness"].default_value = r; return m
skin, cloth = mat((.45, .3, .22), .5), mat((.35, .33, .3), .9)
for n, names in enumerate(a[1:]):
    m = bpy.data.meshes.new("b"); m.from_pydata(z(D["men"]), [], [tuple(dict.fromkeys(f)) for f in D["faces"].tolist()]); m.shade_smooth(); m.materials.append(skin)
    o = bpy.data.objects.new("b", m); S.collection.objects.link(o); o.location.x = n * 1.15
    for s in names.split("+"):
        Q = np.load(HOME + f"/work/sim-{s}.npz")["Q"]; nv, nu, _ = Q.shape; w = s.split("-")[0] not in ("cloak", "cape")
        f = [(j * nu + i, j * nu + (i + 1) % nu, (j + 1) * nu + (i + 1) % nu, (j + 1) * nu + i) for j in range(nv - 1) for i in range(nu if w else nu - 1)]
        c = bpy.data.meshes.new(s); c.from_pydata(z(Q), [], f); c.shade_smooth(); c.materials.append(cloth)
        q = bpy.data.objects.new(s, c); S.collection.objects.link(q); q.location.x = n * 1.15
        if "cloak" in s or "cape" in s: o.rotation_euler.z = 0
S.render.engine = "CYCLES"; S.cycles.samples = 16; S.cycles.use_denoising = True; S.render.threads_mode = "FIXED"; S.render.threads = 4
N = len(a) - 1
S.render.resolution_x = 420 * N; S.render.resolution_y = 660
c = bpy.data.cameras.new("c"); c.type = "ORTHO"; c.ortho_scale = max(1.15 * N, 1.81); o = bpy.data.objects.new("c", c); S.collection.objects.link(o); S.camera = o
back = os.environ.get("BACK")
o.location = ((N - 1) * .575, 5 if back else -5, .9); o.rotation_euler = (np.pi / 2, 0, np.pi if back else 0)
L = bpy.data.lights.new("l", "SUN"); L.energy = 3; L.angle = .1; l = bpy.data.objects.new("l", L); S.collection.objects.link(l); l.rotation_euler = (.9, 0, (np.pi if back else 0) - .9)
S.world = bpy.data.worlds.new("w"); S.world.use_nodes = True; S.world.node_tree.nodes["Background"].inputs[0].default_value = (.1, .12, .16, 1)
S.render.filepath = a[0]; bpy.ops.render.render(write_still=True)
