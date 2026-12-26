import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.argv = sys.argv + ([] if "--" in sys.argv else ["--"])
RAWONLY = True
from outfit import *
args = sys.argv[sys.argv.index("--") + 1:]; part = args[0]
N = ATLAS; rng = np.random.default_rng(5)
def load(path):
    i = bpy.data.images.load(path); i.colorspace_settings.name = "Non-Color"; w, h = i.size; a = np.empty(w * h * 4, np.float32); i.pixels.foreach_get(a); bpy.data.images.remove(i); return a.reshape(h, w, 4)[::-1]
def lin(c): return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def enc(c): c = np.clip(c, 0, 1); return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)
def sample(a, x, y):
    h, w = a.shape[:2]; x = np.clip(x * w - .5, 0, w - 1.001); y = np.clip(y * h - .5, 0, h - 1.001); i, j = x.astype(int), y.astype(int); fx, fy = (x - i)[..., None], (y - j)[..., None]
    return (a[j, i] * (1 - fx) + a[j, i + 1] * fx) * (1 - fy) + (a[j + 1, i] * (1 - fx) + a[j + 1, i + 1] * fx) * fy
def grid(w, h): return np.meshgrid((np.arange(w) + .5) / w, (np.arange(h) + .5) / h)
def blur(a, s):
    r = max(1, int(s * 2.5)); k = np.exp(-.5 * (np.arange(-r, r + 1) / s) ** 2); k /= k.sum(); a = np.asarray(a, np.float32)
    for ax in (0, 1):
        q = np.pad(a, [(r, r) if i == ax else (0, 0) for i in range(a.ndim)], mode="edge"); o = np.zeros_like(a)
        for i, w in enumerate(k): o += w * np.take(q, np.arange(i, i + a.shape[ax]), ax)
        a = o
    return a
def noise(w, h, lo, hi, p=1.0):
    fy = np.fft.fftfreq(h)[:, None] * h; fx = np.fft.rfftfreq(w)[None] * w * (h / w); f = np.hypot(fx, fy); s = np.where((f >= lo) & (f <= hi), np.maximum(f, 1e-6) ** -p, 0); q = np.fft.irfft2(s * (rng.normal(size=s.shape) + 1j * rng.normal(size=s.shape)), (h, w)); return (q / q.std()).astype(np.float32)
def slope(h, k): gy, gx = np.gradient(h); return -gx * k, -gy * k
C = np.zeros((N, N, 4), np.uint8); S = np.zeros((N, N, 4), np.uint8); S[..., :2] = 128; S[..., 2] = 255; S[..., 3] = 210; C[...] = (128, 128, 128, 255); touched = np.zeros((N, N), bool)
def put(rect, col, alpha, nx, ny, ao, rough, pad=0):
    x, y = round(rect[0] * N), round(rect[1] * N); h, w = ao.shape
    C[y:y + h, x:x + w, :3] = np.clip(enc(col) * 255 + .5, 0, 255); C[y:y + h, x:x + w, 3] = np.clip(alpha * 255, 0, 255)
    S[y:y + h, x:x + w] = np.clip(np.dstack([nx * .5 + .5, ny * .5 + .5, ao, rough]) * 255 + .5, 0, 255); touched[y:y + h, x:x + w] = True
size = lambda r: (round(r[2] * N), round(r[3] * N))

def skins():
    crop = (.635, .18, .365, .68); w, h = size(SKIN[0]); X, Y = grid(w, h); U, V = crop[0] + X * crop[2], crop[1] + Y * crop[3]
    v = shape({**BODY["men"]}); _, vt, faces, uvs, groups = base(); pos = np.full((h, w, 3), np.nan, np.float32); H = heads(v)[5]; s = 1.76 / 17; q = (v - H) * s
    def raster(P, T, out, w, h):
        lo = np.floor(T.min(0)).astype(int); hi = np.ceil(T.max(0)).astype(int) + 1; lo = np.maximum(lo, 0); hi = np.minimum(hi, [w, h])
        if (hi <= lo).any(): return
        gx, gy = np.meshgrid(np.arange(lo[0], hi[0]) + .5, np.arange(lo[1], hi[1]) + .5); d = (T[1, 1] - T[2, 1]) * (T[0, 0] - T[2, 0]) + (T[2, 0] - T[1, 0]) * (T[0, 1] - T[2, 1])
        if abs(d) < 1e-9: return
        a = ((T[1, 1] - T[2, 1]) * (gx - T[2, 0]) + (T[2, 0] - T[1, 0]) * (gy - T[2, 1])) / d; b = ((T[2, 1] - T[0, 1]) * (gx - T[2, 0]) + (T[0, 0] - T[2, 0]) * (gy - T[2, 1])) / d; c = 1 - a - b; k = (a > -.02) & (b > -.02) & (c > -.02)
        p = a[..., None] * P[0] + b[..., None] * P[1] + c[..., None] * P[2]; out[lo[1]:hi[1], lo[0]:hi[0]][k] = p[k]
    px = lambda t: np.array([((t[0] - crop[0]) / crop[2]) * w, ((1 - t[1]) - crop[1]) / crop[3] * h]); FT, FP = [], []
    for f, u, g in zip(faces, uvs, groups):
        if g != "body": continue
        T = np.array([px(vt[b]) for b in u])
        if T[:, 0].max() < 0 or T[:, 1].max() < 0 or T[:, 1].min() > h: continue
        for t in ((0, 1, 2), (0, 2, 3)): raster(q[list(f)][list(t)], T[list(t)], pos, w, h); FT.append(T[list(t)]); FP.append(q[list(f)][list(t)])
    pos = np.nan_to_num(pos, nan=-9.0); FT, FP = np.array(FT), np.array(FP); tree = BVHTree.FromPolygons([Vector(p) for p in FP.reshape(-1, 3)], [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(FP))])
    def browmask(n):
        d = PACK + f"/makehuman_system_assets/eyebrows/eyebrow{n:03d}/"; _, et, ef, eu = obj(d + f"eyebrow{n:03d}.obj"); e, _, _ = clothes(d + f"eyebrow{n:03d}.mhclo", v); e = (e - H) * s; im = load(d + f"eyebrow{n:03d}.png"); m = np.zeros((h, w), np.float32)
        for f, u in zip(ef, eu):
            for t in ((0, 1, 2), (0, 2, 3))[:len(f) - 2]:
                P, T = e[[f[i] for i in t]], et[[u[i] for i in t]]; k = 24; a, b = np.meshgrid(np.linspace(0, 1, k), np.linspace(0, 1, k)); z = a + b <= 1; a, b = a[z], b[z]; q3 = P[0] + a[:, None] * (P[1] - P[0]) + b[:, None] * (P[2] - P[0]); t3 = T[0] + a[:, None] * (T[1] - T[0]) + b[:, None] * (T[2] - T[0]); al = sample(im, t3[:, 0], 1 - t3[:, 1])[:, 3]
                for p, x in zip(q3, al):
                    if x < .05: continue
                    r = tree.find_nearest(Vector(p)); i = r[2]; A, B, D = FP[i]; vv = np.array(r[0]) - A; e1, e2 = B - A, D - A; d11, d12, d22 = e1 @ e1, e1 @ e2, e2 @ e2; b1, b2 = vv @ e1, vv @ e2; de = max(d11 * d22 - d12 * d12, 1e-18); u1, u2 = (d22 * b1 - d12 * b2) / de, (d11 * b2 - d12 * b1) / de
                    g = FT[i][0] + u1 * (FT[i][1] - FT[i][0]) + u2 * (FT[i][2] - FT[i][0]); x0, y0 = int(g[0]), int(g[1])
                    if 1 <= x0 < w - 1 and 1 <= y0 < h - 1: m[y0, x0] = max(m[y0, x0], x)
        return np.clip(blur(m, 1.2) * 1.9, 0, 1)
    brows = [browmask(n) for n in (1, 4, 8)]
    j0 = rig()[0]; lip = q[j0["joints"][j0["bones"]["oris05"]["head"]]].mean(0); x, y, z = pos[..., 0], pos[..., 1], pos[..., 2]
    jaw = smooth(lip[1] + .032, lip[1] + .012, y) * smooth(lip[2] - .095, lip[2] - .06, z) * smooth(lip[1] - .085, lip[1] - .05, y); lips = np.exp(-((y - lip[1]) / .009) ** 2 - ((x - lip[0]) / .024) ** 2) * (z > lip[2] - .02); jaw = jaw * (1 - np.clip(lips * 1.6, 0, 1)); print("jaw", jaw.mean(), "lip", lip, "pos", (z > -8).mean())
    for i, n in enumerate(SKINS):
        a = lin(sample(load(PACK + "/" + SKINS[n]), U, V)[..., :3]); ok = z > -8; front = ok & (z > lip[2] - .055) & (y > lip[1] - .02) & (y < lip[1] + .07); m = np.median(a[front], 0); r = a / m; r = np.where(ok[..., None], r, 1.0); lumi = r @ [.3, .5, .2]; scalp = ok * np.clip(smooth(lip[1] + .085, lip[1] + .11, y) + smooth(lip[2] - .085, lip[2] - .11, z) * smooth(lip[1] - .03, lip[1], y), 0, 1); shaved = scalp * smooth(.9, .45, lumi) * .75; r = r * (1 - shaved[..., None]) + np.maximum(r, .8) * shaved[..., None]; r = np.clip(r, .12, 1.9); g = r @ [.3, .5, .2]; hp = blur(g, .8) - blur(g, 7); hp2 = blur(g, 3) - blur(g, 26); nx, ny = slope(np.clip(hp, -.3, .3) * 1.0 + hp2 * .6, 5.0)
        st = noise(w, h, 90, 420, .1); stub = jaw * [.25, .5, .15, .45, .1, .4][i] * np.clip(st * .5 + .65, 0, 1); brow = brows[i % 3] * [.9, 1, .75, 1, .9, .7][i]; hair = np.clip(np.maximum(np.maximum(brow, stub), shaved), 0, 1)
        red = np.exp(-((y - lip[1] - .045) / .03) ** 2) * smooth(lip[2] - .06, lip[2], z); r = r * (1 + np.stack([.12 * red, -.06 * red, -.06 * red], -1)) * (1 + np.stack([.05 * lips, -.18 * lips, -.12 * lips], -1))
        shine = smooth(lip[2] - .01, lip[2] + .02, z) * smooth(lip[1], lip[1] + .02, y); put(SKIN[i], np.clip(r * .45, 0, 1), 1 - hair, np.clip(nx, -.8, .8), np.clip(ny, -.8, .8), np.clip(1 + (hp + hp2) * 1.4, .4, 1), np.clip(.56 - .10 * shine - .14 * lips + .10 * hair + hp * .2, .2, .9))
    a = load(PACK + "/" + SKINS["middle"])
    for rect, cr in ((HAND, (.36, .80, .205, .20)), (ARM, (0, .10, .17, .15))):
        w, h = size(rect); X, Y = grid(w, h); r = lin(sample(a, cr[0] + X * cr[2], cr[1] + Y * cr[3])[..., :3]); r = r / np.median(r.reshape(-1, 3), 0); g = r @ [.3, .5, .2]; hp = blur(g, .7) - blur(g, 7); nx, ny = slope(np.clip(hp, -.3, .3), 5); dirt = np.clip(noise(w, h, 2, 40, .8) * .5, 0, 1); put(rect, np.clip(r * .45 * (1 - .25 * dirt[..., None]), 0, 1), np.ones((h, w)), nx, ny, np.clip(1 + hp * 1.5, .3, 1), .55 + .1 * dirt)
    for r, (inner, outer) in zip(EYES, (((.200, .085, .030), (.075, .030, .012)), ((.200, .300, .380), (.050, .110, .190)), ((.170, .210, .085), (.055, .080, .030)), ((.300, .310, .300), (.110, .120, .125)))):
        w, h = size(r); X, Y = grid(w, h); X, Y = X * 256, Y * 256; col = np.zeros((h, w, 3)) + [.55, .47, .41]; rough = np.full((h, w), .10)
        for cx, cy in ((180.5, 75.5), (74.5, 182)):
            d = np.hypot(X - cx, Y - cy); a = np.arctan2(Y - cy, X - cx); near_ = d < 76; vein = np.clip(noise(w, h, 6, 50, 1.0) - 1.3, 0, 1) * smooth(26, 55, d); white = np.array([.66, .61, .56]) * (1 - .28 * smooth(30, 70, d))[..., None] * (1 - vein[..., None] * [.05, .45, .45])
            fib = .72 + .28 * np.sin(a * 23 + 2.5 * np.sin(a * 7)) * np.sin(a * 41 + 1) + .15 * np.sin(a * 11); t = np.clip((d - 8.5) / 12.5, 0, 1)[..., None]; iris = (np.array(inner) * (1 - t) + np.array(outer) * t) * fib[..., None] * (1 - .75 * smooth(17, 21, d))[..., None]; iris = np.where((d < 8.5)[..., None], .004, iris)
            q = white + (iris - white) * smooth(22.5, 20.0, d)[..., None]; g = np.exp(-(np.hypot(X - cx + 6, Y - cy + 7) / 3.0) ** 4) + .35 * np.exp(-(np.hypot(X - cx - 7, Y - cy - 8) / 2.0) ** 4); q = q * (1 - np.clip(g, 0, 1)[..., None]) + np.clip(g, 0, 1)[..., None] * [.95, .97, 1.0]; col = np.where(near_[..., None], q, col)
        put(r, np.clip(col, 0, 1), np.ones((h, w)), 0 * X, 0 * X, np.ones((h, w)), rough)

def hairs():
    P = PACK + "/"; src = {"short02": "makehuman_system_assets/hair/short02/short02_diffuse.png", "short04": "makehuman_system_assets/hair/short04/short04_diffuse.png", "long01": "makehuman_system_assets/hair/long01/long01_diffuse.png", "pony": "makehuman_system_assets/hair/ponytail01/ponytail01_diffuse.png", "viking": "bodyparts05/clothes/rehmanpolanski_beard_viking/BeardViking.png", "sigmund": "bodyparts05/clothes/grinsegold_beard_sigmund_wip/Material_Diffuse_Color1_d.png", "stache": "bodyparts05/clothes/rehmanpolanski_moustache_viking/MoustacheViking.png", "scruffy": "bodyparts05/clothes/wdg_scruffy_beard/beard2_texture-SMUDGE2.png"}
    for n, f in src.items():
        w, h = size(HAIR[n]); X, Y = grid(w, h); im = load(P + f); k = max(1, im.shape[0] // h); t = blur(im, k * .4) if k > 1 else im; a = sample(t, X, Y); al = a[..., 3]; g = lin(a[..., :3]) @ [.3, .5, .2]; m = np.median(g[al > .5]) if (al > .5).any() else g.mean(); r = np.clip(g / max(m, 1e-4), .1, 2.2); line = noise(w, h, 40, 240, .3); line = np.repeat(blur(line, 1.0)[:1], h, 0) if False else sum(np.interp(X + .012 * np.sin(Y * 5 + q) , np.linspace(0, 1, n_), rng.normal(size=n_)) for q, n_ in ((0, 90), (2, 170), (4, 300))) / 1.7; much = .30 if n in ("long01", "pony") else .12; r = np.clip(r * np.exp(much * line - much * much * .5), .06, 2.4); hp = blur(np.log(r), .6) - blur(np.log(r), 6); nx, ny = slope(hp, .9); print(n, im.shape, "alpha", al.mean(), "tone", m); put(HAIR[n], np.repeat((r * .42)[..., None], 3, 2), np.clip((al - .15) * 1.5, 0, 1), np.clip(nx, -.7, .7), np.clip(ny, -.7, .7), np.clip(.8 + hp * .6, .25, 1), np.clip(.42 - hp * .1, .2, .8))

def devices():
    w = h = 512; X, Y = grid(w, h); x, y = X * 2 - 1, 1 - Y * 2; r = np.hypot(x, y); a = np.arctan2(y, x); line = lambda d, t: smooth(.012, -.012, np.abs(d) - t); sd = lambda d: smooth(.012, -.012, d)
    seg = lambda ax, ay, bx, by, t: sd(np.hypot(x - ax - np.clip(((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2), 0, 1) * (bx - ax), y - ay - np.clip(((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2), 0, 1) * (by - ay)) - t)
    U = np.maximum.reduce
    claw = U([seg(-.55 + k * .36, .75 - .12 * k, -.75 + k * .42, -.62 + .08 * k, .055) for k in range(4)])
    eye = U([line(r - .46, .06), sd(r - .16), *[seg(np.cos(q) * .62, np.sin(q) * .62, np.cos(q + .25) * .86, np.sin(q + .25) * .86, .045) for q in np.arange(7) * 2 * np.pi / 7]])
    knot = U([line(np.hypot(x - np.cos(q) * .33, y - np.sin(q) * .33) - .36, .05) for q in (np.pi / 2, np.pi / 2 + 2.094, np.pi / 2 + 4.188)])
    wave = U([line(y - o - .10 * np.sin(x * 6.5 + o * 4), .055) for o in (-.45, -.15, .15)] + [sd(np.hypot(x, y - .58) - .17)])
    branch = U([seg(0, -.8, 0, .72, .03)] + [seg(0, o, s * (.55 - .4 * abs(o)), o + .34, .024) for o in (-.45, -.15, .15, .42) for s in (-1, 1)] + [sd(np.hypot((x - s * (.60 - .4 * abs(o))) * 1.6, y - o - .39) - .07) for o in (-.45, -.15, .15, .42) for s in (-1, 1)])
    anvil = U([line(np.abs(x) + np.abs(y) - .78, .05), line(np.abs(x) + np.abs(y) - .44, .045), sd(np.maximum(np.abs(x), np.abs(y)) - .13)])
    halves = sd(x * 1.0) ; quarter = (smooth(-.012, .012, x) * smooth(-.012, .012, y) + smooth(.012, -.012, x) * smooth(.012, -.012, y))
    for i, m in enumerate((claw, eye, knot, wave, branch, anvil, quarter, U([line(((a / (2 * np.pi) * 8) % 1 - .5) * r, .25 * r)]))):
        n1, n2, n3 = noise(w, h, 2, 60, .9), noise(w, h, 30, 250, .4), noise(w, h, 3, 14, .8); plank = np.abs(((X * 6 + .13) % 1) - .5) * 2; seam = smooth(.965, .995, plank); grain = noise(w, h, 4, 200, .5); grain = blur(np.repeat(grain[::1], 1, 0), 1); m = np.clip(m - np.clip(n2 * .25 + n1 * .3 - .15, 0, 1) * .8, 0, 1)
        cuts = np.zeros((h, w), np.float32)
        for _ in range(9): p, q, l = rng.uniform(-.8, .8, 2), rng.uniform(0, np.pi), rng.uniform(.1, .4); cuts = np.maximum(cuts, seg(p[0], p[1], p[0] + np.cos(q) * l, p[1] + np.sin(q) * l, .004))
        chip = np.clip(smooth(1.15, 1.6, n1 + n2 * .5 + r * .45) + cuts, 0, 1); lum = np.clip(.42 * (1 + .10 * n3 + .06 * n2 + .05 * grain) * (1 - .6 * seam), 0, 1); H = -seam * 1.0 - cuts * .9 - chip * .25 + n2 * .05 + grain * .05; nx, ny = slope(blur(H, .8), 1.5)
        put(area(i * 512, 3570, 512, 512), np.dstack([m, lum, chip]), np.ones((h, w)), np.clip(nx, -.8, .8), np.clip(ny, -.8, .8), np.clip(1 - .6 * seam - .4 * cuts, 0, 1), np.clip(.62 + .12 * chip + .05 * n1, .3, .95))

def cloths():
    for n, (Qs, wrap, rect) in CLOTH.items():
        Q = np.load(HOME + f"/work/sim-{n}.npz")["Q"]
        if n == "trouser-a": Q = Q[7:]
        if "sleeve" in n: Q, _ = raglan(Q, .018 if "mail" in n else .010, "mail" not in n)
        NV, NU = Q.shape[:2]; nu, nv = {"cloak": (26, 26), "cape": (24, 14), "sleeve": (14, 22), "mailsleeve": (16, 14), "trouser": (15, 20)}.get(n.split("-")[0], (42, 32)); ctr = Q.mean(1, keepdims=True); hi = gridnormal(relax(Q, .4, .4, wrap), wrap); G = relax(Q, NU / nu * .6, NV / nv * .6, wrap); lo = gridnormal(G, wrap)
        o = (1 if ((Q - ctr) * lo).sum() > 0 else -1) if wrap else (-1 if lo[..., 2].mean() > 0 else 1); du = (np.roll(G, -1, 1) - np.roll(G, 1, 1)) if wrap else np.gradient(G, axis=1); T = unit(du); B = unit(np.gradient(G, axis=0)); hn, ln = hi * o, lo * o
        nx, ny = ((hn - ln) * T).sum(-1), ((hn - ln) * B).sum(-1); d = ((Q - G) * ln).sum(-1); w, h = size(rect); X, Y = grid(w, h); X = (X - .004) / .992; Y = (Y - .004) / .992
        def up(A): return cubic(cubic(A[..., None], np.clip(Y[:, 0], 0, 1) * (NV - 1), 0, False), np.clip(X[0], 0, 1) * (NU if wrap else NU - 1), 1, wrap)[..., 0]
        nx, ny, d = up(nx), up(ny), up(d); k = 760 / DENSITY; metal = "hauberk" in n or "mail" in n
        wr = noise(w, h, 5, 42, 1.1); wr2 = noise(w, h, 14, 90, 1.0); warpx = noise(w, h, 2, 8, 1); lines = np.zeros((h, w), np.float32)
        ridge = (1 - np.abs(np.tanh(wr * 1.3))) * smooth(-.4, .8, warpx) * (.25 if metal else 1.0) + .22 * wr2 * (0 if metal else 1); hx, hy = slope(blur(ridge, 1.5), 1.9)
        hem = smooth(.022, .018, 1 - Y) * (0 if metal else 1); st = smooth(.0225, .0205, 1 - Y) * smooth(.0165, .0185, 1 - Y) * (np.sin(X * w * .9) > .1) * (0 if metal else 1); seam = np.exp(-((np.minimum(np.abs(X - .25), np.abs(X - .75)) * w) / 2.0) ** 2) * (1 if wrap and not metal else 0); sx, sy = slope(blur(hem * .8 - seam * 1.3 - st * .8, .8), 1.0)
        ao = np.clip(1 + d / .010 * .45, .35, 1) * np.clip(1 - .35 * seam - .3 * st, 0, 1) * np.clip(.92 + ridge * .10, .6, 1); fade = noise(w, h, 1.5, 9, 1.2); stain = np.clip(noise(w, h, 2, 40, 1.2) * .7 - .75, 0, 1); lum = (1 + .09 * fade + .10 * np.clip(d / .008, -1, 1) + .05 * wr2) * (1 - .30 * stain) * (1 - .25 * seam)
        col = np.dstack([lum, lum * (1 - .02 * fade - .06 * stain), lum * (1 - .04 * fade - .14 * stain)]) * .45; print(n, rect[0] * N, rect[1] * N, w, h, "slope", np.abs(nx).mean().round(3), np.abs(hx).mean().round(3))
        put(rect, np.clip(col, 0, 1), np.ones((h, w)), np.clip(nx * 1.15 + hx + sx, -.9, .9), np.clip(ny * 1.15 + hy + sy, -.9, .9), ao, np.clip(.86 + .05 * fade - .18 * stain, .5, 1))

{"skins": skins, "hairs": hairs, "devices": devices, "cloths": cloths}[part](); np.savez(HOME + f"/work/atlas-{part}.npz", C=C, S=S, t=touched); print(part, "done")
