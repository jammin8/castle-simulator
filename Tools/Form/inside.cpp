#include "break.hpp"
using namespace brk;

int main(int argc, char** argv) {
    if (argc < 3) { fprintf(stderr, "inside <world.vmsh> <out.u8> [rays 32] [free share 0.05] [least patch m2 3]\n"); return 64; }
    double t0 = clockNow(); int rays = argc > 3 ? atoi(argv[3]) : 32; double share = argc > 4 ? atof(argv[4]) : 0.05, least = argc > 5 ? atof(argv[5]) : 3;
    std::ifstream s(argv[1], std::ios::binary); char m[4]; uint32_t n[2]; s.read(m, 4); s.read((char*)n, 8); if (!s || memcmp(m, "VMSH", 4)) { fprintf(stderr, "cannot read\n"); return 1; }
    vector<V> p(n[0]); vector<Face> f(n[1]); vector<uint8_t> kind(n[1]); s.read((char*)p.data(), 24ull * n[0]); s.read((char*)f.data(), 12ull * n[1]); s.read((char*)kind.data(), n[1]);
    Tree tree; tree.build(p, f); printf("read and sorted %.1f s\n", clockNow() - t0); fflush(stdout);
    vector<uint8_t> in(n[1], 0); vector<float> area(n[1]);
    each(n[1], [&](size_t i) {
        V a = p[f[i].a], b = p[f[i].b], c = p[f[i].c], x = cross(b - a, c - a); area[i] = 0.5 * len(x); if (kind[i] == 255) return; V o = (a + b + c) * (1 / 3.0);
        if (std::fabs(o.x) > 300 || std::fabs(o.z) > 340) return; if (kind[i] < 18) { if (!tree.blocked(o, V{0.02, 1, 0.01}, 0.02, 200, i)) return; }
        V q = unit(x); Random r(i + 1); int open = 0, most = int(rays * share); for (int k = 0; k < rays; k++) { V d = unit(q + r.sphere() * 0.999); if (!tree.blocked(o + q * 0.004, d, 0, 60, i)) { if (++open > most) return; } } in[i] = 1;
    }, 1024);
    printf("rays done %.1f s\n", clockNow() - t0); fflush(stdout);
    std::unordered_map<uint64_t, int> half; half.reserve(n[1] * 3ull); vector<array<int, 3>> by(n[1], {-1, -1, -1});
    for (size_t i = 0; i < n[1]; i++) for (int k = 0; k < 3; k++) half[uint64_t(uint32_t(f[i][k])) << 32 | uint32_t(f[i][(k + 1) % 3])] = i;
    each(n[1], [&](size_t i) { for (int k = 0; k < 3; k++) { auto q = half.find(uint64_t(uint32_t(f[i][(k + 1) % 3])) << 32 | uint32_t(f[i][k])); if (q != half.end()) by[i][k] = q->second; } }, 4096);
    for (int turn = 0; turn < 6; turn++) { auto was = in; each(n[1], [&](size_t i) { int c = 0, w = 0; for (int j : by[i]) if (j >= 0) { w++; c += was[j]; } if (w == 3 && (c == 0 || c == 3)) in[i] = c == 3; else if (w == 3 && turn < 4) in[i] = c >= 2; }, 4096); }
    size_t flips = 0; for (int want = 1; want >= 0; want--) {
        vector<uint8_t> seen(n[1], 0); vector<int> list; for (size_t i = 0; i < n[1]; i++) { if (seen[i] || in[i] != want || kind[i] == 255) continue; list.assign(1, i); seen[i] = 1; double sum = 0; bool more = false;
            for (size_t q = 0; q < list.size(); q++) { sum += area[list[q]]; for (int j : by[list[q]]) if (j >= 0 && kind[j] != 255) { if (in[j] == want && !seen[j]) { seen[j] = 1; list.push_back(j); } else if (in[j] != want) more = true; } }
            if (sum < least && more) { for (int j : list) in[j] = !want; flips++; } }
    }
    size_t count[2] = {0, 0}, land[2] = {0, 0}; for (size_t i = 0; i < n[1]; i++) if (kind[i] != 255) (kind[i] < 18 ? land : count)[in[i]]++;
    std::ofstream o(argv[2], std::ios::binary); o.write((char*)in.data(), n[1]);
    printf("built: %zu outside, %zu inside; land: %zu outside, %zu inside; small patches turned %zu; %.1f s\n", count[0], count[1], land[0], land[1], flips, clockNow() - t0);
}
