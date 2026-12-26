#include <cstdio>
#include <cstdint>
#include <cmath>
#include <vector>
#include <algorithm>
using namespace std;
int main(int c, char** v) {
    if (c < 3) { puts("drape mesh.vmsh out.f32"); return 1; }
    FILE* f = fopen(v[1], "rb"); char m[4]; uint32_t n, t; if (!f || fread(m, 1, 4, f) != 4 || fread(&n, 4, 1, f) != 1 || fread(&t, 4, 1, f) != 1) return 1;
    vector<double> p(3 * (size_t)n); vector<int32_t> q(3 * (size_t)t); vector<uint8_t> k(t); if (fread(p.data(), 24, n, f) != n || fread(q.data(), 12, t, f) != t || fread(k.data(), 1, t, f) != t) return 1; fclose(f);
    const int W = 2049, H = 2305; const double S = 0.25, X = -256, Z = -312; vector<float> h((size_t)W * H, NAN); vector<uint8_t> w((size_t)W * H, 254);
    for (size_t i = 0; i < t; i++) {
        if (k[i] == 255) continue;
        const double *a = &p[3 * (size_t)q[3 * i]], *b = &p[3 * (size_t)q[3 * i + 1]], *d = &p[3 * (size_t)q[3 * i + 2]]; double e = (b[0] - a[0]) * (d[2] - a[2]) - (d[0] - a[0]) * (b[2] - a[2]); if (fabs(e) < 1e-12) continue;
        int x0 = max(0.0, ceil((min({a[0], b[0], d[0]}) - X) / S)), x1 = min(W - 1.0, floor((max({a[0], b[0], d[0]}) - X) / S)), z0 = max(0.0, ceil((min({a[2], b[2], d[2]}) - Z) / S)), z1 = min(H - 1.0, floor((max({a[2], b[2], d[2]}) - Z) / S));
        for (int z = z0; z <= z1; z++) for (int x = x0; x <= x1; x++) {
            double px = X + x * S - a[0], pz = Z + z * S - a[2], u = (px * (d[2] - a[2]) - (d[0] - a[0]) * pz) / e, r = ((b[0] - a[0]) * pz - px * (b[2] - a[2])) / e; if (u < -1e-9 || r < -1e-9 || u + r > 1 + 1e-9) continue;
            float y = a[1] + u * (b[1] - a[1]) + r * (d[1] - a[1]); size_t j = (size_t)z * W + x; if (!(h[j] >= y)) h[j] = y, w[j] = k[i];
        }
    }
    f = fopen(v[2], "wb"); fwrite(h.data(), 4, h.size(), f); fwrite(w.data(), 1, w.size(), f); fclose(f); size_t s = 0; for (auto g : w) s += g < 18; printf("%zu of %zu places are open ground\n", s, w.size());
}
