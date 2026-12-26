#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>
using namespace std;
struct V { double x, y, z; };
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator*(V a, double s) { return {a.x * s, a.y * s, a.z * s}; }
static double dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static double nearest(V p, V a, V b, V c) {
    V ab = b - a, ac = c - a, ap = p - a;
    double d1 = dot(ab, ap), d2 = dot(ac, ap);
    auto far = [&](V q) { V d = p - q; return sqrt(dot(d, d)); };
    if (d1 <= 0 && d2 <= 0) return far(a);
    V bp = p - b; double d3 = dot(ab, bp), d4 = dot(ac, bp);
    if (d3 >= 0 && d4 <= d3) return far(b);
    double vc = d1 * d4 - d3 * d2;
    if (vc <= 0 && d1 >= 0 && d3 <= 0) return far(a + ab * (d1 / (d1 - d3)));
    V cp = p - c; double d5 = dot(ab, cp), d6 = dot(ac, cp);
    if (d6 >= 0 && d5 <= d6) return far(c);
    double vb = d5 * d2 - d1 * d6;
    if (vb <= 0 && d2 >= 0 && d6 <= 0) return far(a + ac * (d2 / (d2 - d6)));
    double va = d3 * d6 - d5 * d4;
    if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) return far(b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))));
    double s = va + vb + vc; if (s == 0) return far(a);
    return far(a + ab * (vb / s) + ac * (vc / s));
}
int main(int n, char **v) {
    if (n < 2) return 64;
    FILE *f = fopen(v[1], "rb"); char m[4]; uint32_t c[2];
    if (!f || fread(m, 1, 4, f) != 4 || fread(c, 4, 2, f) != 2) return 1;
    vector<V> p(c[0]); vector<int32_t> t(3 * size_t(c[1])); vector<uint8_t> kind(c[1]);
    if (fread(p.data(), 24, c[0], f) != c[0] || fread(t.data(), 12, c[1], f) != c[1] || fread(kind.data(), 1, c[1], f) != c[1]) return 1;
    fclose(f);
    const bool cut = n == 8;
    V low{1e9, 1e9, 1e9}, high{-1e9, -1e9, -1e9};
    if (cut) {
        double x0 = atof(v[2]), x1 = atof(v[3]), y0 = atof(v[4]), y1 = atof(v[5]), z0 = atof(v[6]), z1 = atof(v[7]);
        size_t left = 0;
        low.x = x0; high.x = x1; low.y = y0; high.y = y1; low.z = z0; high.z = z1;
        for (size_t i = 0; i < c[1]; i++) {
            V a = p[t[3 * i]], b = p[t[3 * i + 1]], d = p[t[3 * i + 2]];
            if (max({a.x, b.x, d.x}) < x0 || min({a.x, b.x, d.x}) > x1 || max({a.y, b.y, d.y}) < y0 || min({a.y, b.y, d.y}) > y1 || max({a.z, b.z, d.z}) < z0 || min({a.z, b.z, d.z}) > z1) continue;
            for (int k = 0; k < 3; k++) t[3 * left + k] = t[3 * i + k];
            kind[left++] = kind[i];
        }
        c[1] = left; t.resize(3 * left); t.shrink_to_fit(); kind.resize(left); kind.shrink_to_fit();
        vector<int32_t> to(c[0], -1); vector<V> q;
        for (auto &k : t) { if (to[k] < 0) { to[k] = q.size(); q.push_back(p[k]); } k = to[k]; }
        p.swap(q); q = {}; p.shrink_to_fit();
    }
    V lo{0, 0, 0}, hi{0, 0, 0};
    int X = 0, Y = 0, Z = 0;
    vector<uint32_t> start, list;
    auto answer = [&](const char *from_, const char *to_) -> int {
    FILE *f = fopen(from_, "rb"); if (!f) return 1; fseek(f, 0, SEEK_END); size_t count = ftell(f) / 56; rewind(f);
    vector<double> in(count * 7); if (fread(in.data(), 56, count, f) != count) return 1; fclose(f);
    V was = low, had = high;
    if (!cut) for (size_t i = 0; i < count; i++) {
        double *q = &in[i * 7];
        for (int s = 0; s < 2; s++) {
            double l = s * q[6]; V a{q[0] + q[3] * l, q[1] + q[4] * l, q[2] + q[5] * l};
            low = {min(low.x, a.x), min(low.y, a.y), min(low.z, a.z)}; high = {max(high.x, a.x), max(high.y, a.y), max(high.z, a.z)};
        }
    }
    if (low.x < was.x || low.y < was.y || low.z < was.z || high.x > had.x || high.y > had.y || high.z > had.z || start.empty()) {
    low = low - V{4, 4, 4}; high = high + V{4, 4, 4};
    lo = low - V{2, 2, 2}; hi = high + V{2, 2, 2};
    X = int(hi.x - lo.x) + 1; Y = int(hi.y - lo.y) + 1; Z = int(hi.z - lo.z) + 1;
    start.assign(size_t(X) * Y * Z + 1, 0); list.clear();
    for (int pass = 0; pass < 2; pass++) {
        for (uint32_t i = 0; i < c[1]; i++) {
            V a = p[t[3 * i]], b = p[t[3 * i + 1]], d = p[t[3 * i + 2]];
            int x0 = floor(min({a.x, b.x, d.x}) - lo.x), x1 = floor(max({a.x, b.x, d.x}) - lo.x), y0 = floor(min({a.y, b.y, d.y}) - lo.y), y1 = floor(max({a.y, b.y, d.y}) - lo.y), z0 = floor(min({a.z, b.z, d.z}) - lo.z), z1 = floor(max({a.z, b.z, d.z}) - lo.z);
            V side = cross(b - a, d - a); double size = fabs(side.x) + fabs(side.y) + fabs(side.z), most = 0.5 * size * 1.0001 + 1e-9 + 1e-6 * size;
            int l[3] = {max(0, x0), max(0, y0), max(0, z0)}, h[3] = {min(X - 1, x1), min(Y - 1, y1), min(Z - 1, z1)};
            double w[3] = {side.x, side.y, side.z}, o[3] = {a.x - lo.x - 0.5, a.y - lo.y - 0.5, a.z - lo.z - 0.5};
            int k = fabs(w[0]) >= fabs(w[1]) ? (fabs(w[0]) >= fabs(w[2]) ? 0 : 2) : (fabs(w[1]) >= fabs(w[2]) ? 1 : 2), e = (k + 1) % 3, g = (k + 2) % 3, at[3];
            for (at[e] = l[e]; at[e] <= h[e]; at[e]++) for (at[g] = l[g]; at[g] <= h[g]; at[g]++) {
                int from = l[k], to = h[k];
                if (w[k] != 0) {
                    double mid = o[k] - (w[e] * (at[e] - o[e]) + w[g] * (at[g] - o[g])) / w[k], wide = most / fabs(w[k]);
                    if (mid + wide < from - 1 || mid - wide > to + 1) continue;
                    from = max(from, int(ceil(mid - wide - 1e-6))); to = min(to, int(floor(mid + wide + 1e-6)));
                }
                for (at[k] = from; at[k] <= to; at[k]++) {
                    size_t c = (size_t(at[0]) * Y + at[1]) * Z + at[2];
                    if (pass) list[start[c]++] = i; else start[c + 1]++;
                }
            }
        }
        if (!pass) { for (size_t k = 1; k < start.size(); k++) start[k] += start[k - 1]; list.resize(start.back()); }
    }
    for (size_t k = start.size() - 1; k > 0; k--) start[k] = start[k - 1];
    start[0] = 0;
    }
    vector<double> out(count * 5);
    auto work = [&](size_t from, size_t to) {
        for (size_t i = from; i < to; i++) {
            double *q = &in[i * 7], *r = &out[i * 5]; V o{q[0], q[1], q[2]}, d{q[3], q[4], q[5]}; double best = q[6]; int64_t who = -1;
            auto cell = [&](int x, int y, int z, auto body) { if (x < 0 || y < 0 || z < 0 || x >= X || y >= Y || z >= Z) return; size_t k = (size_t(x) * Y + y) * Z + z; for (uint32_t j = start[k]; j < start[k + 1]; j++) body(list[j]); };
            if (dot(d, d) == 0) {
                double e = best;
                for (int x = floor(o.x - e - lo.x); x <= floor(o.x + e - lo.x); x++) for (int y = floor(o.y - e - lo.y); y <= floor(o.y + e - lo.y); y++) for (int z = floor(o.z - e - lo.z); z <= floor(o.z + e - lo.z); z++)
                    cell(x, y, z, [&](uint32_t j) { double g = nearest(o, p[t[3 * j]], p[t[3 * j + 1]], p[t[3 * j + 2]]); if (g < best) { best = g; who = j; } });
            } else {
                double u[3] = {o.x - lo.x, o.y - lo.y, o.z - lo.z}, w[3] = {d.x, d.y, d.z}, next[3], step[3]; int g[3], s[3];
                for (int a = 0; a < 3; a++) { g[a] = floor(u[a]); s[a] = w[a] > 0 ? 1 : -1; step[a] = w[a] == 0 ? 1e18 : fabs(1 / w[a]); next[a] = w[a] == 0 ? 1e18 : ((w[a] > 0 ? g[a] + 1 - u[a] : u[a] - g[a]) * step[a]); }
                double at = 0;
                while (at <= best) {
                    cell(g[0], g[1], g[2], [&](uint32_t j) {
                        V a = p[t[3 * j]], e1 = p[t[3 * j + 1]] - a, e2 = p[t[3 * j + 2]] - a, h = cross(d, e2); double det = dot(e1, h); if (fabs(det) < 1e-14) return;
                        V k = o - a; double uu = dot(k, h) / det; if (uu < -1e-9 || uu > 1 + 1e-9) return;
                        V l = cross(k, e1); double vv = dot(d, l) / det; if (vv < -1e-9 || uu + vv > 1 + 1e-9) return;
                        double x = dot(e2, l) / det; if (x > 1e-7 && x < best) { best = x; who = j; } });
                    int a = next[0] < next[1] ? (next[0] < next[2] ? 0 : 2) : (next[1] < next[2] ? 1 : 2);
                    at = next[a]; next[a] += step[a]; g[a] += s[a];
                }
            }
            r[0] = who < 0 ? 99 : best; r[1] = r[2] = r[3] = 0; r[4] = -1;
            if (who >= 0) { V a = p[t[3 * who]], k = cross(p[t[3 * who + 1]] - a, p[t[3 * who + 2]] - a); double l = sqrt(dot(k, k)) + 1e-30; r[1] = k.x / l; r[2] = k.y / l; r[3] = k.z / l; r[4] = kind[who]; }
        }
    };
    vector<thread> crew; int many = 4;
    for (int k = 0; k < many; k++) crew.emplace_back(work, count * k / many, count * (k + 1) / many);
    for (auto &k : crew) k.join();
    f = fopen(to_, "wb"); if (!f) return 1; fwrite(out.data(), 40, count, f); fclose(f);
    return 0;
    };
    if (n == 4) return answer(v[2], v[3]);
    char a[4096], b[4096];
    while (scanf("%4095s %4095s", a, b) == 2) { int bad = answer(a, b); printf("%d\n", bad); fflush(stdout); if (bad) return bad; }
}
