#include <chrono>
#include <filesystem>
#include <functional>
#include "stone.hpp"

using namespace stone;
using Clock = std::chrono::steady_clock;
static double since(Clock::time_point t) { return std::chrono::duration<double>(Clock::now() - t).count(); }
static void copyFile(const string& a, const string& b) { std::ifstream i(a, std::ios::binary); if (!i || a == b) return; std::ofstream o(b, std::ios::binary); if (i.peek() != EOF) o << i.rdbuf(); }
static pair<size_t, size_t> edges(const vector<Tri>& t) {
    vector<pair<uint64_t, int>> e; e.reserve(t.size() * 3); for (auto& q : t) for (int k = 0; k < 3; k++) { uint64_t a = q.v[k], b = q.v[(k + 1) % 3]; e.push_back({(min(a, b) << 32) | max(a, b), a < b ? 1 : -1}); }
    std::sort(e.begin(), e.end()); size_t open = 0, odd = 0; for (size_t i = 0; i < e.size();) { size_t j = i; int s = 0; while (j < e.size() && e[j].first == e[i].first) s += e[j++].second; open += std::abs(s); odd += j - i > 2; i = j; } return {open, odd};
}
static void extras(const Solid& s, const string& end) {
    std::ofstream r(end + ".rocks", std::ios::binary); r.write((char*)s.rock.data(), 4ull * s.rock.size()); std::ofstream j(end + ".joints", std::ios::binary); j.write((char*)s.joint.data(), s.joint.size());
}
static string plainName(string n) { for (char& c : n) if (!isalnum((unsigned char)c) && c != '_') c = '-'; return n; }

struct Spot { double q[3]; bool operator==(const Spot& o) const { return !memcmp(q, o.q, sizeof q); } };
struct SpotHash { size_t operator()(const Spot& s) const { uint64_t h = 1469598103934665603ull; for (double d : s.q) { uint64_t u; if (d == 0) d = 0; memcpy(&u, &d, 8); h = (h ^ u) * 1099511628211ull; h ^= h >> 29; } return h; } };

static int join(const string& from, const string& dir, const string& to) {
    auto t0 = Clock::now(); Solid w; w.load(from); string stem = from.substr(0, from.rfind('.')), end = to.substr(0, to.rfind('.')); Mason m; m.names(stem + ".names"); std::set<string> have; vector<string> files;
    std::ifstream list(dir + "/pieces.tsv"); string line; while (std::getline(list, line)) { std::istringstream s(line); string n, f; if (std::getline(s, n, '\t') && std::getline(s, f, '\t') && n != "piece" && have.insert(n).second) files.push_back(f); }
    { std::unordered_map<Spot, int, SpotHash> first; for (auto& t : w.t) for (int& v : t.v) v = first.emplace(Spot{{w.p[v].x, w.p[v].y, w.p[v].z}}, v).first->second; }
    map<int, bool> gone; Solid o; vector<int> name(w.p.size(), -1); std::unordered_map<Spot, int, SpotHash> rim; uint32_t base = 0;
    for (size_t f = 0; f < w.t.size(); f++) {
        auto i = gone.find(w.tag[f]); if (i == gone.end()) i = gone.emplace(w.tag[f], have.count(m.group(w.tag[f])) > 0).first;
        if (i->second && !m.land[w.kind[f]]) continue; Tri t = w.t[f]; for (int& v : t.v) { if (name[v] < 0) { name[v] = o.p.size(); o.p.push_back(w.p[v]); o.joint.push_back(0); } v = name[v]; } o.t.push_back(t); o.kind.push_back(w.kind[f]); o.tag.push_back(w.tag[f]); o.rock.push_back(0);
    }
    for (size_t v = 0; v < w.p.size(); v++) { auto i = rim.emplace(Spot{{w.p[v].x, w.p[v].y, w.p[v].z}}, name[v]).first; if (i->second < 0) i->second = name[v]; } if (rim.size() != w.p.size()) printf("%zu points of the mesh share a place with another\n", w.p.size() - rim.size());
    for (auto& f : files) {
        Solid p; p.load(dir + "/" + f); string s = f.substr(0, f.rfind('.')); p.rock.resize(p.t.size()); p.joint.resize(p.p.size()); std::ifstream r(dir + "/" + s + ".rocks", std::ios::binary); r.read((char*)p.rock.data(), 4ull * p.rock.size()); std::ifstream j(dir + "/" + s + ".joints", std::ios::binary); j.read((char*)p.joint.data(), p.joint.size());
        vector<int> to(p.p.size()); for (size_t v = 0; v < p.p.size(); v++) { auto i = rim.find(Spot{{p.p[v].x, p.p[v].y, p.p[v].z}}); if (i != rim.end() && i->second >= 0) to[v] = i->second; else { to[v] = o.p.size(); o.p.push_back(p.p[v]); o.joint.push_back(p.joint[v]); if (i != rim.end()) i->second = to[v]; } }
        uint32_t most = 0; for (size_t i = 0; i < p.t.size(); i++) { Tri t = p.t[i]; for (int& v : t.v) v = to[v]; o.t.push_back(t); o.kind.push_back(p.kind[i]); o.tag.push_back(p.tag[i]); o.rock.push_back(p.rock[i] ? base + p.rock[i] : 0); most = max(most, p.rock[i]); } base += most;
    }
    o.save(to); extras(o, end); for (string x : {".names", ".places", ".copies"}) copyFile(stem + x, end + x); auto [open, odd] = edges(o.t);
    printf("%s  %zu pieces  %zu points  %zu triangles  %u stones  open edges %zu  shared by more than two %zu  %.1f s\n", to.c_str(), files.size(), o.p.size(), o.t.size(), base, open, odd, since(t0)); return open ? 2 : 0;
}

int main(int argc, char** argv) {
    string from, to, table, sep; double size = 1, detail = 1; int hands = getenv("FORM_THREADS") ? atoi(getenv("FORM_THREADS")) : 4; bool talk = false, pieces = false, list = false, joined = false, boxed = false; double box[4] = {}; vector<string> only;
    for (int i = 1; i < argc; i++) {
        string a = argv[i]; if (a == "--table") table = argv[++i]; else if (a == "--detail") detail = atof(argv[++i]); else if (a == "--size") size = atof(argv[++i]); else if (a == "--talk") talk = true; else if (a == "--pieces") pieces = true; else if (a == "--list") list = true; else if (a == "--join") joined = true;
        else if (a == "--piece") { pieces = true; only.push_back(argv[++i]); } else if (a == "--box") { boxed = sscanf(argv[++i], "%lf,%lf,%lf,%lf", box, box + 1, box + 2, box + 3) == 4; if (!boxed) { fprintf(stderr, "--box wants x0,x1,z0,z1\n"); return 64; } } else if (from.empty()) from = a; else if (to.empty()) to = a; else sep = a;
    }
    if (from.empty() || (to.empty() && !list)) { fprintf(stderr, "usage: stone in.vmsh out.vmsh [--table stone.json] [--detail 1] [--size 1] [--box x0,x1,z0,z1]\n       stone in.vmsh DIR --pieces | --piece wall/3 [--piece gate/1 ...] [--box x0,x1,z0,z1]   one file a piece, each fits the mesh and its neighbours\n       stone in.vmsh DIR out.vmsh --join   puts the pieces of DIR into the mesh\n       stone in.vmsh --list\n"); return 64; }
    if (joined) return join(from, to, sep);
    auto t0 = Clock::now(); string stem = from.substr(0, from.rfind('.')); if (table.empty()) { string self = argv[0]; size_t s = self.rfind('/'); table = (s == string::npos ? "." : self.substr(0, s)) + "/stone.json"; }
    auto ready = [&](Mason& m) { m.hands = hands; m.detail = detail; m.talk = talk; m.boxed = boxed; memcpy(m.box, box, sizeof box); m.book.read(table); if (size != 1) m.book.grow(size); m.names(stem + ".names"); };
    if (!pieces && !list) {
        Mason m; ready(m); string end = to.substr(0, to.rfind('.')); m.in.load(from); size_t was = edges(m.in.t).first; m.tidy(); m.bury(stem); m.run(); m.out.save(to); extras(m.out, end); if (stem != end) for (string x : {".names", ".places", ".copies"}) copyFile(stem + x, end + x); auto [open, odd] = edges(m.out.t);
        printf("%s  %zu points  %zu triangles  %zu stones  %zu faces  %zu seams  open edges %zu  shared by more than two %zu  %.1f s\n", to.c_str(), m.out.p.size(), m.out.t.size(), m.laid, m.faces.size(), m.seams.size(), open, odd, since(t0)); return open > was ? 2 : 0;
    }
    Solid all; all.load(from); map<string, vector<uint32_t>> part; map<string, double> stoneArea; {
        Mason m; ready(m); map<int, string> group; map<pair<int, int>, bool> hard; map<string, bool> near;
        for (uint32_t f = 0; f < all.t.size(); f++) {
            if (m.land[all.kind[f]]) continue; auto g = group.find(all.tag[f]); if (g == group.end()) g = group.emplace(all.tag[f], m.group(all.tag[f])).first; part[g->second].push_back(f);
            auto h = hard.find({all.tag[f], all.kind[f]}); if (h == hard.end()) h = hard.emplace(pair<int, int>{all.tag[f], all.kind[f]}, m.book.choose(m.tagPart[all.tag[f]] + ":" + m.tagName[all.tag[f]], m.kindName[all.kind[f]]) >= 0).first; if (!h->second) continue;
            V3 a = all.p[all.t[f].v[0]], b = all.p[all.t[f].v[1]], c = all.p[all.t[f].v[2]]; if (m.inBox((a + b + c) * (1.0 / 3))) stoneArea[g->second] += len(cross(b - a, c - a)) / 2;
        }
    }
    vector<pair<double, string>> order; for (auto& q : stoneArea) if (q.second > 0.5 && (only.empty() || std::any_of(only.begin(), only.end(), [&](const string& o) { return Book::fits(o.c_str(), q.first.c_str()); }))) order.push_back({-q.second, q.first}); std::sort(order.begin(), order.end());
    if (list) { for (auto& q : order) printf("%s\t%zu triangles\t%.0f m2 of stone\n", q.second.c_str(), part[q.second].size(), -q.first); return 0; }
    std::filesystem::create_directories(to); string table2 = to + "/pieces.tsv"; map<string, string> rows; { std::ifstream i(table2); string l; while (std::getline(i, l)) { string n = l.substr(0, l.find('\t')); if (n != "piece" && !n.empty()) rows[n] = l; } }
    size_t sum = 0, stones = 0, bad = 0;
    for (auto& q : order) {
        auto t1 = Clock::now(); Mason m; ready(m); m.take(all, part[q.second]); size_t rimWas = edges(m.in.t).first; m.tidy(); m.bury(stem); m.run(); string file = plainName(q.second) + ".vmsh", end = to + "/" + plainName(q.second); m.out.save(to + "/" + file); extras(m.out, end); copyFile(stem + ".names", end + ".names"); auto [rim, odd] = edges(m.out.t);
        double lo[3] = {1e30, 1e30, 1e30}, hi[3] = {-1e30, -1e30, -1e30}; for (auto& v : m.out.p) { double c[3] = {v.x, v.y, v.z}; for (int k = 0; k < 3; k++) { lo[k] = min(lo[k], c[k]); hi[k] = max(hi[k], c[k]); } }
        std::ostringstream row; row << q.second << '\t' << file << '\t' << m.out.t.size() << '\t' << m.laid << '\t' << rim << '\t' << rimWas << '\t' << odd; row.precision(2); row << std::fixed; for (int k = 0; k < 3; k++) row << '\t' << lo[k] << '\t' << hi[k]; rows[q.second] = row.str();
        printf("%-26s %9zu triangles %7zu stones  rim %zu of %zu  odd %zu  %.1f s\n", q.second.c_str(), m.out.t.size(), m.laid, rim, rimWas, odd, since(t1)); fflush(stdout); sum += m.out.t.size(); stones += m.laid; bad += rim != rimWas;
        std::ofstream o(table2); o << "piece\tfile\ttriangles\tstones\trim\trim_was\tshared\tx0\tx1\ty0\ty1\tz0\tz1\n"; for (auto& r : rows) o << r.second << '\n';
    }
    printf("%s  %zu pieces  %zu triangles  %zu stones  %zu pieces with a changed rim  %.1f s\n", to.c_str(), order.size(), sum, stones, bad, since(t0)); return bad ? 2 : 0;
}
