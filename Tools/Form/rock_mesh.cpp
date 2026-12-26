#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <cmath>
#include <vector>
#include <array>
#include <unordered_map>
#include <queue>
#include <algorithm>
using namespace std;
typedef double D;
struct V3 { D x, y, z; };
static V3 operator-(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V3 operator+(V3 a, V3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V3 operator*(V3 a, D k) { return {a.x * k, a.y * k, a.z * k}; }
static D dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V3 cross(V3 a, V3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
struct Q { D a[10] = {0}; void plane(V3 n, D d, D w) { D v[4] = {n.x, n.y, n.z, d}; int k = 0; for (int i = 0; i < 4; i++) for (int j = i; j < 4; j++) a[k++] += w * v[i] * v[j]; } void add(const Q &o) { for (int i = 0; i < 10; i++) a[i] += o.a[i]; }
    D at(V3 p) const { return a[0] * p.x * p.x + 2 * a[1] * p.x * p.y + 2 * a[2] * p.x * p.z + 2 * a[3] * p.x + a[4] * p.y * p.y + 2 * a[5] * p.y * p.z + 2 * a[6] * p.y + a[7] * p.z * p.z + 2 * a[8] * p.z + a[9]; }
    bool best(V3 &o) const { D m[3][3] = {{a[0], a[1], a[2]}, {a[1], a[4], a[5]}, {a[2], a[5], a[7]}}; D t = a[0] + a[4] + a[7]; V3 r0{m[0][0], m[0][1], m[0][2]}, r1{m[1][0], m[1][1], m[1][2]}, r2{m[2][0], m[2][1], m[2][2]}; V3 c0 = cross(r1, r2), c1 = cross(r2, r0), c2 = cross(r0, r1); D det = dot(r0, c0); if (fabs(det) < 1e-4 * t * t * t) return false; V3 b{-a[3], -a[6], -a[8]}; o = (c0 * b.x + c1 * b.y + c2 * b.z) * (1 / det); return true; } };
int main(int n, char **v) {
    FILE *f = fopen(v[1], "rb"); int32_t d[3]; D m[12]; if (fread(d, 4, 3, f) != 3 || fread(m, 8, 12, f) != 12) return 1; size_t N = (size_t)d[0] * d[1] * d[2]; vector<float> g(N); if (fread(g.data(), 4, N, f) != N) return 1; fclose(f); size_t target = atol(v[3]); D limit = atof(v[4]);
    auto id = [&](int i, int j, int k) { return ((size_t)i * d[1] + j) * d[2] + k; }; auto pos = [&](size_t q) { D k = q % d[2], j = (q / d[2]) % d[1], i = q / d[2] / d[1]; return V3{m[0] * i + m[1] * j + m[2] * k + m[3], m[4] * i + m[5] * j + m[6] * k + m[7], m[8] * i + m[9] * j + m[10] * k + m[11]}; };
    vector<V3> P; vector<array<int, 3>> F; unordered_map<uint64_t, int> E; E.reserve(4000000); size_t off[8]; for (int b = 0; b < 8; b++) off[b] = id(b >> 2 & 1, b >> 1 & 1, b & 1); int code[8];
    auto cut = [&](size_t c, int a, int b) { if (a > b) swap(a, b); uint64_t key = (uint64_t)(c + off[a]) * 8 + (a ^ b); auto it = E.find(key); if (it != E.end()) return it->second; D x = g[c + off[a]] - .5, y = g[c + off[b]] - .5, t = min(.97, max(.03, x / (x - y))); V3 p = pos(c + off[a]), q = pos(c + off[b]); P.push_back(p + (q - p) * t); return E[key] = (int)P.size() - 1; };
    int tet[6][4] = {{0, 4, 6, 7}, {0, 6, 2, 7}, {0, 2, 3, 7}, {0, 3, 1, 7}, {0, 1, 5, 7}, {0, 5, 4, 7}};
    for (int i = 0; i + 1 < d[0]; i++) for (int j = 0; j + 1 < d[1]; j++) for (int k = 0; k + 1 < d[2]; k++) {
        size_t c = id(i, j, k); int s = 0; for (int b = 0; b < 8; b++) s += code[b] = g[c + off[b]] > .5f; if (s == 0 || s == 8) continue;
        for (auto &t : tet) { int in[4], ou[4], a = 0, b = 0; for (int q = 0; q < 4; q++) if (code[t[q]]) in[a++] = t[q]; else ou[b++] = t[q]; if (!a || !b) continue; V3 w = {0, 0, 0}; for (int q = 0; q < b; q++) w = w + pos(c + off[ou[q]]) * (1. / b); for (int q = 0; q < a; q++) w = w - pos(c + off[in[q]]) * (1. / a);
            auto put = [&](int x, int y, int z) { V3 r = cross(P[y] - P[x], P[z] - P[x]); if (dot(r, w) < 0) swap(y, z); F.push_back({x, y, z}); };
            if (a == 1) put(cut(c, in[0], ou[0]), cut(c, in[0], ou[1]), cut(c, in[0], ou[2])); else if (b == 1) put(cut(c, ou[0], in[0]), cut(c, ou[0], in[1]), cut(c, ou[0], in[2])); else { int p = cut(c, in[0], ou[0]), q = cut(c, in[0], ou[1]), r = cut(c, in[1], ou[1]), u = cut(c, in[1], ou[0]); put(p, q, r); put(p, r, u); } } }
    if (int turns = getenv("EVEN") ? atoi(getenv("EVEN")) : 24) {
        D cell = cbrt(fabs(dot({m[0], m[4], m[8]}, cross({m[1], m[5], m[9]}, {m[2], m[6], m[10]})))), most = .4 * cell, soft = getenv("EDGE") ? atof(getenv("EDGE")) : .4; size_t nf = F.size(), nv = P.size(); vector<V3> home = P, M(nf), B(nf); vector<D> area(nf); vector<int> from(nv + 1, 0), list(nf * 3);
        for (auto &t : F) for (int q : t) from[q + 1]++; for (size_t q = 0; q < nv; q++) from[q + 1] += from[q]; { vector<int> fill(from.begin(), from.end() - 1); for (size_t t = 0; t < nf; t++) for (int q : F[t]) list[fill[q]++] = t; }
        for (size_t t = 0; t < nf; t++) { V3 r = cross(P[F[t][1]] - P[F[t][0]], P[F[t][2]] - P[F[t][0]]); D l = sqrt(dot(r, r)); area[t] = l + 1e-6 * cell * cell; M[t] = l > 1e-14 ? r * (1 / l) : V3{0, 0, 0}; }
        auto blend = [&](D k) { for (size_t t = 0; t < nf; t++) { V3 w{0, 0, 0}; for (int q : F[t]) for (int e = from[q]; e < from[q + 1]; e++) { V3 o = M[list[e]], c = o - M[t]; w = w + o * (area[list[e]] * exp(-dot(c, c) / (2 * k * k))); } D l = sqrt(dot(w, w)); B[t] = l > 1e-14 ? w * (1 / l) : M[t]; } M.swap(B); };
        for (int k = 0; k < turns; k++) blend(k < 3 ? 1.5 * soft : soft);
        for (int k = 0; k < 12; k++) { vector<V3> N(nv); for (size_t q = 0; q < nv; q++) { V3 w{0, 0, 0}; D sum = 0; for (int e = from[q]; e < from[q + 1]; e++) { int t = list[e]; V3 c = (P[F[t][0]] + P[F[t][1]] + P[F[t][2]]) * (1. / 3); w = w + M[t] * (area[t] * dot(M[t], c - P[q])); sum += area[t]; } V3 to = P[q] + w * (1 / max(sum, 1e-30)); { V3 mid{0, 0, 0}, up{0, 0, 0}; D all = 0; bool plain = true; V3 one = M[list[from[q]]]; for (int e = from[q]; e < from[q + 1]; e++) { int t = list[e]; mid = mid + (P[F[t][0]] + P[F[t][1]] + P[F[t][2]]) * (area[t] / 3); up = up + M[t] * area[t]; all += area[t]; plain = plain && dot(M[t], one) > .97; } D l = sqrt(dot(up, up)); if (plain && l > 1e-14 && all > 0) { up = up * (1 / l); V3 go = mid * (1 / all) - P[q]; go = go - up * dot(go, up); to = to + go * .5; } } V3 far = to - home[q]; D l = sqrt(dot(far, far)); N[q] = l > most ? home[q] + far * (most / l) : to; } P.swap(N); }
    }
    E.clear(); size_t start = F.size(); int np = P.size(); vector<Q> K(np); vector<vector<int>> at(np); vector<char> dead(F.size(), 0); vector<int> stamp(np, 0);
    for (size_t t = 0; t < F.size(); t++) { V3 a = P[F[t][0]], r = cross(P[F[t][1]] - a, P[F[t][2]] - a); D l = sqrt(dot(r, r)); for (int q : F[t]) at[q].push_back(t); if (l < 1e-14) continue; r = r * (1 / l); for (int q : F[t]) K[q].plane(r, -dot(r, a), l / 6); }
    struct H { D c; int a, b, sa, sb; bool operator<(const H &o) const { return c > o.c; } }; priority_queue<H> heap;
    auto place = [&](int a, int b, V3 &p) { Q q = K[a]; q.add(K[b]); V3 e = P[b] - P[a], mid = (P[a] + P[b]) * .5; D L = dot(e, e); D best = 1e30; V3 o; if (q.best(o) && dot(o - mid, o - mid) < L * 2) { best = q.at(o); p = o; } for (V3 c : {P[a], P[b], mid}) { D x = q.at(c); if (x < best - 1e-12) best = x, p = c; } return max(0., best) + 2e-6 * L * L; };
    auto push = [&](int a, int b) { V3 p; heap.push({place(a, b, p), a, b, stamp[a], stamp[b]}); };
    for (auto &t : F) for (int q = 0; q < 3; q++) if (t[q] < t[(q + 1) % 3]) push(t[q], t[(q + 1) % 3]);
    size_t live = F.size(); vector<int> na, nb;
    auto around = [&](int a, vector<int> &o) { o.clear(); for (int t : at[a]) if (!dead[t]) for (int q : F[t]) if (q != a) o.push_back(q); sort(o.begin(), o.end()); o.erase(unique(o.begin(), o.end()), o.end()); };
    D last = 0;
    while (live > target && !heap.empty()) {
        H h = heap.top(); heap.pop(); int a = h.a, b = h.b; if (stamp[a] != h.sa || stamp[b] != h.sb || stamp[a] < 0 || stamp[b] < 0) continue; if (h.c > limit) break; V3 p; place(a, b, p); around(a, na); around(b, nb); int common = 0; for (int q : na) common += binary_search(nb.begin(), nb.end(), q); if (common != 2) continue; bool ok = true;
        for (int s = 0; s < 2 && ok; s++) { int c = s ? b : a, o = s ? a : b; for (int t : at[c]) { if (dead[t] || F[t][0] == o || F[t][1] == o || F[t][2] == o) continue; V3 q[3], r[3]; for (int i = 0; i < 3; i++) q[i] = P[F[t][i]], r[i] = F[t][i] == c ? p : q[i]; V3 u = cross(q[1] - q[0], q[2] - q[0]), w = cross(r[1] - r[0], r[2] - r[0]); D lu = sqrt(dot(u, u)), lw = sqrt(dot(w, w)); D e = max(dot(r[1] - r[0], r[1] - r[0]), max(dot(r[2] - r[1], r[2] - r[1]), dot(r[0] - r[2], r[0] - r[2]))); if (lw < .02 * e || (lu > 1e-9 && dot(u, w) < .35 * lu * lw)) { ok = false; break; } } }
        if (!ok) continue; last = h.c; P[a] = p; K[a].add(K[b]); stamp[a]++; stamp[b] = -1; for (int t : at[b]) { if (dead[t]) continue; if (F[t][0] == a || F[t][1] == a || F[t][2] == a) { dead[t] = 1; live--; continue; } for (int &q : F[t]) if (q == b) q = a; at[a].push_back(t); } vector<int>().swap(at[b]); auto &l = at[a]; l.erase(remove_if(l.begin(), l.end(), [&](int t) { return dead[t]; }), l.end()); around(a, na); for (int q : na) push(a, q);
    }
    vector<int> to(np, -1); vector<double> op; vector<int> of; for (size_t t = 0; t < F.size(); t++) if (!dead[t]) for (int q : F[t]) { if (to[q] < 0) { to[q] = op.size() / 3; op.push_back(P[q].x); op.push_back(P[q].y); op.push_back(P[q].z); } of.push_back(to[q]); }
    f = fopen(v[2], "wb"); int32_t c[2] = {(int)(op.size() / 3), (int)(of.size() / 3)}; fwrite(c, 4, 2, f); fwrite(op.data(), 8, op.size(), f); fwrite(of.data(), 4, of.size(), f); fclose(f); printf("mesh %zu to %d last cost %g\n", start, c[1], last);
}
