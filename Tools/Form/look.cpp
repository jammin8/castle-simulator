#include "mesh.hpp"
#include <atomic>
struct View { string name; V3 eye, aim; double lens; };
struct Image { int w, h; vector<float> z; vector<int> id; Image(int a, int b) : w(a), h(b), z(size_t(a) * b, 1e30f), id(size_t(a) * b, -1) {} };
struct P2 { double x, y, z; };
static void fill(Image& im, const P2& a, const P2& b, const P2& c, int id, int y0, int y1, bool persp) {
    double area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x); if (std::fabs(area) < 1e-9) return;
    int lx = max(0, (int)std::ceil(min(a.x, min(b.x, c.x)) - 0.5)), hx = min(im.w - 1, (int)std::floor(max(a.x, max(b.x, c.x)) - 0.5)), ly = max(y0, (int)std::ceil(min(a.y, min(b.y, c.y)) - 0.5)), hy = min(y1 - 1, (int)std::floor(max(a.y, max(b.y, c.y)) - 0.5));
    double za = persp ? 1 / a.z : a.z, zb = persp ? 1 / b.z : b.z, zc = persp ? 1 / c.z : c.z;
    for (int y = ly; y <= hy; y++) for (int x = lx; x <= hx; x++) {
        double px = x + 0.5, py = y + 0.5, u = ((b.x - px) * (c.y - py) - (b.y - py) * (c.x - px)) / area, v = ((c.x - px) * (a.y - py) - (c.y - py) * (a.x - px)) / area, w = 1 - u - v;
        if (u < 0 || v < 0 || w < 0) continue;
        double q = u * za + v * zb + w * zc; float z = persp ? 1 / q : q; size_t k = size_t(y) * im.w + x;
        if (z < im.z[k]) { im.z[k] = z; im.id[k] = id; }
    }
}
struct Eye { V3 at, x, y, z; double k; int w, h;
    Eye(const View& v, int W, int H) : at(v.eye), w(W), h(H) { z = unit(v.aim - v.eye); x = unit(cross(z, {0, 1, 0})); y = cross(x, z); k = H / 2.0 / std::tan(v.lens * M_PI / 360); }
    V3 local(V3 p) const { V3 d = p - at; return {dot(d, x), dot(d, y), dot(d, z)}; }
    P2 flat(V3 l) const { return {w / 2.0 + k * l.x / l.z, h / 2.0 - k * l.y / l.z, l.z}; }
};
static void draw(Image& im, const Mesh& m, const Eye& e) {
    vector<V3> l(m.p.size()); parallel(l.size(), [&](size_t a, size_t b) { for (size_t i = a; i < b; i++) l[i] = e.local(m.p[i]); });
    int bands = threadsWanted() * 4; vector<std::thread> pool; std::atomic<int> next{0};
    for (int t = 0; t < threadsWanted(); t++) pool.emplace_back([&] { for (int b; (b = next++) < bands;) { int y0 = im.h * b / bands, y1 = im.h * (b + 1) / bands;
        for (size_t f = 0; f < m.faces(); f++) { if (m.kind[f] == 255) continue; V3 q[4], p[3] = {l[m.org[3 * f]], l[m.org[3 * f + 1]], l[m.org[3 * f + 2]]}; const double near = 0.08; int n = 0;
            if (p[0].z < near && p[1].z < near && p[2].z < near) continue;
            for (int i = 0; i < 3; i++) { V3 a = p[i], c = p[(i + 1) % 3]; if (a.z >= near) q[n++] = a; if ((a.z >= near) != (c.z >= near)) q[n++] = a + (c - a) * ((near - a.z) / (c.z - a.z)); }
            P2 s[4]; double lo = 1e9, hi = -1e9; for (int i = 0; i < n; i++) { s[i] = e.flat(q[i]); lo = min(lo, s[i].y); hi = max(hi, s[i].y); } if (hi < y0 || lo > y1) continue;
            for (int i = 2; i < n; i++) fill(im, s[0], s[i - 1], s[i], f, y0, y1, true); } } });
    for (auto& t : pool) t.join();
}
int main(int argc, char** argv) {
    Mesh m; m.load(argv[1]); string out = argv[2], style = argv[3]; double side = atof(argv[4]); int W = atoi(argv[5]), H = atoi(argv[6]); vector<View> views;
    for (int k = 7; k + 7 < argc; k += 8) views.push_back({argv[k], {atof(argv[k + 1]), atof(argv[k + 2]), atof(argv[k + 3])}, {atof(argv[k + 4]), atof(argv[k + 5]), atof(argv[k + 6])}, atof(argv[k + 7])});
    vector<V3> fn(m.faces()), vn(m.p.size()); for (size_t f = 0; f < m.faces(); f++) { V3 a = m.faceArea(f); if (m.kind[f] != 255) for (int i = 0; i < 3; i++) vn[m.org[3 * f + i]] = vn[m.org[3 * f + i]] + a; fn[f] = unit(a); } for (auto& n : vn) n = unit(n);
    vector<int> first(m.p.size() + 1), at(m.org.size()); for (int v : m.org) first[v + 1]++; for (size_t i = 0; i < m.p.size(); i++) first[i + 1] += first[i]; { vector<int> c = first; for (size_t h = 0; h < m.org.size(); h++) at[c[m.org[h]]++] = h / 3; }
    auto corner = [&](int f, int v) { V3 n{}; for (int i = first[v]; i < first[v + 1]; i++) if (m.kind[at[i]] != 255 && dot(fn[at[i]], fn[f]) > 0.8) { V3 a = m.faceArea(at[i]); double l = len(a); if (l > 1e-12) n = n + a * (1 / std::sqrt(l)); } return unit(n); };
    double az = side * 0.95; V3 sun = unit({std::sin(az) * 0.82, std::tan(35 * M_PI / 180), std::cos(az) * 0.82});
    V3 sx = unit(cross({0, 1, 0}, sun)), sy = cross(sun, sx);
    for (auto& v : views) {
        int S = 2; Eye e(v, W * S, H * S); Image im(W * S, H * S); draw(im, m, e);
        bool wire = style == "wire"; int N = 4096; double reach = clampd(len(v.aim - v.eye) * 1.3, 40, 700); V3 mid = v.aim + (v.eye - v.aim) * 0.35; Image sh(N, N);
        if (!wire) { vector<P2> s(m.p.size()); parallel(s.size(), [&](size_t a, size_t b) { for (size_t i = a; i < b; i++) { V3 d = m.p[i] - mid; s[i] = {N * (0.5 + dot(d, sx) / (2 * reach)), N * (0.5 - dot(d, sy) / (2 * reach)), -dot(d, sun)}; } });
            vector<std::thread> pool; int T = threadsWanted(); for (int t = 0; t < T; t++) pool.emplace_back([&, t] { int y0 = N * t / T, y1 = N * (t + 1) / T; for (size_t f = 0; f < m.faces(); f++) if (m.kind[f] != 255) { P2 &a = s[m.org[3 * f]], &b = s[m.org[3 * f + 1]], &c = s[m.org[3 * f + 2]]; if (max(a.y, max(b.y, c.y)) < y0 || min(a.y, min(b.y, c.y)) > y1) continue; fill(sh, a, b, c, f, y0, y1, false); } }); for (auto& t : pool) t.join(); }
        vector<float> tone(im.z.size());
        parallel(im.h, [&](size_t ya, size_t yb) { for (size_t y = ya; y < yb; y++) for (int x = 0; x < im.w; x++) {
            size_t k = y * im.w + x; int f = im.id[k]; if (f < 0) { tone[k] = 0.90 - 0.10 * y / im.h; continue; }
            double z = im.z[k]; V3 dir = e.z + e.x * ((x + 0.5 - e.w / 2.0) / e.k) + e.y * ((e.h / 2.0 - y - 0.5) / e.k), p = e.at + dir * z;
            const V3 &a = m.p[m.org[3 * f]], &b = m.p[m.org[3 * f + 1]], &c = m.p[m.org[3 * f + 2]]; V3 n = fn[f]; double A = dot(cross(b - a, c - a), n);
            double u = clampd(dot(cross(c - b, p - b), n) / A, 0, 1), w = clampd(dot(cross(a - c, p - c), n) / A, 0, 1); if (!wire) n = unit(corner(f, m.org[3 * f]) * u + corner(f, m.org[3 * f + 1]) * w + corner(f, m.org[3 * f + 2]) * max(0.0, 1 - u - w));
            double haze = 1 - std::exp(-z / 5200);
            if (wire) {
                P2 q[3] = {e.flat(e.local(a)), e.flat(e.local(b)), e.flat(e.local(c))}; double best = 1e9, big = 0; if (e.local(a).z < 0.08 || e.local(b).z < 0.08 || e.local(c).z < 0.08) best = 9;
                else for (int i = 0; i < 3; i++) { P2 g = q[i], h = q[(i + 1) % 3]; double dx = h.x - g.x, dy = h.y - g.y, l = std::hypot(dx, dy); big = max(big, l); if (l > 1e-6) best = min(best, std::fabs((x + 0.5 - g.x) * dy - (y + 0.5 - g.y) * dx) / l); }
                double line = clampd(1.35 - best, 0, 1) * clampd(big / 9, 0.12, 1); tone[k] = mix(mix(0.93, 0.14, line * (m.kind[f] >= 18 ? 1 : 0.8)), 0.9, haze * 0.8); continue;
            }
            double lit = max(0.0, dot(n, sun)); V3 d = p + n * (0.05 + z * 0.0012) - mid; double tx = N * (0.5 + dot(d, sx) / (2 * reach)), ty = N * (0.5 - dot(d, sy) / (2 * reach)), tz = -dot(d, sun), open = 0; int cnt = 0;
            if (tx > 3 && ty > 3 && tx < N - 4 && ty < N - 4) { for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { open += sh.z[size_t(int(ty) + j) * N + int(tx) + i] > tz - 0.02 - reach * 0.0006; cnt++; } open /= cnt; } else open = 1;
            double ao = 0, wsum = 0; double r = clampd(e.k * 1.6 / z, 6, 90); uint32_t seed = uint32_t(x * 7919 + y * 104729); seed = (seed ^ (seed >> 13)) * 1274126177u; double turn = (seed >> 16) / 65536.0 * 6.283;
            for (int i = 0; i < 20; i++) { double t = (i + 0.5) / 20, an = turn + i * 2.39996, rr = r * std::sqrt(t); int X = x + rr * std::cos(an), Y = y + rr * std::sin(an); if (X < 0 || Y < 0 || X >= im.w || Y >= im.h) continue; float zz = im.z[size_t(Y) * im.w + X]; if (zz > 1e29) { wsum++; continue; } V3 o = e.at + (e.z + e.x * ((X + 0.5 - e.w / 2.0) / e.k) + e.y * ((e.h / 2.0 - Y - 0.5) / e.k)) * zz - p; double l = len(o); wsum++; ao += clampd(dot(o, n) / (l + 1e-6) - 0.08, 0, 1) * clampd(1.6 - l / (r * z / e.k * 1.2), 0, 1); }
            double sky = (0.55 + 0.45 * n.y) * clampd(1 - 1.7 * ao / max(1.0, wsum), 0.15, 1); double t = 0.62 * (0.46 * sky + 0.80 * lit * open);
            tone[k] = mix(std::pow(t, 1 / 1.75), 0.86, haze);
        } });
        FILE* o = fopen((out + "/" + v.name + ".pgm").c_str(), "wb"); fprintf(o, "P5 %d %d 255\n", W, H); for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { double t = 0; for (int j = 0; j < S; j++) for (int i = 0; i < S; i++) t += tone[size_t(y * S + j) * im.w + x * S + i]; fputc(int(clampd(t / (S * S), 0, 1) * 255 + 0.5), o); } fclose(o);
    }
}
