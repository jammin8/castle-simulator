#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>

struct P {
    double x, y, z;
};
static P operator-(P a, P b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static P cross(P a, P b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static double dot(P a, P b) { return a.x * b.x + a.y * b.y + a.z * b.z; }

struct World {
    std::vector<P> p;
    std::vector<std::array<int, 3>> t;
    std::vector<int> name;
    std::vector<std::string> names, parts;
};

struct Row {
    int a, b;
    P at;
    double deep;
};

static const double cell = 0.5, noise = getenv("CROSS_NOISE") ? atof(getenv("CROSS_NOISE")) : 1e-4;

static uint64_t key(long x, long y, long z) { return (uint64_t(x + (1 << 20)) << 42) | (uint64_t(y + (1 << 20)) << 21) | uint64_t(z + (1 << 20)); }

static std::vector<Row> meet(const World& w) {
    auto low = [](double v) { return long(std::floor(v / cell)); };
    auto built = [&](size_t f) { return w.parts[size_t(w.name[f])] != "land" && w.parts[size_t(w.name[f])] != "none"; };
    std::unordered_map<uint64_t, std::vector<int>> grid;
    grid.reserve(w.t.size());
    for (size_t pass = 0; pass < 2; pass++)
        for (size_t f = 0; f < w.t.size(); f++) {
            if (built(f) != (pass == 0)) continue;
            P a = w.p[size_t(w.t[f][0])], b = w.p[size_t(w.t[f][1])], c = w.p[size_t(w.t[f][2])];
            long x0 = low(std::min({a.x, b.x, c.x})), x1 = low(std::max({a.x, b.x, c.x})), y0 = low(std::min({a.y, b.y, c.y})), y1 = low(std::max({a.y, b.y, c.y})), z0 = low(std::min({a.z, b.z, c.z})), z1 = low(std::max({a.z, b.z, c.z}));
            if (pass && (x1 - x0 > 40 || y1 - y0 > 40 || z1 - z0 > 40)) continue;
            for (long x = x0; x <= x1; x++)
                for (long y = y0; y <= y1; y++)
                    for (long z = z0; z <= z1; z++) {
                        uint64_t k = key(x, y, z);
                        if (!pass) grid[k].push_back(int(f));
                        else if (auto g = grid.find(k); g != grid.end()) g->second.push_back(int(f));
                    }
        }
    std::vector<Row> out;
    std::vector<int> seen(w.t.size(), -1);
    std::unordered_map<uint64_t, bool> done;
    int turn = 0;
    for (size_t f = 0; f < w.t.size(); f++) {
        for (size_t e = 0; e < 3; e++) {
            int i = w.t[f][e], j = w.t[f][(e + 1) % 3];
            P a = w.p[size_t(i)], b = w.p[size_t(j)];
            long x0 = low(std::min(a.x, b.x)), x1 = low(std::max(a.x, b.x)), y0 = low(std::min(a.y, b.y)), y1 = low(std::max(a.y, b.y)), z0 = low(std::min(a.z, b.z)), z1 = low(std::max(a.z, b.z));
            if (!built(f) && (x1 - x0 > 40 || y1 - y0 > 40 || z1 - z0 > 40)) continue;
            uint64_t pair = (uint64_t(std::min(i, j)) << 32) | uint64_t(std::max(i, j));
            if (!done.emplace(pair, true).second) continue;
            turn++;
            for (long x = x0; x <= x1; x++)
                for (long y = y0; y <= y1; y++)
                    for (long z = z0; z <= z1; z++) {
                        auto g = grid.find(key(x, y, z));
                        if (g == grid.end()) continue;
                        for (int h : g->second) {
                            size_t o = size_t(h);
                            if (seen[o] == turn) continue;
                            seen[o] = turn;
                            if (!built(f) && !built(o)) continue;
                            auto q = w.t[o];
                            if (q[0] == i || q[1] == i || q[2] == i || q[0] == j || q[1] == j || q[2] == j) continue;
                            P u = w.p[size_t(q[0])], v = w.p[size_t(q[1])], s = w.p[size_t(q[2])], n = cross(v - u, s - u);
                            double size = std::sqrt(dot(n, n));
                            if (size < 1e-12) continue;
                            double da = dot(a - u, n) / size, db = dot(b - u, n) / size;
                            if (da * db >= 0 || std::min(std::fabs(da), std::fabs(db)) < noise) continue;
                            double r = da / (da - db);
                            P m{a.x + (b.x - a.x) * r, a.y + (b.y - a.y) * r, a.z + (b.z - a.z) * r};
                            double k0 = dot(cross(v - u, m - u), n), k1 = dot(cross(s - v, m - v), n), k2 = dot(cross(u - s, m - s), n);
                            if (k0 < 0 || k1 < 0 || k2 < 0) continue;
                            out.push_back({w.name[f], w.name[o], m, std::min(std::fabs(da), std::fabs(db))});
                        }
                    }
        }
    }
    return out;
}

static World load(const std::string& root) {
    World w;
    std::map<int, int> kind, tag;
    std::ifstream l(root + ".names");
    std::string line;
    w.names.push_back("closed underside"), w.parts.push_back("none");
    while (std::getline(l, line)) {
        std::istringstream s(line);
        std::string what, word;
        int id;
        std::vector<std::string> rest;
        s >> what >> id;
        while (s >> word) rest.push_back(word);
        if (rest.empty()) continue;
        std::string full = rest[0];
        for (size_t i = 1; i + 1 < rest.size(); i++) full += " " + rest[i];
        (what == "kind" ? kind : tag)[id] = int(w.names.size());
        w.names.push_back(full), w.parts.push_back(rest.back());
    }
    FILE* f = fopen((root + ".vmsh").c_str(), "rb");
    if (!f) fprintf(stderr, "no mesh at %s\n", root.c_str()), exit(1);
    char head[4];
    uint32_t n = 0, m = 0;
    bool good = fread(head, 1, 4, f) == 4 && !memcmp(head, "VMSH", 4) && fread(&n, 4, 1, f) == 1 && fread(&m, 4, 1, f) == 1;
    w.p.resize(n), w.t.resize(m), w.name.resize(m);
    std::vector<uint8_t> k(m);
    std::vector<int32_t> g(m);
    good = good && fread(w.p.data(), 24, n, f) == n && fread(w.t.data(), 12, m, f) == m && fread(k.data(), 1, m, f) == m && fread(g.data(), 4, m, f) == m;
    fclose(f);
    if (!good) fprintf(stderr, "cannot read %s\n", root.c_str()), exit(1);
    for (size_t i = 0; i < m; i++) {
        auto a = tag.find(g[i]);
        auto b = kind.find(k[i]);
        w.name[i] = a != tag.end() ? a->second : b != kind.end() ? b->second : 0;
    }
    return w;
}

static bool planted() {
    auto make = [](std::vector<P> p) {
        World w;
        w.p = p;
        w.names = {"closed underside", "one", "two"}, w.parts = {"none", "wards", "wards"};
        for (size_t i = 0; i + 2 < p.size(); i += 3) w.t.push_back({int(i), int(i + 1), int(i + 2)}), w.name.push_back(i ? 2 : 1);
        return w;
    };
    bool fine = true;
    auto say = [&](bool ok, const char* what) { printf("%s  %s\n", ok ? "ok  " : "FAIL", what), fine = fine && ok; };
    auto through = meet(make({{0, 0, 0}, {4, 0, 0}, {0, 0, 4}, {1, -0.03, 1}, {1, 2, 1}, {1.5, 2, 1}}));
    say(through.size() == 2 && std::fabs(through[0].deep - 0.03) < 1e-9 && std::fabs(through[0].at.x - 1) < 0.02, "a corner 30 mm through a face is found twice, 30 mm deep");
    say(meet(make({{0, 0, 0}, {4, 0, 0}, {0, 0, 4}, {1, 0, 1}, {1, 2, 1}, {1.5, 2, 1}})).empty(), "a corner that only touches is left alone");
    say(meet(make({{0, 0, 0}, {4, 0, 0}, {0, 0, 4}, {3, -1, 3}, {3, 2, 3}, {3.5, 2, 3}})).empty(), "an edge that passes beside the face is left alone");
    World shared = make({{0, 0, 0}, {4, 0, 0}, {0, 0, 4}, {0, 0, 0}, {1, -1, 1}, {1, 1, 1}});
    shared.t[1][0] = 0;
    say(meet(shared).size() == 1, "a neighbour that folds back through the face is found once");
    World land = make({{0, 0, 0}, {4, 0, 0}, {0, 0, 4}, {1, -0.03, 1}, {1, 2, 1}, {1.5, 2, 1}});
    land.parts = {"none", "land", "land"};
    say(meet(land).empty(), "land through land is left out");
    return fine;
}

int main(int n, char** v) {
    if (!planted()) return 1;
    if (n < 3) return 0;
    World w = load(v[1]);
    auto rows = meet(w);
    std::string root = v[2];
    std::sort(rows.begin(), rows.end(), [](const Row& a, const Row& b) { return a.deep > b.deep; });
    std::map<std::pair<int, int>, std::pair<size_t, Row>> pairs;
    std::map<std::pair<std::string, std::string>, std::array<size_t, 3>> parts;
    FILE* all = fopen((root + "/edges.tsv").c_str(), "w");
    fprintf(all, "part\tpiece\tother part\tother piece\tdeep mm\tx\ty\tz\n");
    for (auto& r : rows) {
        size_t a = size_t(r.a), b = size_t(r.b);
        fprintf(all, "%s\t%s\t%s\t%s\t%.1f\t%.2f\t%.2f\t%.2f\n", w.parts[a].c_str(), w.names[a].c_str(), w.parts[b].c_str(), w.names[b].c_str(), r.deep * 1000, r.at.x, r.at.y, r.at.z);
        auto& q = pairs.try_emplace({std::min(r.a, r.b), std::max(r.a, r.b)}, 0, r).first->second;
        q.first++;
        auto& c = parts[{std::min(w.parts[a], w.parts[b]), std::max(w.parts[a], w.parts[b])}];
        c[0]++, c[1] += r.deep > 0.001, c[2] += r.deep > 0.01;
    }
    fclose(all);
    std::vector<std::pair<size_t, Row>> order;
    for (auto& [k, q] : pairs) order.push_back(q);
    std::sort(order.begin(), order.end(), [](auto& a, auto& b) { return a.second.deep > b.second.deep; });
    FILE* some = fopen((root + "/pieces.tsv").c_str(), "w");
    fprintf(some, "part\tpiece\tother part\tother piece\tedges\tdeepest mm\tx\ty\tz\n");
    for (auto& [c, r] : order) fprintf(some, "%s\t%s\t%s\t%s\t%zu\t%.1f\t%.2f\t%.2f\t%.2f\n", w.parts[size_t(r.a)].c_str(), w.names[size_t(r.a)].c_str(), w.parts[size_t(r.b)].c_str(), w.names[size_t(r.b)].c_str(), c, r.deep * 1000, r.at.x, r.at.y, r.at.z);
    fclose(some);
    printf("%zu crossings, %zu pairs of pieces\n%-28s %8s %8s %8s\n", rows.size(), order.size(), "parts", "all", "> 1 mm", "> 1 cm");
    for (auto& [k, c] : parts) printf("%-28s %8zu %8zu %8zu\n", (k.first + " / " + k.second).c_str(), c[0], c[1], c[2]);
}
