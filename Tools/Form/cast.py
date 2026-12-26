import numpy as np, subprocess, tempfile, os

class World:
    def __init__(self, mesh, hit):
        self.mesh, self.hit = mesh, hit
        with open(mesh, "rb") as f: n, m = np.frombuffer(f.read(12), "<u4")[1:3]
        self.p = np.memmap(mesh, "<f8", "r", 12, (n, 3)); self.t = np.memmap(mesh, "<i4", "r", 12 + 24 * n, (m, 3)); self.tag = np.memmap(mesh, "<i4", "r", 12 + 24 * n + 13 * m, (m,))
        self.names = {}
        for line in open(mesh[:-5] + ".names"):
            q = line.split(None, 2); self.names[int(q[1])] = q[2].strip()

    def cast(self, at, way):
        at = np.asarray(at, float).reshape(-1, 3); way = np.asarray(way, float).reshape(-1, 3); way = way / np.linalg.norm(way, axis=1)[:, None]
        with tempfile.TemporaryDirectory() as d:
            np.hstack([at, way]).astype("<f4").tofile(d + "/r"); subprocess.run([self.hit, self.mesh, d + "/r", d + "/o"], check=True); f = np.fromfile(d + "/o", "<i4")
        far = np.full(len(f), np.inf); inside = np.zeros(len(f), bool); g = f >= 0; a = self.p[self.t[f[g]]]
        n = np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]); dot = (n * way[g]).sum(1); far[g] = ((a[:, 0] - at[g]) * n).sum(1) / np.where(abs(dot) < 1e-15, 1e-15, dot); inside[g] = dot > 0
        return far, inside, f

    def name(self, face): return self.names.get(int(self.tag[face]), "ground") if face >= 0 else "nothing"
