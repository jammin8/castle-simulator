#include "break.hpp"
#include "break.look.hpp"
#if __has_include("break.seams.hpp")
#include "break.seams.hpp"
#endif
#if __has_include("break.through.hpp")
#include "break.through.hpp"
#endif
#if __has_include("break.loose.hpp")
#include "break.loose.hpp"
#endif
#if __has_include("break.same.hpp")
#include "break.same.hpp"
#endif
#if __has_include("break.straight.hpp")
#include "break.straight.hpp"
#endif
#if __has_include("break.land.hpp")
#include "break.land.hpp"
#endif
#if __has_include("break.walk.hpp")
#include "break.walk.hpp"
#endif
#if __has_include("break.hold.hpp")
#include "break.hold.hpp"
#endif
#if __has_include("break.joins.hpp")
#include "break.joins.hpp"
#endif
using namespace brk;

static void write(Job& j, const vector<string>& ran) {
    folder(j.out); auto& l = j.r.list;
    std::stable_sort(l.begin(), l.end(), [](const Fault& a, const Fault& b) { return a.grade != b.grade ? a.grade > b.grade : a.check != b.check ? a.check < b.check : a.size > b.size; });
    std::ofstream t(j.out + "/faults.tsv"), n(j.out + "/numbers.txt"); t << "n\tcheck\tgrade\tx\ty\tz\tsize\towner\tpart\twhat\n"; static const char* g[] = {"", "small", "bad", "blocks"};
    for (size_t i = 0; i < l.size(); i++) { auto& f = l[i]; if (f.owner == "?" && f.face >= 0) f.owner = j.w.owner(f.face); t << i + 1 << "\t" << f.check << "\t" << g[f.grade] << "\t" << say("%.2f\t%.2f\t%.2f\t%.3f", f.at.x, f.at.y, f.at.z, f.size) << "\t" << f.owner << "\t" << (f.face >= 0 ? j.w.name(f.face) : "") << "\t" << f.what << "\n"; }
    for (auto& [k, v] : j.r.numbers) { n << k << "\t" << v << "\n"; printf("  %-46s %s\n", k.c_str(), v.c_str()); }
    map<string, array<int, 4>> sum; for (auto& f : l) sum[f.check][f.grade]++;
    printf("%-26s %7s %7s %7s\n", "check", "blocks", "bad", "small"); for (auto& [k, v] : sum) printf("%-26s %7d %7d %7d\n", k.c_str(), v[3], v[2], v[1]);
    int show = (int)j.get("show", 24); for (int i = 0; i < show && i < (int)l.size(); i++) printf("%-6s %-16s (%.1f, %.1f, %.1f) %s [%s]\n", g[l[i].grade], l[i].check.c_str(), l[i].at.x, l[i].at.y, l[i].at.z, l[i].what.c_str(), l[i].owner.c_str());
    int shots = (int)j.get("shots", 0); Lens lens; lens.w = 960; lens.h = 640; map<string, int> per;
    for (size_t i = 0, k = 0; i < l.size() && (int)k < shots; i++) {
        if (per[l[i].check]++ >= max(2, shots / 6)) continue; V eye; V face = l[i].face >= 0 ? j.w.n[l[i].face] : V{0, 0.4, 1}; double far = clamp(l[i].size * 2.2, 2.5, 45); if (!viewOf(j.w, l[i].at, face, far, eye)) continue;
        folder(j.out + "/shots"); Camera c; c.eye = eye; c.look = l[i].at; c.marks.push_back(l[i].at); c.fov = 42; string stem = j.out + "/shots/" + say("%03zu-", i + 1) + l[i].check; picture(j.w, c, lens).save(stem + "-clay.png"); lens.wire = true; picture(j.w, c, lens).save(stem + "-wire.png"); lens.wire = false; k++;
    }
    (void)ran;
}

int main(int argc, char** argv) {
    setvbuf(stdout, nullptr, _IOLBF, 0);
    if (argc < 3) { printf("break <check>[,check] <mesh> <out folder> [plan=plan.json] [shots=12] [show=24] [key=value]\nbreak test <check>|all\n"); for (auto& c : checks()) printf("  %-10s %s\n", c.name.c_str(), c.says.c_str()); return 64; }
    string what = argv[1];
    if (what == "test") { int bad = 0; for (auto& c : checks()) if (string(argv[2]) == "all" || c.name == argv[2]) { double t = clockNow(); bool ok = c.test(); fprintf(stderr, "%s %s %.1f s\n", ok ? "pass" : "FAIL", c.name.c_str(), clockNow() - t); bad += !ok; } return bad ? 1 : 0; }
    if (argc < 4) return 64;
    World w; Report r; Job j{w, r, {}, {}, argv[3]};
    for (int i = 4; i < argc; i++) { string s = argv[i]; size_t k = s.find('='); if (k != string::npos) j.opt[s.substr(0, k)] = s.substr(k + 1); }
    double t0 = clockNow(); w.read(argv[2]); w.ready(); string home = argv[2]; size_t d = home.find_last_of('/'); home = d == string::npos ? "." : home.substr(0, d); string plan = j.get("plan", home + "/plan.json"); if (there(plan)) j.plan = Json::file(plan);
    printf("%s: %zu points, %zu faces, %zu places, %s, read in %.1f s\n", argv[2], w.p.size(), w.f.size(), w.places.size(), w.named() ? "named" : "no names", clockNow() - t0);
    vector<string> ran; for (auto& c : checks()) { bool on = (what == "all" && c.name != "look" && c.name != "pick"); std::istringstream s(what); string q; while (std::getline(s, q, ',')) on |= q == c.name; if (!on) continue; double t = clockNow(); c.run(j); ran.push_back(c.name); r.number(c.name + " seconds", clockNow() - t, "%.1f"); }
    if (ran.empty()) { fprintf(stderr, "no such check: %s\n", what.c_str()); return 64; }
    write(j, ran); return 0;
}
