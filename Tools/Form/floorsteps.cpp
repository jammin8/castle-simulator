#include "break.hpp"
using namespace brk;

int main(int c, char** v) {
    if (c < 3) return 2;
    World w; w.read(v[1]); w.ready(); std::ifstream in(v[2]); string line, name; vector<V> pts; vector<std::pair<string, vector<V>>> all;
    while (getline(in, line)) { std::istringstream s(line); V p; if (line.empty()) continue; if (line[0] == '#') { if (pts.size() > 1) all.push_back({name, pts}); pts.clear(); name = line.substr(2); continue; } if (s >> p.x >> p.z >> p.y) pts.push_back(p); }
    if (pts.size() > 1) all.push_back({name, pts});
    vector<string> out(all.size());
    each(all.size(), [&](size_t n) {
        auto& P = all[n].second; vector<V> L; double lean = 0; (void)lean;
        for (size_t i = 1; i < P.size(); i++) { double l = std::hypot(P[i].x - P[i - 1].x, P[i].z - P[i - 1].z); int m = std::max(1, int(l / 0.125)); for (int e = 0; e < m; e++) { double t = double(e) / m; L.push_back(P[i - 1] + (P[i] - P[i - 1]) * t); } }
        auto floor = [&](double x, double z, double y) { Hit h; double top = y + 1.3; if (!w.tree.first({x + 1e-5, top, z + 1e-5}, {0, -1, 0}, 0, 40, h) || !h.front) return -999.0; return top - h.t; };
        vector<double> y(L.size()), t(L.size()); double now = L[0].y; { Hit h; if (w.tree.first({L[0].x + 1e-5, L[0].y + 8, L[0].z + 1e-5}, {0, -1, 0}, 0, 40, h)) now = L[0].y + 8 - h.t; }
        size_t lost = 0; for (size_t i = 0; i < L.size(); i++) { double f = floor(L[i].x, L[i].z, now); if (f < -900) { Hit h; for (double up : {3.0, 6.0, 12.0, 40.0}) if (w.tree.first({L[i].x + 1e-5, now + up, L[i].z + 1e-5}, {0, -1, 0}, 0, 80, h) && h.front) { f = now + up - h.t; break; } } if (f < -900) { lost++; y[i] = now; } else y[i] = now = f; size_t a = i > 2 ? i - 2 : 0, b = std::min(L.size() - 1, i + 2); double dx = L[b].x - L[a].x, dz = L[b].z - L[a].z, l = std::max(1e-6, std::hypot(dx, dz)), g = floor(L[i].x - dz / l * .2, L[i].z + dx / l * .2, now), k = floor(L[i].x + dz / l * .2, L[i].z - dx / l * .2, now); t[i] = g < -900 || k < -900 ? 9 : std::abs(g - k) / .4; }
        if (c > 3) { std::ofstream o(string(v[3]) + "/" + all[n].first + ".line"); for (size_t i = 0; i < L.size(); i += 4) o << say("%.3f %.3f %.3f\n", L[i].x, y[i], L[i].z); }
        double most = 0; vector<std::pair<double, size_t>> bad; for (size_t i = 0; i + 4 < L.size(); i++) { double r = std::abs(y[i + 4] - y[i]); most = std::max(most, r); if (r > .5) bad.push_back({r, i}); }
        std::sort(bad.rbegin(), bad.rend()); vector<size_t> kept; string r = say("%s: %.0f m, highest rise in half a metre %.2f m, lost %zu;", all[n].first.c_str(), L.size() * .125, most, lost);
        for (auto& q : bad) { bool ok = true; for (size_t k : kept) if (flatLen(L[k] - L[q.second]) < 2) ok = false; if (!ok) continue; kept.push_back(q.second); if (kept.size() > 7) break; r += say(" %.2f (%.1f,%.1f) y %.1f>%.1f", q.first, L[q.second + 2].x, L[q.second + 2].z, y[q.second], y[q.second + 4]); }
        int tilted = 0; string tr; V lastp{1e9, 0, 1e9}; for (size_t i = 0; i < t.size(); i++) if (t[i] > .9) { tilted++; if (flatLen(L[i] - lastp) > 2) { if (tr.size() < 160) tr += say(" %.0f%%(%.1f,%.1f)", 100 * t[i], L[i].x, L[i].z); lastp = L[i]; } }
        out[n] = r + say(" | tilt over 90%% on %.1f m:", tilted * .125) + tr;
    }, 4);
    for (auto& r : out) printf("%s\n", r.c_str());
}
