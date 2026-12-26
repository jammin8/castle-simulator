#include "break.hpp"
using namespace brk;
int main(int c, char** v) {
    World w; w.read(v[1]); w.ready(); std::ifstream in(v[2]); vector<array<double, 7>> rows; string line; while (getline(in, line)) { std::istringstream s(line); array<double, 7> a; for (auto& q : a) s >> q; rows.push_back(a); }
    vector<string> out(rows.size());
    auto free = [&](V a, V b, double e) { V d = b - a; double l = len(d); Hit h; return !w.tree.first(a, d * (1 / l), 0, l - e, h); };
    auto down = [&](double x, double y, double z) { Hit h; return w.tree.first({x, y, z}, {0, -1, 0}, 0, 60, h) && h.front ? y - h.t : -999.0; };
    each(rows.size(), [&](size_t i) {
        auto r = rows[i]; V p{r[0], 0, r[1]}, n{r[2], 0, r[3]}, t{-r[3], 0, r[2]}; double walk = r[4], half = r[5], best = 99, where = 0, foot = 0; int why = 0; Hit h; bool front = false;
        double face = half; { V o = p + n * (half + 4); o.y = walk + 0.5; if (w.tree.first(o, -n, 0, 4.6, h) && h.front) { face = half + 4 - h.t; front = true; } }
        for (double q = 0.9; q <= 4.5; q += 0.3) {
            V f = p + n * (face + q); double y = down(f.x, walk + 0.3, f.z); if (y < -900) { why = max(why, 1); continue; } double rise = walk + 1.0 - y, lean = q / rise; if (rise > 13.0) { why = max(why, 2); continue; } if (lean < 0.25 || lean > 0.48) continue;
            double a = down(f.x + t.x * .6, walk + .3, f.z + t.z * .6), b = down(f.x - t.x * .6, walk + .3, f.z - t.z * .6), d = down(f.x + n.x, walk + .3, f.z + n.z), e = down(f.x + n.x * 2.5, walk + .3, f.z + n.z * 2.5);
            if (fabs(a - y) > .7 || fabs(b - y) > .7) { why = max(why, 3); continue; } if (fabs(d - y) > .9 || fabs(e - y) > 2.0) { why = max(why, 4); continue; }
            V top = p + n * (face + .12); top.y = walk + 1.0; bool ok = true; for (double k : {-.25, .25}) ok = ok && free(V{f.x, y + .35, f.z} + t * k, top + t * k, .02); if (!ok) { why = max(why, 5); continue; }
            if (rise < best) { best = rise; where = q; foot = y; }
        }
        out[i] = say("%.1f %.1f %d %.2f %.2f %.2f %d %.2f", r[0], r[1], (int)r[6], best, where, foot, best < 90 ? 0 : why, face - half); (void)front;
    }, 2);
    for (auto& s : out) printf("%s\n", s.c_str());
}
