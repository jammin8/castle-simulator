#include "press.hpp"
int main(int c, char** v) {
    if (c < 6) { puts("skin <now> <bank> <kind 0-4> <places> <out.f32>"); return 64; }
    Relief r; r.jointed = true; r.load(v[1], v[2]); if (!r.ready || r.under.empty()) { puts("no bank"); return 1; }
    vector<float> h(1025u * 1153u); { std::ifstream f(string(v[1]) + "/inner.f32", std::ios::binary); f.read((char*)h.data(), h.size() * 4); if (!f) return 1; }
    auto spline = [](double a, double b, double p, double q, double t) { return (a * (1 - t) * (1 - t) * (1 - t) + b * (4 - 6 * t * t + 3 * t * t * t) + p * (1 + 3 * t + 3 * t * t - 3 * t * t * t) + q * t * t * t) / 6; };
    auto ground = [&](double x, double z) { double a = (x + 256) * 2, b = (z + 312) * 2; int i = a, j = b; double e[4]; for (int k = 0; k < 4; k++) { const float* q = &h[size_t(j + k - 1) * 1025 + i - 1]; e[k] = spline(q[0], q[1], q[2], q[3], a - i); } return spline(e[0], e[1], e[2], e[3], b - j); };
    int kind = atoi(v[3]), want = atoi(v[4]), got = 0; std::ofstream f(v[5], std::ios::binary); const int N = 160; const double S = 0.04;
    for (int t = 0; t < 400000 && got < want; t++) {
        double cx = -110 + 220 * ways::chance(t, 105), cz = -160 + 220 * ways::chance(t + 777777, 207), least = 1, steep = 0; bool ok = true;
        for (int a = -3; a <= 3 && ok; a++) for (int b = -3; b <= 3; b++) { double x = cx + a, z = cz + b, w = 0; for (int k = 0; k < 5; k++) w += r.grid(r.weight[k], x, z); double s = r.grid(r.weight[kind], x, z) / max(1e-9, w), share; r.used(x, z, 0.035, share); if (w < 0.02 || s < 0.7 || share > 0.02) { ok = false; break; } steep = max(steep, r.grid(r.slope, x, z)); }
        if (!ok || steep > (kind == 1 ? 0.5 : 1.0)) continue;
        double gx = (ground(cx + 3, cz) - ground(cx - 3, cz)) / 6, gz = (ground(cx, cz + 3) - ground(cx, cz - 3)) / 6, g2 = gx * gx + gz * gz, s = std::sqrt(1 + g2), g = std::sqrt(g2), ax = g > 1e-6 ? gx / g : 1, az = g > 1e-6 ? gz / g : 0;
        vector<float> o(2 * N * N); for (int j = 0; j < N; j++) for (int i = 0; i < N; i++) { double p = (i - N / 2) * S / s, q = (j - N / 2) * S, x = cx + ax * p - az * q, z = cz + az * p + ax * q, k = r.skin(x, z, 0.035), e = ground(x, z) - ground(cx, cz) - gx * (x - cx) - gz * (z - cz); o[j * N + i] = k; o[N * N + j * N + i] = k + e / s; }
        f.write((char*)o.data(), o.size() * 4); got++;
    }
    printf("%d places\n", got);
}
