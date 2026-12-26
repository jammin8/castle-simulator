#include "crag_cross.hpp"
#include <set>
using namespace rock;
int main(int n, char** v) {
    vector<uint8_t> kind; Shell s = readShell(v[1], &kind); size_t nv = s.p.size(), nt = s.t.size() / 3; double x0 = atof(v[3]), x1 = atof(v[4]), z0 = atof(v[5]), z1 = atof(v[6]);
    vector<vector<uint32_t>> by(nv); for (size_t t = 0; t < nt; t++) for (int e = 0; e < 3; e++) { by[s.t[3 * t + e]].push_back(s.t[3 * t + (e + 1) % 3]); }
    auto inside = [&](V3 p) { return p.x > x0 && p.x < x1 && p.z > z0 && p.z < z1; }; auto f = folds(s); size_t start = deep(f); std::set<std::pair<long, long>> gave; int turns = 0;
    while (turns < 400) {
        const Fold* q = nullptr; for (auto& k : f) if (k.deep > .002 && inside(k.at) && !gave.count({lround(k.at.x * 200), lround(k.at.y * 200 + k.at.z * 200000)})) { q = &k; break; } if (!q) break; V3 at = q->at; bool won = false; double sum = 0; for (auto& k : f) sum += k.deep;
        for (double r : {.06, .12, .2, .3, .42}) for (double pull : {.5, 1.}) { if (won) break; turns++; vector<std::pair<uint32_t, V3>> old; for (size_t i = 0; i < nv; i++) if (len(s.p[i] - at) < r && inside(s.p[i])) old.push_back({(uint32_t)i, s.p[i]}); if (old.empty()) continue; for (int k = 0; k < 2; k++) for (auto& o : old) { V3 c{0, 0, 0}; for (uint32_t j : by[o.first]) c = c + s.p[j]; s.p[o.first] = s.p[o.first] + (c * (1. / by[o.first].size()) - s.p[o.first]) * pull; } auto g = folds(s); double now = 0; for (auto& k : g) now += k.deep; if (deep(g) <= deep(f) && g.size() <= f.size() && now < sum - 1e-4) { f = g; won = true; } else for (auto& o : old) s.p[o.first] = o.second; }
        if (!won) gave.insert({lround(at.x * 200), lround(at.y * 200 + at.z * 200000)});
    }
    printf("untangle: over 1 cm %zu to %zu, all %zu, left alone %zu\n", start, deep(f), f.size(), gave.size()); std::ofstream o(v[2], std::ios::binary); uint32_t a = nv, b = nt; o.write("VMSH", 4); o.write((char*)&a, 4); o.write((char*)&b, 4); o.write((char*)s.p.data(), nv * sizeof(V3)); o.write((char*)s.t.data(), s.t.size() * 4); o.write((char*)kind.data(), nt); vector<int32_t> tag(nt, 0); o.write((char*)tag.data(), nt * 4);
}
