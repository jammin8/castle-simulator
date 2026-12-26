import bpy, os, sys
import numpy as np
HOME = os.path.expanduser("~/.t3/scratch/vesper-figures")
N = 1024
OUT = HOME + "/work/detail"; os.makedirs(OUT, exist_ok=True)

def load(p, n=N):
    im = bpy.data.images.load(p, check_existing=True); im.colorspace_settings.name = "Non-Color"
    w, h = im.size
    x = np.array(im.pixels[:], np.float32).reshape(h, w, 4)[::-1]
    k = w // n
    return x[:n * k, :n * k].reshape(n, k, n, k, 4).mean((1, 3)) if k > 1 else x

def save(name, rgba):
    h, w = rgba.shape[:2]
    im = bpy.data.images.new(name, w, h, alpha=True); im.colorspace_settings.name = "Non-Color"; im.alpha_mode = "CHANNEL_PACKED"
    im.pixels = np.clip(rgba[::-1], 0, 1).astype(np.float32).ravel(); im.filepath_raw = f"{OUT}/{name}.png"; im.file_format = "PNG"; im.save()

lin = lambda c: np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
srgb = lambda c: np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - .055)
rng = np.random.default_rng(5)
fx = np.fft.fftfreq(N) * N; K = np.hypot(*np.meshgrid(fx, fx))
KX, KY = np.meshgrid(fx, fx)

def noise(lo, hi, slope=1.0, sx=1.0, sy=1.0):
    k = np.hypot(KX / sx, KY / sy)
    band = np.where(k > 0, np.maximum(k, 1.0) ** -slope, 0) / (1 + (k / hi) ** 4) * (1 - np.exp(-(k / lo) ** 4))
    x = np.fft.ifft2(np.fft.fft2(rng.normal(size=(N, N))) * band).real
    return x / x.std()

def blur(x, s):
    return np.fft.ifft2(np.fft.fft2(x) * np.exp(-2 * (np.pi * K / N * s) ** 2)).real

def normal(h, metres):
    d = metres / N
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / (2 * d); gy = (np.roll(h, 1, 0) - np.roll(h, -1, 0)) / (2 * d)
    l = np.sqrt(gx ** 2 + gy ** 2 + 1)
    return -gx / l, -gy / l

def put(i, name, color, h, metres, ao, rough):
    c = np.repeat(color[..., None], 3, 2) if color.ndim == 2 else color
    c = c / c.reshape(-1, 3).mean(0) * .35
    nx, ny = normal(h, metres)
    save(f"{i}-{name}-color", np.dstack([srgb(np.clip(c, 0, 1)), np.ones((N, N))]))
    save(f"{i}-{name}-shape", np.dstack([nx * .5 + .5, ny * .5 + .5, ao, rough]))
    print(name, "albedo", c.min().round(3), c.max().round(3), "slope", np.abs(nx).mean().round(3))

def scan(i, name, src, metres, contrast=1.0, bump=1.0):
    a = lin(load(f"{HOME}/scans/{src}/ready/albedo.png")[..., :3]); n = load(f"{HOME}/scans/{src}/ready/normal.png"); p = load(f"{HOME}/scans/{src}/ready/packed.png")
    a = a / a.reshape(-1, 3).mean(0); a = np.clip(1 + (a - 1) * contrast, .1, 2.6) * .35
    nx, ny = (n[..., 0] * 2 - 1) * bump, (n[..., 1] * 2 - 1) * bump
    save(f"{i}-{name}-color", np.dstack([srgb(np.clip(a, 0, 1)), np.ones((N, N))]))
    save(f"{i}-{name}-shape", np.dstack([nx * .5 + .5, ny * .5 + .5, p[..., 1] if p[..., 1].std() > .003 else np.ones((N, N)), p[..., 0]]))
    print(name, "packed means", p.reshape(-1, 4).mean(0).round(3))

def strokes(n, length, width, angle, spread, depth):
    h = np.zeros((N, N)); t = np.linspace(0, 1, 220)
    for _ in range(n):
        x, y = rng.random(2) * N; a = angle + rng.normal(0, spread); L = length * rng.uniform(.3, 1.4) * N; c = rng.normal(0, .5)
        px = x + np.cos(a + c * t) * L * t; py = y + np.sin(a + c * t) * L * t
        d = depth * rng.uniform(.3, 1) * np.sin(np.pi * t) ** .5
        m = max(2, int(L)); t2 = np.linspace(0, 1, m)
        ix = np.interp(t2, t, px).astype(int) % N; iy = np.interp(t2, t, py).astype(int) % N; dd = np.interp(t2, t, d)
        for w in range(width): np.maximum.at(h, ((iy + w) % N, ix), dd)
    return h

def mail():
    rings = 12; m = .0088 * rings
    yy, xx = np.mgrid[0:N, 0:N] / N * rings
    H = np.full((N, N), -1.0); ID = np.zeros((N, N))
    for row in range(-1, rings * 2 + 2):
        for col in range(-1, rings + 1):
            cy = row * .5 + .25; cx = col + (.5 if row % 2 else 0) + .25
            dx, dy = xx - cx, yy - cy
            lean = 1 if row % 2 else -1
            r = np.hypot(dx, dy / .92); R, w = .56, .125
            q = np.abs(r - R) / w
            z = np.where(q < 1, np.sqrt(np.maximum(0, 1 - q * q)) * w, -9) + lean * dx * .42 + dy * .16
            z = np.where(q < 1, z, -1)
            up = z > H; H = np.where(up, z, H); ID = np.where(up, (row % (rings * 2)) * 97 + (col % rings) * 13, ID)
    hole = H <= -.99
    base = np.where(hole, H[~hole].min() - .12, H)
    vary = np.sin(ID * 12.9898) * 43758.5453; vary = vary - np.floor(vary)
    h = base * .0088
    ao = np.clip((base - blur(base, 9)) * 2.2 + .72, .08, 1); ao = np.where(hole, .06, ao)
    rust = np.clip(noise(2, 60) * .5 + .1, 0, 1)
    c = np.where(hole, .05, .8 + .35 * vary)
    col = np.dstack([c * (1 + .1 * rust), c * (1 - .10 * rust), c * (1 - .22 * rust)])
    put(5, "mail", col, h, m, ao, np.where(hole, .95, np.clip(.36 + .16 * vary + .2 * rust, 0, 1)))

def steel():
    m = .5
    ham = noise(5, 22, .4); fine = noise(40, 400, .6); pit = np.clip(noise(20, 260, .4) - 1.75, 0, 2)
    s = strokes(900, .10, 1, .5, 1.2, 1) + strokes(60, .22, 2, .8, .8, 1)
    h = ham * .00022 + fine * .000012 - pit * .00018 - s * .00007
    rust = np.clip(noise(3, 90, 1.0) * .55 + pit * .8 - .35, 0, 1)
    c = 1 + ham * .05 + fine * .05 + s * .25 - pit * .3
    col = np.dstack([c * (1 - .25 * rust), c * (1 - .50 * rust), c * (1 - .70 * rust)])
    put(4, "steel", np.clip(col, .12, 2.4), h, m, np.clip(1 - pit * .4, .3, 1), np.clip(.38 + ham * .03 + fine * .04 + rust * .4 + pit * .2 - s * .06, .16, .95))

def fur(i, name, metres, coarse):
    h = np.zeros((N, N)); c = np.zeros((N, N)); t = np.linspace(0, 1, 260); clump = noise(3, 14, .8)
    order = 5200 if coarse else 9000
    for k in range(order):
        x, y = rng.random(2) * N; L = N * rng.uniform(.10, .26) * (1 if coarse else 1.8); v = clump[int(y), int(x)]
        a = np.pi / 2 + (v * .30 if coarse else v * .05) + rng.normal(0, .12 if coarse else .025); b = rng.normal(0, .35 if coarse else .05)
        px = (x + np.cos(a + b * t) * L * t).astype(int) % N; py = (y + np.sin(a + b * t) * L * t).astype(int) % N
        z = k / order * .5 + .5 * np.sin(np.pi * np.minimum(1, t * 1.02)) ** .6; tone = rng.uniform(.6, 1.35) * (.55 + .6 * t)
        for w in range(3 if coarse else 2):
            q = (px + w) % N; e = z - abs(w - .8) * .12; up = e > h[py, q]
            h[py[up], q[up]] = e[up]; c[py[up], q[up]] = tone[up]
    c = np.where(c == 0, .4, c); dip = np.clip((h - blur(h, 10)) * 1.6 + .75, .2, 1)
    put(i, name, c * (.5 + .5 * dip), blur(h, .7) * metres * (.010 if coarse else .004), metres, dip, np.full((N, N), .62 if coarse else .45))

def pores():
    m = .035
    best = np.full((N, N), 9.0); second = best.copy(); g = 46
    P = (np.stack(np.meshgrid(np.arange(g), np.arange(g)), -1) + rng.uniform(.1, .9, (g, g, 2))) / g
    yy, xx = np.mgrid[0:N, 0:N] / N; cx, cy = (xx * g).astype(int), (yy * g).astype(int)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            q = P[(cy + dy) % g, (cx + dx) % g]; ex = q[..., 0] - xx; ey = q[..., 1] - yy
            ex -= np.round(ex); ey -= np.round(ey); d = np.hypot(ex, ey) * g
            second = np.where(d < best, best, np.minimum(second, d)); best = np.minimum(best, d)
    crease = np.exp(-((second - best) / .12) ** 2); pore = np.exp(-(best / .20) ** 2) * (rng.random((g, g))[cy, cx] > .35)
    soft = noise(3, 30, 1); h = (-crease * .00005 - pore * .00009 + soft * .00002)
    blotch = noise(2, 24, 1.1)
    c = 1 + .05 * blotch - .13 * pore - .05 * crease
    put(7, "skin", np.dstack([c * (1 + .02 * blotch), c * (1 - .03 * blotch), c * (1 - .03 * blotch)]), h, m, np.clip(1 - .5 * pore - .2 * crease, 0, 1), np.clip(.5 + .12 * soft * .5 + .12 * pore, .2, .9))

def speck():
    def even(x): r = np.argsort(np.argsort(x.ravel())).reshape(x.shape) / x.size; return .5 + (r - .5) * .9
    a = even(noise(3, 14, 1.0) + .35 * noise(14, 80, .8)); b = even(noise(14, 90, .7)); h = noise(9, 26, .6); gx = np.roll(h, -1, 1) - np.roll(h, 1, 1); gy = np.roll(h, -1, 0) - np.roll(h, 1, 0); k = .16 / gx.std()
    save("9-noise-shape", np.dstack([np.clip(-gx * k, -1, 1) * .5 + .5, np.clip(-gy * k, -1, 1) * .5 + .5, a, b])); print("noise", a.mean(), b.std())

todo = sys.argv[sys.argv.index("--") + 1:] or ["0", "1", "2", "3", "4", "5", "6", "7", "8"]
for t in todo:
    {"0": lambda: scan(0, "wool", "wool", .27, .9, 1.3), "1": lambda: scan(1, "linen", "cloth", .27, .9, 1.3), "2": lambda: scan(2, "leather", "leather", .4, 1.1, 1.4),
     "3": lambda: fur(3, "fur", .16, True), "4": steel, "5": mail, "6": lambda: scan(6, "wood", "beam", .5, 1, 1.2), "7": pores, "9": speck, "8": lambda: fur(8, "strand", .10, False)}[t]()
