#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <numeric>
#include <queue>
#include <random>
#include <string>
#include <thread>
#include <vector>

using std::max;
using std::min;
using Grid = std::vector<float>;

constexpr int W = 512, H = 576, N = W * H;
constexpr float X0 = -256, Z0 = -312;
constexpr float BX = 0.133f, BY = 0.987f, BZ = -0.084f;

static float clampf(float v, float a, float b) { return max(a, min(b, v)); }
static float step(float a, float b, float x) { float t = clampf((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
static float mixf(float a, float b, float t) { return a + (b - a) * t; }

static float hash(int a, int b) {
    uint32_t v = uint32_t(a) * 198491317u + uint32_t(b) * 6542989u;
    v = (v ^ (v >> 16)) * 0x7feb352du;
    v = (v ^ (v >> 15)) * 0x846ca68bu;
    return float((v ^ (v >> 16)) >> 8) / 16777216.0f;
}

static float grad(float x, float z, int s) {
    int i = int(std::floor(x)), j = int(std::floor(z));
    float u = x - i, v = z - j;
    auto g = [&](int a, int b) { float t = hash(a + s * 101, b - s * 57) * 6.2831853f; return std::cos(t) * (x - a) + std::sin(t) * (z - b); };
    float s1 = u * u * u * (u * (u * 6 - 15) + 10), t1 = v * v * v * (v * (v * 6 - 15) + 10);
    return mixf(mixf(g(i, j), g(i + 1, j), s1), mixf(g(i, j + 1), g(i + 1, j + 1), s1), t1) * 1.5f;
}

static float fbm(float x, float z, int s, int octaves, float gain = 0.5f) {
    float r = 0, a = 1, t = 0;
    for (int k = 0; k < octaves; k++) {
        r += grad(x, z, s + k) * a;
        t += a;
        a *= gain;
        float q = x * 1.63f - z * 1.17f;
        z = x * 1.17f + z * 1.63f + 3.1f;
        x = q;
    }
    return r / t;
}

static float at(const Grid& h, float x, float z) {
    float u = clampf(x - X0, 0, W - 1.001f), v = clampf(z - Z0, 0, H - 1.001f);
    int i = int(u), j = int(v);
    u -= i; v -= j;
    int k = j * W + i;
    return mixf(mixf(h[k], h[k + 1], u), mixf(h[k + W], h[k + W + 1], u), v);
}

struct Spot { float x, z, h, w; };
struct Zone { const char* name; float x, z, r, h; };
static const Zone zones[] = {
    {"Camp road", 0, 78, 30, 0}, {"West field", -30, 30, 18, 0}, {"Middle field", 0, 30, 18, 0}, {"East field", 30, 30, 18, 0},
    {"Mill meadow", 78, 26, 20, -1.5f}, {"Sheep track", -80, 12, 16, 6}, {"West shoulder", -84, -34, 20, 15}, {"High pasture", -78, -88, 22, 19},
    {"Stream gully", 80, -34, 13, 1}, {"Upper stream", 82, -92, 13, 12}, {"Pass road", 8, -132, 24, 17},
    {"West ward", -30, -20, 14, 0}, {"Middle ward", 0, -22, 16, 0}, {"East ward", 30, -20, 14, 0}, {"West terrace", -34, -66, 14, 7}, {"East terrace", 36, -66, 14, 7},
    {"North ward", 4, -91, 9, 13}, {"Keep court", 0, -70, 12, 10}, {"Terrace front", 0, -50, 12, 6},
    {"West ridge", -128, -28, 12, 40}, {"Scree saddle", -122, -118, 12, 46}, {"East crags", 128, -62, 11, 36}};
struct Pad { const char* name; float x, z, w, d, turn, h; };
static const Pad pads[] = {{"Great barn", 70, 40, 18, 9, 0.35f, -1.2f}, {"Log cabin", -88, 22, 9, 6, -0.5f, 6.5f}, {"Water mill", 94, 14, 10, 8, 0.1f, -1.4f}, {"Farmhouse", 84, 44, 12, 7, 0.9f, -1.2f}, {"Watch hut", -97, -26, 6, 5, 0.2f, 15.6f}, {"Sheepfold", -92, -100, 14, 10, 0.6f, 19.6f}, {"Toll house", 26, -142, 10, 7, 0, 17.2f}, {"Ridge shelter", -126, -114, 5, 4, 0.4f, 46}};
static float padNear(const Pad& p, float x, float z) {
    float c = std::cos(p.turn), n = std::sin(p.turn), dx = x - p.x, dz = z - p.z;
    return std::hypot(max(0.0f, std::fabs(dx * c - dz * n) - p.w / 2 - 1), max(0.0f, std::fabs(dx * n + dz * c) - p.d / 2 - 1));
}
struct Path { int from, to; float width, pace; };
static const Path paths[] = {{0, 4, 14, 0.85f}, {0, 5, 9, 0.65f}, {1, 5, 12, 0.7f}, {3, 4, 14, 0.8f}, {5, 6, 8, 0.5f}, {6, 7, 14, 0.7f}, {7, 10, 12, 0.65f}, {4, 8, 7, 0.55f}, {8, 9, 5, 0.4f}, {9, 10, 8, 0.55f},
    {5, 19, 4, 0.3f}, {19, 6, 4, 0.3f}, {19, 20, 3, 0.25f}, {20, 7, 4, 0.3f}, {20, 10, 3, 0.25f}, {4, 21, 3, 0.25f}, {21, 9, 3, 0.25f}};
static const Spot circuit[] = {{-44, 0, 0, 0}, {44, 0, 0, 0}, {56, -52, 0, 0}, {46, -100, 0, 0}, {-46, -96, 0, 0}, {-54, -44, 0, 0}};
static const std::vector<std::vector<Spot>> streams = {
    {{168, -206, 88, 0.6f}, {142, -172, 56, 0.8f}, {112, -142, 27, 1.0f}, {92, -112, 14.6f, 1.2f}, {86, -92, 10.6f, 1.4f}, {84, -64, 5.0f, 1.5f}, {84, -34, -0.3f, 1.7f}, {94, -8, -1.7f, 2.0f}, {102.5f, 5, -2.2f, 2.2f}, {104, 16, -2.5f, 2.3f}, {104, 46, -3.1f, 2.5f}, {86, 78, -3.7f, 2.7f}, {60, 104, -4.3f, 2.9f}, {30, 142, -5.6f, 3.2f}, {24, 190, -7.3f, 3.6f}, {40, 230, -8.8f, 3.9f}, {34, 270, -10.4f, 4.2f}},
    {{-186, 8, 84, 0.5f}, {-150, 30, 46, 0.7f}, {-120, 46, 21, 0.9f}, {-96, 54, 7.5f, 1.1f}, {-74, 66, 0.4f, 1.3f}, {-58, 96, -1.9f, 1.5f}, {-30, 121, -3.3f, 1.7f}, {2, 132, -4.5f, 1.9f}, {30, 142, -5.5f, 2.0f}},
    {{-84, -196, 62, 0.5f}, {-58, -180, 32, 0.8f}, {-30, -186, 13.5f, 1.1f}, {-22, -214, 8.8f, 1.5f}, {-34, -256, 4.0f, 1.9f}, {-20, -320, -2.0f, 2.3f}}};
static const std::vector<Spot> north = {{8, -132, 17, 11}, {4, -160, 15.6f, 10}, {-4, -200, 12.4f, 12}, {-12, -250, 7.6f, 14}, {-4, -320, 0.6f, 16}};
static const std::vector<Spot> south = {{0, 78, 0, 26}, {-4, 108, -1.3f, 24}, {4, 150, -3.0f, 22}, {-6, 200, -5.0f, 24}, {4, 270, -8.0f, 28}};

static float along(const std::vector<Spot>& line, float x, float z, float& h, float& w) {
    float best = 1e9f;
    for (size_t k = 1; k < line.size(); k++) {
        const Spot &a = line[k - 1], &b = line[k];
        float dx = b.x - a.x, dz = b.z - a.z, t = clampf(((x - a.x) * dx + (z - a.z) * dz) / (dx * dx + dz * dz), 0, 1);
        float d = std::hypot(x - a.x - t * dx, z - a.z - t * dz);
        if (d < best) { best = d; h = mixf(a.h, b.h, t); w = mixf(a.w, b.w, t); }
    }
    return best;
}

static bool inner(float x, float z) {
    bool in = false;
    for (int i = 0, j = 5; i < 6; j = i++)
        if ((circuit[i].z > z) != (circuit[j].z > z) && x < (circuit[j].x - circuit[i].x) * (z - circuit[i].z) / (circuit[j].z - circuit[i].z) + circuit[i].x) in = !in;
    return in;
}

static float wallNear(float x, float z) {
    float best = 1e9f;
    for (int i = 0; i < 6; i++) { float h, w; best = min(best, along({circuit[i], circuit[(i + 1) % 6]}, x, z, h, w)); }
    return best;
}

static bool hold(float x, float z, float& h, float& rough) {
    rough = 0;
    if (inner(x, z)) {
        if (z > -42) h = 0;
        else if (std::fabs(x) < 20 && z < -58 && z > -84) h = 10;
        else if (z < -84) h = 13;
        else h = 6 + step(12, 26, std::fabs(x));
        return true;
    }
    if (std::fabs(x) <= 47.5f && z > -2 && z <= 76.5f) { h = 0; return true; }
    { float q, w, d = along({{-73, -34.5f, 15, 5}, {-55.5f, -35.7f, 0, 5}}, x, z, q, w); if (d < w * 0.5f + 0.6f * fbm(x * 0.2f, z * 0.2f, 330, 2) && x > -73) { h = q; rough = 0.2f; return true; } }
    for (const Pad& q : pads) if (padNear(q, x, z) < 1.8f) { h = q.h; return true; }
    for (const Zone& q : zones) if (std::hypot(x - q.x, z - q.z) < q.r * (q.h < 0 ? 0.92f : 0.72f)) { h = q.h; rough = q.r < 12.5f && q.h > 30 ? 0.35f : 0.12f; return true; }
    float best = 1e9f;
    for (const Path& p : paths) {
        const Zone &a = zones[p.from], &b = zones[p.to];
        float l = std::hypot(b.x - a.x, b.z - a.z), ra = min(a.r * 0.72f, l * 0.45f) / l, rb = min(b.r * 0.72f, l * 0.45f) / l;
        float bend = p.pace < 0.35f ? 5.5f : 2.5f, wx = x + bend * fbm(x * 0.045f, z * 0.045f, 300, 2), wz = z + bend * fbm(x * 0.045f, z * 0.045f, 310, 2);
        float t = clampf(((wx - a.x) * (b.x - a.x) + (wz - a.z) * (b.z - a.z)) / (l * l), 0, 1);
        float d = std::hypot(wx - a.x - t * (b.x - a.x), wz - a.z - t * (b.z - a.z)) / (p.width * 0.5f);
        if (d < 1 && d < best) { best = d; h = mixf(a.h, b.h, clampf((t - ra) / (1 - ra - rb), 0, 1)); rough = p.pace < 0.35f ? 1 : 0.2f; }
    }
    if (best < 1) return true;
    float w;
    for (const auto* line : {&north, &south}) { float q, d = along(*line, x, z, q, w); if (d < w && (z > 76 || z < -140)) { h = q; rough = 0.3f; return true; } }
    return false;
}

static float play(float x, float z) { return max(max(std::fabs(x) - 47.5f, -2 - z), z - 76.5f); }

struct Flow {
    std::vector<int> to, order;
    Grid area, length;
};

static Flow route(Grid& h, const std::vector<char>& base) {
    Flow f;
    f.to.resize(N); f.order.reserve(N); f.area.assign(N, 1); f.length.assign(N, 1);
    std::vector<char> seen(N, 0);
    using Item = std::pair<float, int>;
    std::priority_queue<Item, std::vector<Item>, std::greater<Item>> open;
    for (int k = 0; k < N; k++) if (base[k]) { open.push({h[k], k}); seen[k] = 1; f.to[k] = k; }
    const int dx[8] = {1, 1, 0, -1, -1, -1, 0, 1}, dz[8] = {0, 1, 1, 1, 0, -1, -1, -1};
    while (!open.empty()) {
        int k = open.top().second;
        open.pop();
        f.order.push_back(k);
        int i = k % W, j = k / W;
        for (int q = 0; q < 8; q++) {
            int a = i + dx[q], b = j + dz[q];
            if (a < 0 || b < 0 || a >= W || b >= H) continue;
            int m = b * W + a;
            if (seen[m]) continue;
            seen[m] = 1;
            f.to[m] = k;
            f.length[m] = q & 1 ? 1.4142f : 1;
            if (h[m] <= h[k]) h[m] = h[k] + 1e-4f * f.length[m];
            open.push({h[m], m});
        }
    }
    for (int k : f.order) {
        if (base[k]) continue;
        int i = k % W, j = k / W;
        float best = 0;
        for (int q = 0; q < 8; q++) {
            int a = i + dx[q], b = j + dz[q];
            if (a < 0 || b < 0 || a >= W || b >= H) continue;
            int m = b * W + a;
            float l = q & 1 ? 1.4142f : 1, s = (h[k] - h[m]) / l;
            if (s > best) { best = s; f.to[k] = m; f.length[k] = l; }
        }
    }
    std::vector<int> rank = f.order;
    std::stable_sort(rank.begin(), rank.end(), [&](int a, int b) { return h[a] < h[b]; });
    f.order = rank;
    for (int n = N - 1; n >= 0; n--) { int k = f.order[n]; if (f.to[k] != k) f.area[f.to[k]] += f.area[k]; }
    return f;
}

static void incise(Grid& h, const std::vector<char>& base, const Grid& lift, const Grid& soft, const Grid& limit, float dt, float power) {
    Flow f = route(h, base);
    for (int k : f.order) {
        if (base[k]) continue;
        float c = soft[k] * std::pow(max(0.0f, f.area[k] - 220), power) * dt / f.length[k];
        h[k] = min((h[k] + lift[k] * dt + c * h[f.to[k]]) / (1 + c), h[f.to[k]] + limit[k] * f.length[k]);
    }
}

static void creep(Grid& h, const std::vector<char>& base, const Grid& limit, int passes) {
    Grid d(N);
    for (int n = 0; n < passes; n++) {
        std::fill(d.begin(), d.end(), 0);
        for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
            int k = j * W + i;
            const int a[4] = {i + 1 < W ? k + 1 : k, j + 1 < H ? k + W : k, i + 1 < W && j + 1 < H ? k + W + 1 : k, i > 0 && j + 1 < H ? k + W - 1 : k};
            for (int q = 0; q < 4; q++) {
                float l = q > 1 ? 1.4142f : 1, s = h[k] - h[a[q]], cap = 0.5f * (limit[k] + limit[a[q]]) * l;
                float move = s > cap ? (s - cap) * 0.12f : s < -cap ? (s + cap) * 0.12f : 0;
                d[k] -= move; d[a[q]] += move;
            }
        }
        for (int k = 0; k < N; k++) if (!base[k]) h[k] += d[k];
    }
}

static void slide(const Grid& rock, Grid& loose, const std::vector<char>& base, float rest, int passes) {
    Grid d(N);
    const int dx[8] = {1, 1, 0, -1, -1, -1, 0, 1}, dz[8] = {0, 1, 1, 1, 0, -1, -1, -1};
    for (int n = 0; n < passes; n++) {
        std::fill(d.begin(), d.end(), 0);
        for (int j = 1; j < H - 1; j++) for (int i = 1; i < W - 1; i++) {
            int k = j * W + i;
            if (loose[k] <= 1e-4f) continue;
            float h = rock[k] + loose[k], total = 0, peak = 0, drop[8];
            for (int q = 0; q < 8; q++) {
                int m = (j + dz[q]) * W + i + dx[q];
                float over = h - rock[m] - loose[m] - rest * (q & 1 ? 1.4142f : 1);
                drop[q] = max(0.0f, over);
                total += drop[q];
                peak = max(peak, drop[q]);
            }
            if (total <= 0) continue;
            float move = min(loose[k], peak * 0.5f);
            d[k] -= move;
            for (int q = 0; q < 8; q++) if (drop[q] > 0) d[(j + dz[q]) * W + i + dx[q]] += move * drop[q] / total;
        }
        for (int k = 0; k < N; k++) loose[k] = base[k] ? 0 : max(0.0f, loose[k] + d[k]);
    }
}

static void rain(Grid& rock, Grid& loose, int count, uint32_t seed) {
    std::mt19937 rng(seed);
    std::uniform_real_distribution<float> u(0, 1);
    for (int n = 0; n < count; n++) {
        float x = 2 + u(rng) * (W - 5), z = 2 + u(rng) * (H - 5), vx = 0, vz = 0, speed = 1, water = 1, load = 0;
        for (int life = 0; life < 90; life++) {
            int i = int(x), j = int(z), k = j * W + i;
            float a = x - i, b = z - j;
            auto top = [&](int m) { return rock[m] + loose[m]; };
            float h00 = top(k), h10 = top(k + 1), h01 = top(k + W), h11 = top(k + W + 1);
            float gx = mixf(h10 - h00, h11 - h01, b), gz = mixf(h01 - h00, h11 - h10, a);
            float h = mixf(mixf(h00, h10, a), mixf(h01, h11, a), b);
            vx = vx * 0.12f - gx * 0.88f; vz = vz * 0.12f - gz * 0.88f;
            float l = std::sqrt(vx * vx + vz * vz);
            if (l < 1e-5f) break;
            vx /= l; vz /= l;
            x += vx; z += vz;
            if (x < 2 || z < 2 || x > W - 4 || z > H - 4) break;
            int p = int(z) * W + int(x);
            float c = x - int(x), e = z - int(z);
            float next = mixf(mixf(top(p), top(p + 1), c), mixf(top(p + W), top(p + W + 1), c), e), fall = next - h;
            float room = max(-fall, 0.015f) * speed * water * 3.2f;
            float w[4] = {(1 - a) * (1 - b), a * (1 - b), (1 - a) * b, a * b};
            int m[4] = {k, k + 1, k + W, k + W + 1};
            if (load > room || fall > 0) {
                float drop = fall > 0 ? min(fall, load) : (load - room) * 0.22f;
                load -= drop;
                for (int q = 0; q < 4; q++) loose[m[q]] += drop * w[q];
            } else {
                float dig = min((room - load) * 0.16f, -fall);
                for (int q = 0; q < 4; q++) {
                    float take = dig * w[q], soft = min(loose[m[q]], take);
                    loose[m[q]] -= soft;
                    float hard = (take - soft) * 0.03f;
                    rock[m[q]] -= hard;
                    load += soft + hard;
                }
            }
            speed = std::sqrt(clampf(speed * speed - fall * 3, 0.05f, 30));
            water *= 0.975f;
        }
    }
}

static float ledge(float bed, int s) {
    float r = 0;
    for (auto [thick, amount] : {std::pair<float, float>{13.0f, 0.62f}, {5.2f, 0.62f}}) {
        float q = bed / thick, i = std::floor(q), f = q - i, hard = 0.30f + 0.38f * hash(int(i), 911 + s + int(thick * 10));
        float shaped = f < hard ? f * 0.30f / hard * 0.5f : 0;
        shaped = f < hard ? f / hard * 0.12f : 0.12f + (f - hard) / (1 - hard) * 0.88f;
        r += (shaped - f) * thick * amount;
    }
    return r;
}

static void joint(float x, float z, float size, int s, float& cx, float& cz, float& id) {
    const float c = 0.848f, n = 0.530f;
    float u = (x * c + z * n) / size, v = (z * c - x * n) / (size * 1.45f), best = 9;
    int i = int(std::floor(u)), j = int(std::floor(v));
    for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) {
        float p = i + a + 0.15f + 0.7f * hash(i + a + s, j + b), q = j + b + 0.15f + 0.7f * hash(i + a, j + b + s + 77);
        float d = max(std::fabs(u - p), std::fabs(v - q)) + 0.25f * (std::fabs(u - p) + std::fabs(v - q));
        if (d < best) { best = d; id = hash(i + a + 5 * s, j + b - s); float e = p * size, g = q * size * 1.45f; cx = e * c - g * n; cz = e * n + g * c; }
    }
}

static float slopeAt(const Grid& h, int k) {
    int i = k % W, j = k / W;
    float gx = (h[j * W + min(W - 1, i + 1)] - h[j * W + max(0, i - 1)]) / 2, gz = (h[min(H - 1, j + 1) * W + i] - h[max(0, j - 1) * W + i]) / 2;
    return std::sqrt(gx * gx + gz * gz);
}

struct Vec { float x, y, z; };
static Vec operator+(Vec a, Vec b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static Vec operator*(Vec a, float s) { return {a.x * s, a.y * s, a.z * s}; }
static float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static Vec unit(Vec a) { return a * (1 / std::sqrt(dot(a, a))); }
static Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }

static float block(float x, float z) {
    float w = wallNear(x, z);
    if (w < 2) return (z > -10 ? 0 : z > -60 ? 4 : 13) + 7.5f;
    if (std::fabs(x) < 14 && z < -61 && z > -81) return 34;
    return -99;
}

static void picture(const Grid& h, const Grid& sky, const std::string& name, float fx, float fz, float angle, float pitch, float far, const std::vector<uint8_t>* tint) {
    const int w = 1200, t = 750;
    std::vector<uint8_t> out(size_t(w) * t * 3);
    float ty = min(2.0f, 0.63f + far * 0.035f);
    Vec aim{fx, ty, fz}, eye{fx + std::sin(angle) * far * std::cos(pitch), far * std::sin(pitch) + ty, fz + std::cos(angle) * far * std::cos(pitch)};
    eye.y = max(eye.y, at(h, eye.x, eye.z) + 4);
    Vec f = unit(aim + eye * -1), r = unit(cross(f, {0, 1, 0})), u = cross(r, f), sun = unit({-0.70f, 0.66f, -0.27f});
    float k = std::tan(24 * 3.14159265f / 180);
    auto ground = [&](float x, float z) { return max(at(h, x, z), block(x, z)); };
    auto rows = [&](int from, int to) {
        for (int j = from; j < to; j++) for (int i = 0; i < w; i++) {
            Vec d = unit(f + r * ((i + 0.5f - w / 2.0f) / (t / 2.0f) * k) + u * ((t / 2.0f - j - 0.5f) / (t / 2.0f) * k));
            float s = 1, last = 1;
            bool hit = false;
            while (s < 520) {
                Vec p = eye + d * s;
                if (p.x < X0 || p.x > X0 + W - 1 || p.z < Z0 || p.z > Z0 + H - 1) { if (s > 200) break; }
                float gap = p.y - ground(p.x, p.z);
                if (gap < 0) { hit = true; break; }
                last = s;
                s += max(0.12f + s * 0.0012f, gap * 0.25f);
            }
            float c[3] = {0.30f, 0.36f, 0.46f};
            if (hit) {
                for (int n = 0; n < 9; n++) { float m = (s + last) / 2; Vec p = eye + d * m; (p.y < ground(p.x, p.z) ? s : last) = m; }
                Vec p = eye + d * s;
                Vec n = unit({ground(p.x - 0.5f, p.z) - ground(p.x + 0.5f, p.z), 1, ground(p.x, p.z - 0.5f) - ground(p.x, p.z + 0.5f)});
                float lit = max(0.0f, dot(n, sun));
                for (float q = 0.7f; q < 180 && lit > 0; q += 0.5f + q * 0.02f) { Vec o = p + n * 0.25f + sun * q; if (o.y < ground(o.x, o.z)) lit = 0; }
                float open = at(sky, p.x, p.z) * (0.65f + 0.35f * n.y), fog = 1 - std::exp(-std::pow(max(0.0f, s - 100) / 420, 1.2f));
                float base[3] = {0.5f, 0.5f, 0.5f};
                if (tint && block(p.x, p.z) < -90) {
                    int m = int(clampf(p.z - Z0 + 0.5f, 0, H - 1)) * W + int(clampf(p.x - X0 + 0.5f, 0, W - 1));
                    for (int q = 0; q < 3; q++) base[q] = (*tint)[m * 3 + q] / 255.0f;
                }
                for (int q = 0; q < 3; q++) c[q] = mixf(base[q] * (lit * 1.15f + open * (0.34f + 0.05f * q)), c[q], fog);
            }
            for (int q = 0; q < 3; q++) out[(size_t(j) * w + i) * 3 + q] = uint8_t(clampf(std::pow(c[q], 1 / 2.2f), 0, 1) * 255);
        }
    };
    std::vector<std::thread> crew;
    for (int n = 0; n < 12; n++) crew.emplace_back(rows, t * n / 12, t * (n + 1) / 12);
    for (auto& c : crew) c.join();
    FILE* file = std::fopen(("out/" + name + ".ppm").c_str(), "wb");
    std::fprintf(file, "P6\n%d %d\n255\n", w, t);
    std::fwrite(out.data(), 1, out.size(), file);
    std::fclose(file);
}

static void relax(Grid& h, const std::vector<char>& held, int passes) {
    for (int n = 0; n < passes; n++) for (int j = 0; j < H; j++) for (int i = (j + n) & 1; i < W; i += 2) {
        int k = j * W + i;
        if (held[k]) continue;
        float m = (h[j * W + max(0, i - 1)] + h[j * W + min(W - 1, i + 1)] + h[max(0, j - 1) * W + i] + h[min(H - 1, j + 1) * W + i]) / 4;
        h[k] += (m - h[k]) * 1.93f;
    }
}

static void distance(const Grid& near) {
    constexpr float C = 6, OX = -1536, OZ = -1752;
    static const std::vector<Spot> floors[] = {
        {{34, 246, -9.4f, 26}, {130, 600, -20, 44}, {20, 1000, -33, 60}, {170, 1760, -62, 90}},
        {{-16, -290, -0.5f, 22}, {-130, -640, -15, 38}, {60, -1100, -32, 54}, {-120, -1800, -66, 80}},
        {{130, 600, -20, 20}, {520, 520, 40, 18}, {980, 690, 190, 12}}, {{20, 1000, -33, 22}, {-460, 900, 50, 18}, {-900, 620, 230, 10}},
        {{-130, -640, -15, 20}, {-560, -760, 60, 16}, {-1000, -560, 260, 10}}, {{60, -1100, -32, 22}, {540, -960, 70, 18}, {960, -640, 280, 10}}};
    Grid h(N), lift(N), soft(N), none(N, 0), limit(N), floor(N), reach(N);
    std::vector<char> base(N, 0);
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = OX + i * C, z = OZ + j * C, best = 1e9f;
        for (const auto& line : floors) { float q, w, d = along(line, x + 50 * fbm(x * 0.004f, z * 0.004f, 400, 3), z + 50 * fbm(x * 0.004f, z * 0.004f, 410, 3), q, w) - w; if (d < best) { best = d; floor[k] = q; } }
        reach[k] = best;
        bool home = std::fabs(x) < 243 && z > -291 && z < 246;
        base[k] = home || best < 0;
        h[k] = home ? at(near, x, z) : best < 0 ? floor[k] : floor[k] + best * 0.25f + 14 * (1 + fbm(x * 0.01f, z * 0.01f, 420, 4));
        float massif = 0.75f + 0.75f * fbm(x * 0.0016f, z * 0.0016f, 430, 3) + 0.30f * fbm(x * 0.006f, z * 0.006f, 440, 2);
        lift[k] = 2.6f * max(0.08f, massif) * step(-20, 420, best);
        soft[k] = 0.075f * (1 + 0.6f * fbm(x * 0.006f, z * 0.006f, 450, 3));
        limit[k] = C * (0.86f + 0.75f * fbm(x * 0.005f, z * 0.005f, 460, 3));
    }
    for (int n = 0; n < 150; n++) { incise(h, base, lift, soft, limit, 6.5f, 0.42f); creep(h, base, limit, 1); }
    creep(h, base, limit, 60);
    for (int k = 0; k < N; k++) if (!base[k]) h[k] += C * 0.55f * fbm((k % W) * 0.21f, (k / W) * 0.21f, 470, 4) * step(20, 160, reach[k]);
    Grid order = h; std::sort(order.begin(), order.end());
    std::printf("distance height"); for (int p : {0, 10, 25, 50, 75, 90, 99, 100}) std::printf(" p%d %.0f", p, order[size_t(N - 1) * p / 100]); std::printf("\n");
    FILE* file = std::fopen("out/distance.raw", "wb");
    for (int j = 1; j < H; j += 3) for (int i = 1; i < W; i += 3) { uint16_t v = uint16_t(clampf((h[j * W + i] + 100) * 8, 0, 65535)); std::fwrite(&v, 2, 1, file); }
    std::fclose(file);
    Grid sky(N, 0.8f), view = h; for (float& v : view) v /= C;
    picture(view, sky, "distance", 0, 0, 0.6f, 0.55f, 280, nullptr);
}

int main() {
    Grid ground(N, 8), rough(N), far(N, 999), h(N), lift(N), soft(N), none(N, 0), limit(N);
    std::vector<char> held(N, 0), base(N, 0);
    for (int k = 0; k < N; k++) { float q, r; if (hold(X0 + k % W, Z0 + k / W, q, r)) { held[k] = 1; ground[k] = q; rough[k] = r; far[k] = 0; } }
    for (int j = 1; j < H - 1; j++) for (int i = 1; i < W - 1; i++) { int k = j * W + i; far[k] = min({far[k], far[k - 1] + 1, far[k - W] + 1, far[k - W - 1] + 1.4142f, far[k - W + 1] + 1.4142f}); }
    for (int j = H - 2; j > 0; j--) for (int i = W - 2; i > 0; i--) { int k = j * W + i; far[k] = min({far[k], far[k + 1] + 1, far[k + W] + 1, far[k + W + 1] + 1.4142f, far[k + W - 1] + 1.4142f}); }
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) if (!i || !j || i == W - 1 || j == H - 1) { int a = clampf(i, 1, W - 2), b = clampf(j, 1, H - 2); if (!held[j * W + i]) far[j * W + i] = far[b * W + a] + 1; }
    relax(ground, held, 1400);
    base = held;
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = X0 + i, z = Z0 + j;
        float band = 1 - step(34, 62, std::fabs(z + 62 + 0.15f * x)), fault = std::exp(-std::pow((z - 50 - 0.19f * (x + 110)) / 7, 2));
        float massif = 0.72f + 0.55f * fbm(x * 0.0072f, z * 0.0072f, 3, 3) + 0.30f * band;
        massif += 0.34f * std::exp(-(std::pow((x - 178) / 48, 2) + std::pow((z + 128) / 62, 2))) + 0.28f * std::exp(-(std::pow((x + 196) / 52, 2) + std::pow((z + 60) / 58, 2)));
        lift[k] = max(0.05f, massif) * (1 - 0.40f * step(60, 230, z));
        soft[k] = 0.085f * (1 + 0.5f * fbm(x * 0.03f, z * 0.03f, 40, 3)) * (1 - 0.45f * band) * (1 + 1.5f * fault);
        h[k] = far[k] * 0.4f + 2 * (fbm(x * 0.05f, z * 0.05f, 21, 4) + 1);
        limit[k] = 1.02f + 0.75f * fbm(x * 0.022f, z * 0.022f, 44, 4) + 0.35f * fbm(x * 0.07f, z * 0.07f, 47, 3) + 0.25f * band;
        if (base[k]) h[k] = 0;
    }
    for (int n = 0; n < 130; n++) { incise(h, base, lift, soft, limit, 1.1f, 0.42f); creep(h, base, limit, 1); }
    Grid sorted = h;
    std::nth_element(sorted.begin(), sorted.begin() + N * 97 / 100, sorted.end());
    float scale = 92 / sorted[N * 97 / 100];
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = X0 + i, z = Z0 + j, d = far[k];
        if (held[k]) { h[k] = ground[k]; continue; }
        float wave = d + 5.5f * fbm(x * 0.028f, z * 0.028f, 60, 4) * step(0, 14, d);
        float brink = (27 + 15 * fbm(x * 0.013f, z * 0.013f, 70, 3)) * (1 - 0.55f * step(60, 230, z)) * (1 - 0.35f * step(-190, -290, z));
        h[k] = ground[k] + h[k] * scale * step(6, 64, d) + brink * (0.22f * step(3, 16, wave) + 0.78f * step(12, 50, wave)) + max(0.0f, wave) * 0.05f;
        float q, w, near = 1e9f, bed = 0;
        for (const auto& line : streams) { float e = along(line, x, z, q, w); if (e < near) { near = e; bed = q; } }
        float swell = bed + max(0.0f, near - 3) * (0.42f + 0.012f * near) + 1.2f;
        h[k] = min(h[k], mixf(swell, h[k], step(10, 46, near)));
    }
    std::fill(limit.begin(), limit.end(), 2.6f);
    for (int n = 0; n < 5; n++) incise(h, base, none, soft, limit, 0.7f, 0.42f);
    for (int k = 0; k < N; k++) limit[k] = 0.74f + 2.2f * step(0.0f, 0.36f, fbm((X0 + k % W) * 0.021f, (Z0 + k / W) * 0.021f, 48, 3)) + 0.35f * fbm((X0 + k % W) * 0.08f, (Z0 + k / W) * 0.08f, 49, 2);
    creep(h, base, limit, 420);
    for (int n = 0; n < 11; n++) {
        Grid blur = h;
        for (int j = 1; j < H - 1; j++) for (int i = 1; i < W - 1; i++) {
            int k = j * W + i;
            if (!base[k]) blur[k] = h[k] * 0.4f + (h[k - 1] + h[k + 1] + h[k - W] + h[k + W]) * 0.15f;
        }
        h = blur;
    }
    Grid rock(N), loose(N, 0);
    for (int k = 0; k < N; k++) {
        float x = X0 + k % W, z = Z0 + k / W, s = slopeAt(h, k);
        rock[k] = h[k];
        if (base[k]) continue;
        float warp = 1.6f * fbm(x * 0.03f, z * 0.03f, 90, 3), v = h[k];
        float bare = step(0.55f, 1.05f, s) * step(1, 5, far[k]);
        for (float size : {31.0f, 15.0f, 6.5f}) {
            float cx, cz, id;
            joint(x + 1.5f * fbm(x * 0.1f, z * 0.1f, 95, 2), z, size, int(size), cx, cz, id);
            float gap = at(h, cx, cz) - h[k];
            v += (clampf(gap, -size * 0.6f, size * 0.6f) * 0.30f + (id - 0.5f) * size * 0.19f) * bare;
        }
        v += ledge(v * BY + x * BX + z * BZ + warp, 0) * bare;
        rock[k] = v + 2.0f * fbm(x * 0.13f, z * 0.13f, 130, 4, 0.72f) * bare;
    }
    for (int round = 0; round < 7; round++) {
        Grid top(N);
        for (int k = 0; k < N; k++) top[k] = rock[k] + loose[k];
        Grid copy = top;
        Flow f = route(copy, base);
        for (int k = 0; k < N; k++) {
            float s = slopeAt(top, k);
            float shed = step(0.95f, 1.9f, s) * 0.26f * (0.55f + 0.22f * std::log2(1 + min(400.0f, f.area[k]) * 0.05f));
            if (!base[k]) { rock[k] -= shed * 0.10f; loose[k] += shed; }
        }
        slide(rock, loose, base, 0.68f, 90);
        rain(rock, loose, 22000, 500 + round);
        for (int k = 0; k < N; k++) if (base[k]) { rock[k] = h[k]; loose[k] = 0; }
    }
    slide(rock, loose, base, 0.70f, 160);

    Grid top(N), sed(N), wet(N), snow(N), sky(N), channel(N, 0);
    auto fixed = [&](float x, float z) { return inner(x, z) || play(x, z) <= 0; };
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = X0 + i, z = Z0 + j;
        top[k] = rock[k] + loose[k];
        if (fixed(x, z)) continue;
        float soften = step(0, 5, min(wallNear(x, z), max(0.0f, play(x, z))));
        if (held[k]) {
            float bed = top[k] * BY + x * BX + z * BZ;
            top[k] += soften * (rough[k] >= 1 ? 1.25f * fbm(x * 0.16f, z * 0.16f, 160, 4, 0.7f) + ledge(bed * 2.4f, 5) * 0.16f : (0.35f + rough[k]) * fbm(x * 0.07f, z * 0.07f, 165, 3));
        }
        if (z > 92) {
            float arc = std::hypot(x * 0.72f, z - 20), moraine = 4.6f * std::exp(-std::pow((arc - 116) / 6.5f, 2)) * (0.75f + 0.8f * fbm(x * 0.05f, z * 0.05f, 170, 3)) + 2.6f * std::exp(-std::pow((arc - 158) / 8, 2)) * (0.7f + 0.9f * fbm(x * 0.05f, z * 0.05f, 172, 3));
            float q, w, road = along(south, x, z, q, w);
            top[k] += max(0.0f, moraine) * step(4, 15, road);
        }
        float fan = std::hypot((x + 78) * 0.9f, z - 60);
        top[k] += max(0.0f, 2.4f - fan * 0.10f) * soften * step(0, 10, std::hypot(x + 80, z - 12) - 14);
    }
    for (int pass = 0; pass < 3; pass++) {
        Grid blur = top;
        for (int j = 1; j < H - 1; j++) for (int i = 1; i < W - 1; i++) {
            int k = j * W + i;
            if (fixed(X0 + i, Z0 + j) || rough[k] >= 1) continue;
            float seam = held[k] ? 0.8f : 1 - step(2, 6, far[k]);
            blur[k] = mixf(top[k], top[k] * 0.4f + (top[k - 1] + top[k + 1] + top[k - W] + top[k + W]) * 0.15f, seam);
        }
        top = blur;
    }
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = X0 + i, z = Z0 + j;
        if (fixed(x, z)) continue;
        for (const auto& line : streams) {
            float bed, w, mx = x + 2.4f * fbm(x * 0.05f, z * 0.05f, 180, 2), mz = z + 2.4f * fbm(x * 0.05f, z * 0.05f, 185, 2), d = along(line, mx, mz, bed, w);
            float bank = bed + 0.25f + max(0.0f, d - w * 1.25f) * 0.62f;
            if (d < 12) { top[k] = d < w ? bed : min(top[k], max(bed, bank)); if (d < w * 1.25f) { top[k] = min(top[k], bed + 0.25f * step(w, w * 1.25f, d)); channel[k] = max(channel[k], 1 - step(w * 0.8f, w * 1.25f, d)); } }
        }
    }
    Grid copy = top;
    std::vector<char> out(N, 0);
    for (int k = 0; k < N; k++) { float x = X0 + k % W, z = Z0 + k / W; if (inner(x, z) || (channel[k] > 0.9f && (k / W < 1 || k / W > H - 2))) out[k] = 1; if (play(x, z) <= 0) copy[k] = 0.02f * (80 - z) / 80 + 0.01f * std::fabs(x) / -47; }
    Flow f = route(copy, out);
    float filled = 0; int ponds = 0;
    float beds[8] = {};
    for (int q = 0; q < 8; q++) beds[q] = pads[q].h;
    for (int k = 0; k < N; k++) for (int q = 0; q < 8; q++) { float x = X0 + k % W, z = Z0 + k / W, e = padNear(pads[q], x, z); if (e < 5 && !fixed(x, z) && channel[k] < 0.05f) top[k] = mixf(beds[q], top[k], step(0.4f, 4, e)); }
    for (int q = 0; q < 8; q++) { float low = 1e9f, high = -1e9f, wetted = 0; for (int k = 0; k < N; k++) if (padNear(pads[q], X0 + k % W, Z0 + k / W) <= 0) { low = min(low, top[k]); high = max(high, top[k]); wetted += channel[k] > 0.05f; } std::printf("pad %-13s height %.2f uneven %.2f stream cells %.0f\n", pads[q].name, beds[q], high - low, wetted); }
    for (int k = 0; k < N; k++) { float e = copy[k] - top[k]; if (e > 0.3f && play(X0 + k % W, Z0 + k / W) > 0) { filled = max(filled, e); ponds++; } }
    for (int k = 0; k < N; k++) {
        float x = X0 + k % W, z = Z0 + k / W;
        bool still = fixed(x, z);
        if (!still && copy[k] > top[k]) top[k] = mixf(top[k], copy[k], 0.7f);
        wet[k] = still ? 0 : max(clampf(std::log2(max(1.0f, f.area[k])) / 14.5f, 0, 0.78f) * step(20, 200, f.area[k] + 40), channel[k]);
        sed[k] = still ? 0 : clampf(loose[k] / 2.2f, 0, 1);
    }
    for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
        int k = j * W + i;
        float x = X0 + i, z = Z0 + j, open = 0;
        for (int q = 0; q < 16; q++) {
            float a = q * 0.392699f, tallest = 0;
            for (float r = 1.5f; r < 110; r *= 1.32f) tallest = max(tallest, (at(top, x + std::cos(a) * r, z + std::sin(a) * r) - top[k]) / r);
            open += 1 / (1 + tallest * tallest);
        }
        sky[k] = open / 16;
        float mean = 0;
        for (int q = 0; q < 8; q++) mean += at(top, x + std::cos(q * 0.785f) * 7, z + std::sin(q * 0.785f) * 7) / 8;
        float hollow = mean - top[k], s = slopeAt(top, k);
        float gz = (at(top, x, z + 2) - at(top, x, z - 2)) / 4, gx = (at(top, x + 2, z) - at(top, x - 2, z)) / 4;
        float shade = clampf((gz * 0.8f - gx * 0.35f), -1, 1);
        float line = 76 - hollow * 4.5f - shade * 13 + 9 * fbm(x * 0.03f, z * 0.03f, 200, 3);
        snow[k] = step(-9, 13, top[k] - line) * (1 - step(0.80f, 1.25f, s));
    }
    std::vector<float> steep(N), tall(top);
    for (int k = 0; k < N; k++) steep[k] = slopeAt(top, k);
    std::vector<float> order = steep;
    std::sort(order.begin(), order.end()); std::sort(tall.begin(), tall.end());
    std::printf("height"); for (int p : {0, 10, 25, 50, 75, 90, 99}) std::printf(" p%d %.1f", p, tall[size_t(N - 1) * p / 100]); std::printf(" max %.1f\n", tall[N - 1]);
    std::printf("slope"); for (int p : {10, 25, 50, 75, 90}) std::printf(" p%d %.2f", p, order[size_t(N) * p / 100]); std::printf("\n");
    std::printf("closed hollows over 0.3 m: %d cells, deepest %.2f before filling\n", ponds, filled);
    for (const Zone& q : zones) { float sum = 0, low = 1e9f, high = -1e9f, worst = 0; int n = 0; for (float a = -q.r * 0.5f; a <= q.r * 0.5f; a++) for (float b = -q.r * 0.5f; b <= q.r * 0.5f; b++) { float v = at(top, q.x + a, q.z + b); sum += v; n++; low = min(low, v); high = max(high, v); worst = max(worst, slopeAt(top, int(q.z + b - Z0) * W + int(q.x + a - X0))); } std::printf("zone %-14s want %5.1f centre %5.1f mean %5.1f range %.1f..%.1f slope max %.2f\n", q.name, q.h, at(top, q.x, q.z), sum / n, low, high, worst); }
    struct Leg { int from, to; const char *a, *b; float ax, az, bx, bz; bool gate; };
    std::vector<Leg> legs;
    for (const Path& p : paths) { const Zone &a = zones[p.from], &b = zones[p.to]; legs.push_back({p.from, p.to, a.name, b.name, a.x, a.z, b.x, b.z, false}); }
    legs.push_back({6, 11, zones[6].name, "Shepherd's door", zones[6].x, zones[6].z, -56, -35.9f, true});
    legs.push_back({8, 13, zones[8].name, "Water gate", zones[8].x, zones[8].z, 56, -34, true});
    legs.push_back({10, 16, zones[10].name, "Pass gate", zones[10].x, zones[10].z, 8, -103, true});
    FILE* trail = std::fopen("out/routes.txt", "w");
    for (const Leg& a : legs) {
        const Leg& b = a;
        struct Node { float cost; int k; bool operator>(const Node& o) const { return cost > o.cost; } };
        Grid cost(N, 1e9f); std::vector<int> from(N, -1);
        std::priority_queue<Node, std::vector<Node>, std::greater<Node>> open;
        int s0 = int(a.az - Z0) * W + int(a.ax - X0), s1 = int(b.bz - Z0) * W + int(b.bx - X0);
        cost[s0] = 0; open.push({0, s0});
        while (!open.empty()) { auto [c, k] = open.top(); open.pop(); if (c > cost[k]) continue; if (k == s1) break; int i = k % W, j = k / W; for (int dj = -1; dj <= 1; dj++) for (int di = -1; di <= 1; di++) { if (!di && !dj) continue; int u = i + di, v = j + dj; if (u < 1 || v < 1 || u > W - 2 || v > H - 2) continue; int m = v * W + u; if (wallNear(X0 + u, Z0 + v) < 2) continue; float l = di && dj ? 1.4142f : 1, g = std::fabs(top[m] - top[k]) / l; float n = c + l * (1 + g * g * 7 + (steep[m] > 1.3f ? 60 : 0) + step(0.55f, 0.8f, wet[m]) * 2); if (n < cost[m]) { cost[m] = n; from[m] = k; open.push({n, m}); } } }
        float length = 0, worst = 0; std::vector<int> way; for (int k = s1; k >= 0; k = from[k]) way.push_back(k);
        int walk = 0, climb = 0, shut = 0;
        for (int k : way) { steep[k] < 0.62f ? walk++ : steep[k] < 1.4f ? climb++ : shut++; }
        for (size_t n = 6; n < way.size(); n++) { float l = std::hypot(way[n] % W - way[n - 6] % W, way[n] / W - way[n - 6] / W); worst = max(worst, std::fabs(top[way[n]] - top[way[n - 6]]) / max(1.0f, l)); }
        for (size_t n = 1; n < way.size(); n++) length += std::hypot(way[n] % W - way[n - 1] % W, way[n] / W - way[n - 1] / W);
        std::printf("route %s - %s: %.0f m, steepest 6 m stretch %.0f%%, walk %d climb %d cliff %d\n", a.a, a.b, length, worst * 100, walk, climb, shut);
        std::reverse(way.begin(), way.end());
        std::vector<char> keep(way.size(), 0); keep.front() = keep.back() = 1;
        std::vector<std::pair<size_t, size_t>> spans = {{0, way.size() - 1}};
        while (!spans.empty()) {
            auto [u, v] = spans.back(); spans.pop_back();
            if (v < u + 2) continue;
            float ux = way[u] % W, uz = way[u] / W, dx = way[v] % W - ux, dz = way[v] / W - uz, l = std::hypot(dx, dz), far = 0; size_t at = u;
            for (size_t q = u + 1; q < v; q++) { float d = std::fabs((way[q] % W - ux) * dz - (way[q] / W - uz) * dx) / max(l, 0.01f); if (d > far) { far = d; at = q; } }
            bool shutLine = false;
            for (float q = 0; q <= l; q += 0.5f) if (steep[int(std::lround(uz + dz * q / max(l, 0.01f))) * W + int(std::lround(ux + dx * q / max(l, 0.01f)))] > 1.3f) shutLine = true;
            if (far > 1.2f || (shutLine && far > 0.2f)) { keep[at] = 1; spans.push_back({u, at}); spans.push_back({at, v}); }
        }
        std::fprintf(trail, "%d %d", a.from, a.to);
        for (size_t q = 0; q < way.size(); q++) if (keep[q]) std::fprintf(trail, " %d %d", int(X0) + way[q] % W, int(Z0) + way[q] / W);
        std::fprintf(trail, "\n");
    }
    std::fclose(trail);
    int n = 0;
    for (const auto& line : streams) { n++; float length = 0, rise = 0, low = 9, high = 0; for (size_t k = 1; k < line.size(); k++) { float l = std::hypot(line[k].x - line[k - 1].x, line[k].z - line[k - 1].z), g = (line[k - 1].h - line[k].h) / l; length += l; low = min(low, g); high = max(high, g); if (g <= 0) rise++; } std::printf("stream %d: %.0f m, falls %.1f to %.1f, gradient %.1f%%..%.1f%%, uphill reaches %.0f\n", n, length, line.front().h, line.back().h, low * 100, high * 100, rise); }

    std::vector<uint8_t> tint(N * 3);
    for (int k = 0; k < N; k++) {
        float s = steep[k], green = (1 - step(0.45f, 0.75f, s)) * (1 - step(48, 76, top[k]));
        float c[3] = {0.40f, 0.38f, 0.36f};
        auto lay = [&](float r, float g, float b, float a) { c[0] = mixf(c[0], r, a); c[1] = mixf(c[1], g, a); c[2] = mixf(c[2], b, a); };
        lay(0.62f, 0.55f, 0.45f, sed[k] * 0.9f); lay(0.30f, 0.32f, 0.18f, green); lay(0.95f, 0.97f, 1, snow[k]); lay(0.75f, 0.15f, 0.12f, step(1.35f, 1.45f, s) * 0.35f); lay(0.05f, 0.15f, 0.55f, step(0.80f, 0.9f, wet[k]));
        for (int q = 0; q < 3; q++) tint[k * 3 + q] = uint8_t(clampf(c[q], 0, 1) * 255);
    }
    FILE* file = std::fopen("out/valley.raw", "wb");
    for (int k = 0; k < N; k++) { uint16_t v = uint16_t(clampf((top[k] + 40) * 200, 0, 65535)); std::fwrite(&v, 2, 1, file); }
    for (const Grid* g : {&wet, &sed, &snow}) for (int k = 0; k < N; k++) { uint8_t v = uint8_t(clampf((*g)[k], 0, 1) * 255); std::fwrite(&v, 1, 1, file); }
    std::fclose(file);
    distance(top);
    picture(top, sky, "menu", 0, 0, 0.36f, 0.25f, 100, nullptr);
    picture(top, sky, "west", -40, -40, -1.57f, 0.42f, 110, nullptr);
    picture(top, sky, "north", 0, -60, 3.14f, 0.40f, 120, nullptr);
    picture(top, sky, "east", 40, -40, 1.57f, 0.42f, 110, nullptr);
    picture(top, sky, "aerial_tint", 0, -40, 0.5f, 0.85f, 300, &tint);
    picture(top, sky, "aerial_back", 0, -40, 3.6f, 0.75f, 300, &tint);
}
