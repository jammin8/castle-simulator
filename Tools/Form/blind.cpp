#include "break.hpp"
using namespace brk;

struct Eye { int kind = 0, group = 0; V at; double nx = 0, nz = 0; V from; };
struct Mark { int set = 0, id = 0; double x = 0, z = 0, lift = 1, far = 60; double lx = 0, lz = 0, floor = -999; int mode = 0; };
int main(int c, char** v) {
    World w; w.read(v[1]); w.ready(); vector<Eye> eyes; vector<Mark> marks; std::ifstream in(v[2]); string line;
    while (getline(in, line)) {
        std::istringstream s(line); char t; s >> t;
        if (t == 'E') { Eye e; s >> e.kind >> e.group >> e.at.x >> e.at.y >> e.at.z >> e.nx >> e.nz >> e.from.x >> e.from.y >> e.from.z; eyes.push_back(e); }
        if (t == 'T') { Mark m; s >> m.set >> m.id >> m.x >> m.z >> m.lift >> m.far >> m.mode >> m.lx >> m.lz >> m.floor; marks.push_back(m); }

    }
    auto open = [&](V a, V b, double e0, double e1) { V d = b - a; double l = len(d); if (l < e0 + e1 + 0.01) return true; Hit h; return !w.tree.first(a, d * (1 / l), e0, l - e1, h); };
    auto ground = [&](double x, double z, double top, bool& in) { Hit h; in = false; if (!w.tree.first({x, top, z}, {0, -1, 0}, 0, 400, h)) return -999.0; in = !h.front; return top - h.t; };
    each(eyes.size(), [&](size_t i) { Eye& e = eyes[i]; if (e.kind != 3) return; e.kind = 0; V n{e.nx, 0, e.nz}; Hit h; if (w.tree.first(e.at + n * 3.0, -n, 0, 6, h) && h.front) e.at = e.at + n * (3.0 - h.t + 0.12); else e.kind = 9; }, 4);
    vector<char> good(eyes.size(), 1); each(eyes.size(), [&](size_t i) { if (eyes[i].kind == 2) good[i] = open(eyes[i].from, eyes[i].at, 0.02, 0.02); }, 16);
    vector<string> out(marks.size());
    each(marks.size(), [&](size_t i) {
        Mark m = marks[i]; bool in; double y = m.floor > -900 ? m.floor : ground(m.x, m.z, m.mode == 1 ? m.lx : 300, in); (void)in;
        V p{m.x, y + m.lift, m.z}; std::set<int> a, b, e;
        for (size_t k = 0; k < eyes.size(); k++) {
            const Eye& q = eyes[k]; if (!good[k] || q.kind > 2) continue; V d = p - q.at; double f = flatLen(d); if (f > m.far || f < 0.05) continue;
            auto& s = q.kind == 0 ? a : q.kind == 1 ? b : e; if (s.count(q.group)) continue;
            if (q.kind == 0) { if ((d.x * q.nx + d.z * q.nz) < f * 0.819) continue; if (-d.y > f * 0.70) continue; if (f > 60) continue; }
            if (q.kind == 1 && f > 80) continue;
            if (open(q.at, p, 0.02, 0.05)) s.insert(q.group);
        }
        string r = say("%d %d %.2f %.2f %.2f", m.set, m.id, m.x, y, m.z); for (auto* s : {&a, &b, &e}) { r += " |"; for (int g : *s) r += say(" %d", g); } out[i] = r;
    }, 4);
    for (auto& r : out) printf("%s\n", r.c_str());
}
