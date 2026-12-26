import sys, struct, os
import numpy as np

def read(path):
    b = open(path, "rb").read()
    assert b[:4] == b"RIFF", path
    i, fmt, data = 12, None, None
    while i + 8 <= len(b):
        k, n = b[i:i + 4], struct.unpack("<I", b[i + 4:i + 8])[0]
        if k == b"fmt ": fmt = struct.unpack("<HHIIHH", b[i + 8:i + 24])
        if k == b"data": data = b[i + 8:i + 8 + n]
        i += 8 + n + (n & 1)
    kind, ch, rate, _, _, bits = fmt
    x = np.frombuffer(data[:len(data) // (bits // 8 * ch) * (bits // 8 * ch)], {32: "<f4", 16: "<i2"}[bits]).astype(np.float64)
    if bits == 16: x = x / 32768
    return rate, x.reshape(-1, ch)

db = lambda v: 20 * np.log10(np.maximum(v, 1e-9))

def bands(m, rate):
    n = 4096
    w = np.hanning(n)
    f = [np.abs(np.fft.rfft(m[i:i + n] * w)) ** 2 for i in range(0, len(m) - n, n // 2)]
    p = np.mean(f, 0)
    q = np.fft.rfftfreq(n, 1 / rate)
    t = p.sum() + 1e-20
    return [100 * p[(q >= a) & (q < b)].sum() / t for a, b in [(0, 150), (150, 1000), (1000, 5000), (5000, 24000)]]

def clicks(x, rate):
    out = []
    for c in range(x.shape[1]):
        d = np.abs(np.diff(x[:, c], 2))
        n = 960
        k = len(d) // n * n
        around = np.sqrt(np.mean(d[:k].reshape(-1, n) ** 2, 1))
        smooth = np.maximum.reduce([around, np.roll(around, 1), np.roll(around, -1)])
        peak = d[:k].reshape(-1, n).max(1)
        hit = np.where((peak > 14 * smooth) & (peak > 0.02))[0]
        out += [(h * n / rate, c, peak[h]) for h in hit]
    return sorted(out)

def repeats(m, rate, longest=60):
    m = m[:rate * longest]
    n = 480
    k = len(m) // n * n
    s = np.abs(np.fft.rfft(m[:k].reshape(-1, n) * np.hanning(n), axis=1))[:, 2:60]
    s = np.log(s + 1e-5)
    s = s - s.mean(0)
    s /= np.sqrt((s ** 2).sum(1, keepdims=True)) + 1e-9
    best = []
    for lag in range(20, len(s) - 100):
        v = (s[lag:] * s[:-lag]).sum(1)
        r = np.convolve(v, np.ones(40) / 40, "valid")
        j = int(r.argmax())
        best.append((r[j], lag * n / rate, j * n / rate))
    return sorted(best, reverse=True)[:1]

def main(folder):
    rows = {}
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".wav"): continue
        rate, x = read(os.path.join(folder, name))
        m = x.mean(1)
        rms, peak = np.sqrt((x ** 2).mean()), np.abs(x).max()
        clip = int((np.abs(x) >= 0.999).sum())
        side = db(np.sqrt((x[:, 1] ** 2).mean())) - db(np.sqrt((x[:, 0] ** 2).mean()))
        dc = np.abs(x.mean(0)).max()
        k = clicks(x, rate)
        b = bands(m, rate)
        e = m[:len(m) // (rate // 4) * (rate // 4)].reshape(-1, rate // 4)
        lv = db(np.sqrt((e ** 2).mean(1)))
        quiet = int((np.sqrt((e ** 2).mean(1)) < 1e-5).sum())
        r = repeats(m, rate) if len(m) > rate * 8 else []
        rows[name] = (rms, side)
        print(f"{name:18s} level {db(rms):6.1f} dB peak {db(peak):6.1f} dB clipped {clip:4d} right-left {side:+5.1f} dB dc {dc:.4f} "
              f"bands low/mid/high/top {b[0]:3.0f}/{b[1]:3.0f}/{b[2]:3.0f}/{b[3]:3.0f}% quarter-seconds {lv.min():.0f}..{lv.max():.0f} dB, biggest step {np.abs(np.diff(lv)).max():.0f} dB, silent {quiet} "
              f"clicks {len(k)} {[f'{t:.2f}s' for t, _, _ in k[:6]]}" + (f" closest repeat {r[0][0]:.2f} after {r[0][1]:.2f}s at {r[0][2]:.2f}s" if r else ""))
    if "zoom.wav" in rows:
        rate, x = read(os.path.join(folder, "zoom.wav"))
        m = x.mean(1)
        n = rate
        print("zoom, dB each second:", " ".join(f"{db(np.sqrt((m[i:i + n] ** 2).mean())):.0f}" for i in range(0, len(m) - n + 1, n)))

main(sys.argv[1])
