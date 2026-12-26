#include <cstdint>
#include <cstdio>
#include <cmath>
#include <string>
#include <vector>
#include <algorithm>
using namespace std;
int main(int c, char** v) {
    string d = v[1], o = v[2]; FILE* f = fopen((d + "/world.vmsh").c_str(), "rb"); char m[4]; uint32_t n[2];
    if (!f || fread(m, 1, 4, f) != 4 || fread(n, 4, 2, f) != 2) return 1;
    vector<double> p(size_t(n[0]) * 3); vector<int32_t> t(size_t(n[1]) * 3), g(n[1]); vector<uint8_t> k(n[1]);
    if (fread(p.data(), 8, p.size(), f) != p.size() || fread(t.data(), 4, t.size(), f) != t.size() || fread(k.data(), 1, k.size(), f) != k.size() || fread(g.data(), 4, g.size(), f) != g.size()) return 2;
    fclose(f); const int W = 2049, H = 2305; vector<float> top(size_t(W) * H, -1e9f); vector<int32_t> tag(size_t(W) * H, -1);
    for (size_t i = 0; i < n[1]; i++) {
        if (k[i] == 255) continue;
        double x[3], y[3], z[3]; for (int j = 0; j < 3; j++) { size_t q = size_t(t[i * 3 + j]) * 3; x[j] = (p[q] + 256) * 4; y[j] = p[q + 1]; z[j] = (p[q + 2] + 312) * 4; }
        int a = max(0, int(ceil(min({x[0], x[1], x[2]})))), b = min(W - 1, int(floor(max({x[0], x[1], x[2]})))), e = max(0, int(ceil(min({z[0], z[1], z[2]})))), h = min(H - 1, int(floor(max({z[0], z[1], z[2]}))));
        double s = (z[1] - z[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (z[0] - z[2]); if (fabs(s) < 1e-12) continue;
        for (int r = e; r <= h; r++) for (int q = a; q <= b; q++) {
            double u = ((z[1] - z[2]) * (q - x[2]) + (x[2] - x[1]) * (r - z[2])) / s, w = ((z[2] - z[0]) * (q - x[2]) + (x[0] - x[2]) * (r - z[2])) / s, l = 1 - u - w;
            if (u < -1e-9 || w < -1e-9 || l < -1e-9) continue; float yy = float(u * y[0] + w * y[1] + l * y[2]); size_t at = size_t(r) * W + q; if (yy > top[at]) { top[at] = yy; tag[at] = g[i]; }
        }
    }
    size_t none = 0; for (float q : top) none += q < -1e8f; printf("cells without a surface %zu\n", none);
    f = fopen((o + "/meshtop.f32").c_str(), "wb"); fwrite(top.data(), 4, top.size(), f); fclose(f); f = fopen((o + "/meshtag.i32").c_str(), "wb"); fwrite(tag.data(), 4, tag.size(), f); fclose(f);
}
