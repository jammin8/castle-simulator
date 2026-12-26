import struct, sys, zlib
import numpy as np

def picture(path):
    raw = open(path, 'rb').read()
    at, body = 8, b''
    while at < len(raw):
        n, kind = struct.unpack('>I4s', raw[at:at + 8])
        part = raw[at + 8:at + 8 + n]
        if kind == b'IHDR': wide, high, bits, form = struct.unpack('>IIBB', part[:10])
        if kind == b'IDAT': body += part
        at += 12 + n
    each = {2: 3, 6: 4, 0: 1}[form] * bits // 8
    data = np.frombuffer(zlib.decompress(body), np.uint8).reshape(high, 1 + wide * each)
    out = np.zeros((high, wide * each), np.uint8)
    last = np.zeros(wide * each, np.int32)
    for y in range(high):
        f, line = data[y, 0], data[y, 1:].astype(np.int32)
        if f == 0: now = line
        elif f == 2: now = (line + last) & 255
        elif f == 1:
            now = line.reshape(wide, each).cumsum(0).reshape(-1) & 255
        else:
            now = line.tolist(); up = last.tolist()
            for i in range(wide * each):
                a = now[i - each] if i >= each else 0
                b = up[i]
                if f == 3: now[i] = (now[i] + (a + b >> 1)) & 255
                else:
                    c = up[i - each] if i >= each else 0
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    now[i] = (now[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
            now = np.array(now, np.int32)
        out[y] = now
        last = now
    big = out.reshape(high, wide, each)
    if bits == 16: big = big[:, :, ::2]
    return big[:, :, :3]

def linear(v):
    v = v / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)

def code(v):
    v = np.clip(v, 0, 1)
    return 255 * np.where(v <= 0.0031308, v * 12.92, 1.055 * v ** (1 / 2.4) - 0.055)

def lens(v):
    v = v * np.clip(v / 0.16, 0.05, 3) ** 0.16
    toe = v * v * 1.01 / (v + 0.0075)
    room, w = 0.5, 31.0
    x = np.maximum(0, toe - 0.5) / room
    return np.minimum(toe, 0.5) + room * np.minimum(1, x * (1 + x / w / w) / (1 + x))

def limit(veil, share):
    p = np.geomspace(1e-5, 0.2, 40000)
    a, b = lens(veil + p), lens(veil + p * (1 - share))
    bad = np.abs(code(a * 4) - code(b * 4)) > 1
    return p[np.argmax(bad)] if bad.any() else p[-1]

print('LIMITS: highest surface light x gain at which removing a share of it changes the 4x picture by at most 1 level')
print('%-26s' % 'light added in front' + ''.join('%12s' % s for s in ('gone 100%', 'flat 50%', 'grain 12%')))
for veil in (0, 0.0005, 0.001, 0.002, 0.004, 0.008, 0.016, 0.03):
    print('%-26.4f' % veil + ''.join('%12.5f' % limit(veil, s) for s in (1, 0.5, 0.12)))

if sys.argv[1] == 'pair':
    a, b = (linear(picture(p).astype(np.float64)) for p in sys.argv[2:4])
    d = np.abs(code(a * 4) - code(b * 4)).max(2)
    print('pixels that differ by more than 1 level at 4x: %d of %d, worst %.1f levels' % ((d > 1.001).sum(), d.size, d.max()))
    sys.exit((d > 1.001).any())

print()
print('PICTURES: share of 16x16 squares whose brightest pixels stay under the limit, if scene light were 1, 1/2 and 1/4 of today')
print('%-10s%8s%8s%8s' % ('view', 'p10', 'p50', 'p90') + ''.join(' | x%-4s%8s%8s%8s' % (s, '.0005', '.0013', '.0023') for s in (1, 0.5, 0.25)))
for path in sys.argv[1:]:
    y = linear(picture(path).astype(np.float64)) @ np.array([0.2126, 0.7152, 0.0722])
    h, w = y.shape[0] // 16 * 16, y.shape[1] // 16 * 16
    top = np.percentile(y[:h, :w].reshape(h // 16, 16, w // 16, 16).swapaxes(1, 2).reshape(-1, 256), 98, axis=1)
    print('%-10s%8.4f%8.4f%8.4f' % (path.split('/')[-1][:-4], *np.percentile(y, (10, 50, 90)))
          + ''.join(' |      ' + ''.join('%7.1f%%' % (100 * (top * s < q).mean()) for q in (0.0005, 0.0013, 0.0023)) for s in (1, 0.5, 0.25)))
