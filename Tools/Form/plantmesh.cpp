#include "plants.hpp"
int main(int c, char** a) {
    if (c < 7) { puts("plantmesh <plants.bin> <world.vmsh or -> <out.vmsh> <eye x> <y> <z> [near] [reach]"); return 64; }
    vector<Plant> ps; slurp(a[1], ps); V3 eye{atof(a[4]), atof(a[5]), atof(a[6])}; double near = c > 7 ? atof(a[7]) : 32, reach = c > 8 ? atof(a[8]) : 1100;
    vector<V3> p; vector<int> t; vector<uint8_t> kind; vector<int> tag;
    if (string(a[2]) != "-") { std::ifstream f(a[2], std::ios::binary); char m[4]; uint32_t nv, nt; f.read(m, 4); f.read((char*)&nv, 4); f.read((char*)&nt, 4); p.resize(nv); t.resize(nt * 3ull); kind.resize(nt); tag.resize(nt); f.read((char*)p.data(), nv * sizeof(V3)); f.read((char*)t.data(), nt * 12ull); f.read((char*)kind.data(), nt); f.read((char*)tag.data(), nt * 4ull); if (!f) { puts("world file cut short"); return 1; } }
    size_t before = t.size() / 3, n = 0; for (auto& q : ps) { double d = len(V3{q.x, q.y, q.z} - eye); if (d > reach) continue; Shape s; growPlant(q, plantLevel(q, d, near), s); if (s.t.empty()) continue; n++; int b = p.size(); p.insert(p.end(), s.p.begin(), s.p.end()); for (int k : s.t) t.push_back(k + b); }
    kind.resize(t.size() / 3, 0); tag.resize(t.size() / 3, 0); std::ofstream o(a[3], std::ios::binary); uint32_t nv = p.size(), nt = t.size() / 3; o.write("VMSH", 4); o.write((char*)&nv, 4); o.write((char*)&nt, 4); o.write((char*)p.data(), nv * sizeof(V3)); o.write((char*)t.data(), t.size() * 4); o.write((char*)kind.data(), nt); o.write((char*)tag.data(), nt * 4ull);
    printf("%zu plants, %zu plant triangles, %u in all\n", n, t.size() / 3 - before, nt);
}
