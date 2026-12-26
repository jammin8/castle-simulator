import Metal
import SceneKit
import simd

private typealias F3 = SIMD3<Float>
private typealias F4 = SIMD4<Float>
private typealias Mat = simd_float4x4

private let up = F3(0, 1, 0)
private let nowhere = Mat(F4(), F4(), F4(), F4(0, -50, 0, 1))

private let boneShader = """
#pragma arguments
texture2d<float> machineRig;
float machinePhase;

#pragma varyings
float3 machineUV;
float3 machineInfo;
float machineLit;

#pragma body
float2 machinePack = _geometry.texcoords[1];
uint machineRow = uint(machinePack.x + 0.5);
uint machineSide = uint(machinePhase + 0.5) * 4;
float4 machineA = machineRig.read(uint2(machineSide + 0, machineRow));
float4 machineB = machineRig.read(uint2(machineSide + 1, machineRow));
float4 machineC = machineRig.read(uint2(machineSide + 2, machineRow));
float4 machineD = machineRig.read(uint2(machineSide + 3, machineRow));
float3 machineP = _geometry.position.xyz;
float machineW = _geometry.color.a;
float machineTurn = machineD.w * machineW;
float2 machineSpin = float2(cos(machineTurn), sin(machineTurn));
machineP.xz = float2(machineP.x * machineSpin.x - machineP.z * machineSpin.y, machineP.x * machineSpin.y + machineP.z * machineSpin.x);
machineP.xz *= 1.0 - 0.3 * machineW * saturate(abs(machineTurn));
machineP.yz += machineD.yz * machineW;
float3 machineX = float3(machineA.x, machineB.x, machineC.x);
float3 machineY = float3(machineA.y, machineB.y, machineC.y);
float3 machineZ = float3(machineA.z, machineB.z, machineC.z);
float3 machineN = _geometry.normal;
_geometry.position = float4(machineX * machineP.x + machineY * machineP.y + machineZ * machineP.z + float3(machineA.w, machineB.w, machineC.w), 1.0);
_geometry.normal = normalize(cross(machineY, machineZ) * machineN.x + cross(machineZ, machineX) * machineN.y + cross(machineX, machineY) * machineN.z + float3(0.0, 0.00001, 0.0));
_geometry.color = float4(_geometry.color.rgb, 1.0);
out.machineUV = float3(_geometry.texcoords[0], machinePack.y);
float4 machineLast = machineRig.read(uint2(machineSide, LASTROW));
out.machineInfo = float3(machineD.x, _geometry.position.y, machineLast.x);
out.machineLit = machineLast.y + float(machineSide) * 4.0;
"""

private let scanSet: [Scan] = [.beam, .steel]

private let lampShader = """
if (mlampCount > 0) {
    float3 mworld = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 mface = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    float3 mwarm = float3(0.0);
    for (int k = 0; k < mlampCount; ++k) {
        float4 mlamp = machineLamps.read(uint2(uint(mlampSide), uint(LASTROW + 1 + k)));
        float3 mway = mlamp.xyz - mworld;
        float msquare = dot(mway, mway);
        if (msquare > mlamp.w * 160.0) { continue; }
        mwarm += saturate(dot(mface, mway) * rsqrt(max(msquare, 1e-6)) * 0.9 + 0.1) * mlamp.w / (msquare + 0.03);
    }
    _surface.emission.rgb += _surface.diffuse.rgb * (1.0 - 0.5 * _surface.metalness) * mwarm * float3(1.0, 0.44, 0.15);
}
"""

private let scannedShader = """
#pragma arguments
texture2d<float> machineLamps;
\(Scans.arguments(scanSet))
#pragma declaration
\(Scans.shader)
float machineHash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float machineNoise(float2 p) {
    float2 c = floor(p);
    float2 f = p - c;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(machineHash(c), machineHash(c + float2(1, 0)), f.x), mix(machineHash(c + float2(0, 1)), machineHash(c + float2(1, 1)), f.x), f.y);
}
float machineBand(float size, float often) { return 1.0 - smoothstep(0.2, 0.7, size * often); }
float machinePelt(float2 p, float wide) {
    float2 bent = p + (machineNoise(p * 3.1) - 0.5) * 0.25;
    float fold = 1.0 - abs(machineNoise(bent * float2(4.0, 9.0)) * 2.0 - 1.0);
    return saturate(0.55 * machineNoise(p * 3.4 + 5.0) + 0.4 * (1.0 - fold * fold) + (machineNoise(p * 60.0) - 0.5) * 0.2 * machineBand(wide, 60.0) + 0.15);
}
float machineDressed(float2 p, float wide) {
    float2 q = p * 2.3 + (machineNoise(p * 3.0) - 0.5) * 0.7;
    float turn = machineHash(floor(q)) * 3.14159;
    float along = dot(p, float2(cos(turn), sin(turn))) * 21.0 + machineNoise(p * 6.0) * 1.3;
    float groove = smoothstep(0.08, 0.34, abs(fract(along) - 0.5));
    float kept = smoothstep(0.30, 0.52, machineNoise(p * 2.1 + 40.0)) * machineBand(wide, 21.0);
    return mix(0.5, machineNoise(p * 5.0), 0.8) * 0.8 + machineNoise(p * 19.0) * 0.3 * machineBand(wide, 19.0) + (groove - 1.0) * 0.55 * kept;
}
#pragma body
float3 muv = in.machineUV;
int mcode = int(muv.z + 0.5);
float2 mfoot = fwidth(muv.xy);
float mwide = max(mfoot.x, mfoot.y);
float2 mlean = float2(0.0);
float3 mtint = _surface.diffuse.rgb;
float mbroad = machineNoise(muv.xy * 1.9 + 7.0);
float2 mat = muv.xy;
if (mcode == 0) { mat = float2(muv.y, muv.x) / \(Scan.beam.metres); }
if (mcode == 1 || mcode == 6) { mat = muv.xy / \(Scan.steel.metres) + 0.37; }
float2 mddx = dfdx(mat), mddy = dfdy(mat);
ScanTexel mt;
mt.color = mtint;
mt.normal = float3(0.0, 0.0, 1.0);
mt.rough = 0.85;
mt.occlusion = 1.0;
mt.height = 0.5;
mt.metal = 0.0;
if (mcode == 0) {
    mt = scanRead(\(Scans.maps(.beam)), mat, mddx, mddy);
    mt.metal = 0.0;
    mt.color = mix(mt.color, dot(mt.color, float3(0.35, 0.45, 0.2)) * mtint / dot(mtint, float3(0.35, 0.45, 0.2)), 0.55) * clamp(dot(mtint, float3(0.4, 0.4, 0.2)) / 0.125, 0.3, 1.5) * (0.62 + 0.45 * mbroad);
} else if (mcode == 1) {
    mt = scanForged(scanRead(\(Scans.maps(.steel)), mat, mddx, mddy), muv.xy, 0.06 + 0.24 * mbroad);
    mt.rough = clamp(mt.rough, 0.5, 0.74);
    mt.normal = normalize(float3(mt.normal.xy * 1.7, mt.normal.z));
} else if (mcode == 6) {
    mt = scanRead(\(Scans.maps(.steel)), mat, mddx, mddy);
    mt.color = mtint * (0.5 + 0.8 * mt.height);
    mt.rough = clamp(mt.rough * 0.8, 0.38, 0.8);
    mt.metal = 0.85;
} else if (mcode == 4) {
    float mstep = max(0.003, mwide * 0.7), pelt = machinePelt(muv.xy, mwide);
    mlean = float2(machinePelt(muv.xy + float2(mstep, 0.0), mwide), machinePelt(muv.xy + float2(0.0, mstep), mwide)) - pelt;
    mlean = clamp(-mlean / mstep * 0.02, -0.6, 0.6) * machineBand(mwide, 12.0);
    mt.color = mtint * (0.5 + 0.65 * pelt) * (0.75 + 0.5 * mbroad);
    mt.height = pelt;
    mt.rough = 0.72 + 0.16 * pelt;
} else if (mcode == 2) {
    float lay = sin(muv.x * 80.0 + muv.y * 22.0) * machineBand(mwide, 18.0);
    mt.color = mtint * (0.8 + 0.28 * lay) * (0.7 + 0.4 * mbroad);
    mt.height = 0.5 + 0.5 * lay;
    mt.rough = 0.92;
} else if (mcode == 3) {
    float mstep = max(0.004, mwide * 0.7), rock = machineDressed(muv.xy, mwide);
    mlean = float2(machineDressed(muv.xy + float2(mstep, 0.0), mwide), machineDressed(muv.xy + float2(0.0, mstep), mwide)) - rock;
    mlean = clamp(-mlean / mstep * 0.045, -0.7, 0.7) * machineBand(mwide, 9.0);
    mt.color = mtint * (0.55 + 0.8 * saturate(rock));
    mt.height = saturate(rock);
    mt.rough = 0.88;
} else if (mcode == 5) {
    mt.color = mtint * (0.8 + 0.25 * mbroad);
} else if (mcode == 8) {
    float coal = machineNoise(muv.xy * 11.0) * 0.6 + machineNoise(muv.xy * 27.0 + scn_frame.time * 0.35) * 0.4;
    float breath = 0.75 + 0.25 * sin(scn_frame.time * 1.7 + muv.x * 3.0);
    _surface.emission.rgb += float3(2.4, 0.62, 0.10) * smoothstep(0.42, 0.78, coal) * breath;
    mt.color = mtint * 0.5;
    mt.rough = 0.95;
} else {
    float2 mcut = muv.xy - float2(20.03, 20.0);
    float mring = length(mcut), mturn = atan2(mcut.y, mcut.x) * 0.95493 + mring * 3.0;
    float bands = 0.5 + 0.5 * sin(mring * 150.0 + mbroad * 3.0);
    float mgap = abs(fract(mturn) - 0.5) * mring * 1.05, mopen = 0.0035 * step(0.45, machineHash(float2(floor(mturn), 3.0)));
    float msplit = (1.0 - smoothstep(mopen, mopen + 0.003 + mwide, mgap)) * step(0.001, mopen) * smoothstep(0.012, 0.05, mring);
    mt.color = mtint * (0.6 + 0.35 * mix(0.5, bands, machineBand(mwide, 24.0))) * (1.0 - 0.85 * msplit);
}
float mlive = step(1.0, in.machineInfo.x);
float mchar = saturate(in.machineInfo.x - mlive);
float mscorch = mchar > 0.001 ? smoothstep(0.65 - mchar, 1.0 - mchar * 0.8, machineNoise(muv.xy * 3.0 + 11.0)) : 0.0;
float members = mscorch * mlive > 0.0 ? smoothstep(0.7, 0.95, machineNoise(muv.xy * 34.0)) * smoothstep(0.45, 0.8, machineNoise(muv.xy * 5.0 + 3.0)) * machineBand(mwide, 34.0) : 0.0;
_surface.emission.rgb += float3(0.85, 0.13, 0.012) * mscorch * members * mlive;
float mhigh = in.machineInfo.y;
float mmud = (1.0 - smoothstep(0.16, 0.50, mhigh + 0.3 * (mbroad - 0.5))) * 0.95;
float msplash = 1.0 - smoothstep(0.25, 1.05, mhigh);
mmud = max(mmud, msplash * smoothstep(0.42, 0.66, 0.62 * machineNoise(muv.xy * 5.3 + 17.0) + 0.38 * mix(0.5, machineNoise(muv.xy * 19.0), machineBand(mwide, 19.0)) + 0.16 * msplash) * 0.8);
if (mcode == 0) {
    float mgrip = smoothstep(0.75, 1.0, mhigh) * (1.0 - smoothstep(1.45, 1.85, mhigh)) * smoothstep(0.34, 0.62, machineNoise(muv.xy * 1.3 + 53.0));
    mt.color *= 1.0 - 0.42 * mgrip;
    mt.rough = mix(mt.rough, 0.62, mgrip * 0.7);
}
if (mcode != 8) {
    mt = scanDirt(mt, float3(0.052, 0.040, 0.028) * (0.7 + 0.6 * mbroad), mmud);
    mt = scanSoot(mt, mscorch);
    mt = scanWet(mt, saturate(in.machineInfo.z * 0.7 + (mbroad - 0.5) * 0.5) * (1.0 - mscorch) * (mcode == 1 ? 0.35 : 1.0), 0.0, float3(0.0, 0.0, 1.0));
    if (mcode == 0 || mcode == 7) { mt.rough = max(mt.rough, 0.56 + 0.14 * mbroad); }
}
_surface.diffuse.rgb = mt.color;
_surface.roughness = mt.rough;
_surface.metalness = mt.metal;
_surface.ambientOcclusion = mt.occlusion;
if (mcode == 0 || mcode == 1) { _surface.normal = scanNormal(_surface.position, _surface.normal, mat, mt.normal, 1.0); }
if (mcode == 3 || mcode == 4) { _surface.normal = scanNormal(_surface.position, _surface.normal, muv.xy, normalize(float3(mlean, 1.0)), 1.0); }
int mlampCode = int(in.machineLit + 0.5), mlampCount = mlampCode % 16, mlampSide = mlampCode / 16 * 4;
\(lampShader)
"""

private let surfaceShader = """
#pragma arguments
texture2d<float> machineLamps;
#pragma declaration
float machineHash(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float machineNoise(float2 p) {
    float2 c = floor(p);
    float2 f = p - c;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(machineHash(c), machineHash(c + float2(1, 0)), f.x), mix(machineHash(c + float2(0, 1)), machineHash(c + float2(1, 1)), f.x), f.y);
}
float machineBand(float size, float often) { return 1.0 - smoothstep(0.2, 0.7, size * often); }
float machineHeight(float2 uv, int code, float2 size, float bend) {
    float wide = max(size.x, size.y);
    if (code == 0) {
        float grainy = machineBand(size.y, 26.0), fine = machineBand(size.y, 74.0);
        float rise = grainy > 0.0 ? (machineNoise(float2(uv.x * 1.6, (uv.y + bend) * 26.0)) - 0.5) * 0.7 * grainy : 0.0;
        if (fine > 0.0) { rise += (machineNoise(float2(uv.x * 5.0, (uv.y + bend) * 74.0)) - 0.5) * 0.35 * fine; }
        if (grainy > 0.0) { rise -= smoothstep(0.74, 0.86, machineNoise(float2(uv.x * 0.9 + 31.0, (uv.y + bend) * 17.0))) * 1.4 * grainy; }
        return rise * 0.010;
    }
    if (code == 1) { return (machineNoise(uv * 13.0) * 0.006 + machineNoise(uv * 47.0) * 0.0014 * machineBand(wide, 47.0)) * machineBand(wide, 13.0); }
    if (code == 2) { return sin(uv.x * 80.0 + uv.y * 22.0) * 0.0022 * machineBand(wide, 18.0); }
    if (code == 3) { return (machineNoise(uv * 5.0) * 0.6 + machineNoise(uv * 17.0) * 0.4 * machineBand(wide, 17.0)) * 0.022; }
    if (code == 4) { return (machineNoise(uv * 3.4) * 0.75 + machineNoise(uv * 24.0) * 0.12 * machineBand(wide, 24.0)) * 0.012; }
    if (code == 6) { return machineNoise(uv * 15.0) * 0.003 * machineBand(wide, 15.0); }
    if (code == 8) { return machineNoise(uv * 11.0) * 0.03 * machineBand(wide, 11.0); }
    return 0.0;
}
#pragma body
float3 muv = in.machineUV;
int mcode = int(muv.z + 0.5);
float2 mfoot = fwidth(muv.xy);
float mwide = max(mfoot.x, mfoot.y);
float mgloss = 0.7;
float mmetal = 0.0;
float mshade = 1.0;
float mbroad = machineNoise(muv.xy * 1.9 + 7.0);
float mbend = mcode == 0 ? machineNoise(muv.xy * float2(0.8, 2.2)) * 0.35 : 0.0;
if (mcode == 0) {
    float bend = mbend;
    float grain = mix(0.5, machineNoise(float2(muv.x * 1.6, (muv.y + bend) * 26.0)), machineBand(mfoot.y, 26.0));
    float fibre = mix(0.5, machineNoise(float2(muv.x * 5.0, (muv.y + bend) * 74.0)), machineBand(mfoot.y, 74.0));
    float crack = smoothstep(0.74, 0.86, machineNoise(float2(muv.x * 0.9 + 31.0, (muv.y + bend) * 17.0))) * machineBand(mfoot.y, 30.0);
    mshade = (0.62 + 0.6 * grain) * (0.84 + 0.32 * fibre) * (1.0 - 0.65 * crack);
    float wet = smoothstep(0.36, 0.7, mbroad);
    mshade *= mix(1.18, 0.66, wet);
    _surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(dot(_surface.diffuse.rgb, float3(0.4))), 0.25 * machineNoise(muv.xy * 0.7 + 21.0));
    mgloss = mix(0.82, 0.5, wet) + 0.1 * fibre;
} else if (mcode == 1) {
    float dent = mix(0.5, machineNoise(muv.xy * 13.0), machineBand(mwide, 13.0));
    float rust = smoothstep(0.5, 0.78, mbroad * 0.6 + machineNoise(muv.xy * 7.0 + 3.0) * 0.4);
    mshade = 0.75 + 0.5 * dent;
    _surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.13, 0.055, 0.026), rust * 0.7);
    mgloss = mix(0.48 + 0.16 * dent, 0.82, rust);
    mmetal = 0.55 - 0.5 * rust;
} else if (mcode == 2) {
    float lay = sin(muv.x * 80.0 + muv.y * 22.0);
    mshade = mix(0.8, 0.8 + 0.28 * lay, machineBand(mwide, 18.0)) * (0.7 + 0.4 * mbroad);
    mgloss = 0.88;
} else if (mcode == 3) {
    float rock = machineNoise(muv.xy * 5.0) * 0.6 + mix(0.5, machineNoise(muv.xy * 17.0), machineBand(mwide, 17.0)) * 0.4;
    mshade = 0.6 + 0.75 * rock;
    mgloss = 0.62 + 0.25 * rock;
} else if (mcode == 4) {
    float hide = machineNoise(muv.xy * 3.4) * 0.6 + mix(0.5, machineNoise(muv.xy * 24.0), machineBand(mwide, 24.0)) * 0.4;
    mshade = 0.55 + 0.85 * hide;
    mgloss = 0.66 + 0.24 * hide;
} else if (mcode == 5) {
    float weave = sin(muv.x * 160.0) * sin(muv.y * 160.0);
    mshade = 0.85 + 0.12 * weave * machineBand(mwide, 50.0) + 0.2 * mbroad;
    mgloss = 0.92;
} else if (mcode == 6) {
    mshade = 0.72 + 0.5 * mbroad;
    mgloss = 0.5 + 0.25 * mbroad;
    mmetal = 0.8;
} else if (mcode == 8) {
    float coal = machineNoise(muv.xy * 11.0) * 0.6 + machineNoise(muv.xy * 27.0 + scn_frame.time * 0.35) * 0.4;
    float breath = 0.75 + 0.25 * sin(scn_frame.time * 1.7 + muv.x * 3.0);
    _surface.emission.rgb += float3(2.4, 0.62, 0.10) * smoothstep(0.42, 0.78, coal) * breath * step(0.5, muv.z - 7.0);
    mshade = 0.5;
    mgloss = 0.95;
} else {
    float ring = length(muv.xy - 20.0);
    float bands = 0.5 + 0.5 * sin(ring * 150.0 + machineNoise(muv.xy * 6.0) * 3.0);
    mshade = 0.7 + 0.35 * mix(0.5, bands, machineBand(mwide, 24.0));
    mgloss = 0.88;
}
float mlive = step(1.0, in.machineInfo.x);
float mchar = saturate(in.machineInfo.x - mlive);
float mscorch = mchar > 0.001 ? smoothstep(0.65 - mchar, 1.0 - mchar * 0.8, machineNoise(muv.xy * 3.0 + 11.0)) : 0.0;
_surface.diffuse.rgb *= mshade * (1.0 - 0.9 * mscorch);
float mmud = (1.0 - smoothstep(0.16, 0.50, in.machineInfo.y + 0.3 * (mbroad - 0.5))) * 0.9;
_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.052, 0.040, 0.028) * (0.7 + 0.6 * mbroad), mmud);
mgloss = mix(mgloss, 0.62 + 0.3 * mbroad, mmud);
mmetal *= 1.0 - mmud;
float members = mscorch * mlive > 0.0 ? smoothstep(0.7, 0.95, machineNoise(muv.xy * 34.0)) * smoothstep(0.45, 0.8, machineNoise(muv.xy * 5.0 + 3.0)) * machineBand(mwide, 34.0) : 0.0;
_surface.emission.rgb += float3(0.85, 0.13, 0.012) * mscorch * members * mlive;
_surface.roughness = saturate(mgloss + 0.3 * mscorch);
_surface.metalness = mmetal * (1.0 - mscorch);
float3 mdx = dfdx(_surface.position);
float3 mdy = dfdy(_surface.position);
float2 mux = dfdx(muv.xy);
float2 muy = dfdy(muv.xy);
float mdet = mux.x * muy.y - mux.y * muy.x;
float mrelief = 1.0 - smoothstep(0.012, 0.045, mwide);
if (abs(mdet) > 1e-12 && mrelief > 0.0) {
    float3 mtan = normalize((mdx * muy.y - mdy * mux.y) * sign(mdet));
    float3 mbit = normalize((mdy * mux.x - mdx * muy.x) * sign(mdet));
    float mstep = max(0.003, mwide * 0.6);
    float mbase = machineHeight(muv.xy, mcode, mfoot, mbend);
    float2 mrise = float2(machineHeight(muv.xy + float2(mstep, 0.0), mcode, mfoot, mbend), machineHeight(muv.xy + float2(0.0, mstep), mcode, mfoot, mbend)) - mbase;
    mrise = clamp(mrise / mstep, -0.8, 0.8) * mrelief;
    _surface.normal = normalize(_surface.normal - mtan * mrise.x - mbit * mrise.y);
}
int mlampCode = int(in.machineLit + 0.5), mlampCount = mlampCode % 16, mlampSide = mlampCode / 16 * 4;
\(lampShader)
"""

private let spriteVertex = """
#pragma varyings
float2 spriteUV;
float4 spriteTint;
float2 spriteInfo;
#pragma body
float2 spriteCorner = _geometry.texcoords[0];
float3 spriteCenter = _geometry.position.xyz;
float3 spriteAxis = _geometry.normal;
float3 spriteX = scn_frame.inverseViewTransform[0].xyz;
float3 spriteY = scn_frame.inverseViewTransform[1].xyz;
float spriteSize = _geometry.texcoords[1].x;
float spriteLong = length(spriteAxis);
if (spriteLong > 0.0001) {
    float3 spriteView = normalize(scn_frame.inverseViewTransform[3].xyz - spriteCenter);
    float3 spriteSide = normalize(cross(spriteAxis, spriteView) + float3(0.00001, 0.0, 0.0));
    spriteCenter += spriteAxis * spriteCorner.y * 0.5 + spriteSide * spriteCorner.x * spriteSize;
} else {
    spriteCenter += (spriteX * spriteCorner.x + spriteY * spriteCorner.y) * spriteSize;
}
_geometry.position = float4(spriteCenter, 1.0);
_geometry.normal = float3(0.0, 1.0, 0.0);
out.spriteUV = spriteCorner;
out.spriteTint = _geometry.color;
out.spriteInfo = float2(_geometry.texcoords[1].y, spriteLong);
"""

private let spriteFragment = """
#pragma transparent
#pragma body
float2 suv = in.spriteUV;
float sround = in.spriteInfo.y > 0.0001 ? (1.0 - suv.x * suv.x) : saturate(1.0 - length(suv));
float sseed = fract(in.spriteInfo.x);
float sglow = step(0.5, in.spriteInfo.x) * step(1.0, in.spriteInfo.x);
float2 sp = suv * 1.8 + sseed * 57.0;
float2 sc = floor(sp);
float2 sf = fract(sp);
sf = sf * sf * (3.0 - 2.0 * sf);
float sn = mix(mix(fract(sin(dot(sc, float2(12.99, 78.23))) * 4375.5), fract(sin(dot(sc + float2(1, 0), float2(12.99, 78.23))) * 4375.5), sf.x), mix(fract(sin(dot(sc + float2(0, 1), float2(12.99, 78.23))) * 4375.5), fract(sin(dot(sc + float2(1, 1), float2(12.99, 78.23))) * 4375.5), sf.x), sf.y);
float sbody = in.spriteInfo.y > 0.0001 ? sround : smoothstep(0.0, 0.7, sround) * smoothstep(0.1, 0.8, sn + sround * 0.6);
float3 stone = in.spriteTint.rgb;
if (sglow > 0.5 && in.spriteInfo.y > 0.0001) {
    float slean = suv.x + (sn - 0.5) * 0.7 * saturate(suv.y * 0.5 + 0.7);
    float swide = 0.85 * (1.0 - smoothstep(-0.7, 1.0, suv.y)) * smoothstep(-1.0, -0.55, suv.y);
    float score = saturate(swide - abs(slean) + (sn - 0.5) * 0.45);
    sbody = smoothstep(0.0, 0.55, score);
    stone *= mix(float3(0.55, 0.22, 0.10), float3(1.0, 1.0, 1.0), sbody);
}
float salpha = sbody * in.spriteTint.a;
_output.color = float4(stone * salpha, salpha * (1.0 - sglow));
"""

private enum Skin: Int {
    case wood, iron, rope, stone, hide, cloth, brass, cut, coal
}

private struct Hue {
    static let oak = F3(0.150, 0.088, 0.047)
    static let ash = F3(0.182, 0.132, 0.084)
    static let iron = F3(0.098, 0.090, 0.082)
    static let rope = F3(0.27, 0.195, 0.108)
    static let sinew = F3(0.42, 0.34, 0.22)
    static let stone = F3(0.165, 0.155, 0.140)
    static let hide = F3(0.150, 0.092, 0.060)
    static let brass = F3(0.27, 0.185, 0.085)
    static let ember = F3(0.105, 0.046, 0.037)
    static let tide = F3(0.045, 0.078, 0.088)
    static let flesh = F3(0.42, 0.25, 0.16)
}

private struct Seed {
    var state: UInt64
    mutating func unit() -> Float {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 31)) >> 40) / 16777216
    }
    mutating func span(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

private func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

private func shift(_ p: F3) -> Mat {
    Mat(F4(1, 0, 0, 0), F4(0, 1, 0, 0), F4(0, 0, 1, 0), F4(p, 1))
}

private func spin(_ angle: Float, _ axis: F3) -> Mat { Mat(simd_quatf(angle: angle, axis: axis)) }

private func grow(_ s: Float) -> Mat { Mat(diagonal: F4(s, s, s, 1)) }

private func link(_ a: F3, _ b: F3) -> Mat {
    let d = b - a
    let n = simd_length(d) > 0.0001 ? simd_normalize(d) : up
    var side = simd_cross(n, up)
    side = simd_length(side) > 0.001 ? simd_normalize(side) : F3(1, 0, 0)
    var low = simd_cross(side, n)
    if low.y > 0 { low = -low; side = -side }
    return Mat(F4(side, 0), F4(d, 0), F4(low, 0), F4(a, 1))
}

private func place(_ m: Mat, _ p: F3) -> F3 {
    let q = m * F4(p, 1)
    return F3(q.x, q.y, q.z)
}

private struct Bone {
    var origin: F3
    var low = F3(repeating: 100)
    var high = F3(repeating: -100)
    var soft = false
    var hull: [F3] = []
    var axis = F3(0, 1, 0)
}

private final class Forge {
    var points: [Float] = []
    var normals: [Float] = []
    var colors: [Float] = []
    var coords: [Float] = []
    var links: [Float] = []
    var parts: [[UInt32]] = [[], [], [], []]
    var thick: Float = 1
    var unit: Float = 1
    static let grades: [Float] = [0.22, 0.11, 0.055]
    private(set) var bones: [Bone] = []
    private var current = 0
    var skin = Skin.wood
    var hue = Hue.oak
    var random = Seed(state: 91)
    var weigh: ((F3) -> Float)?

    func bone(_ origin: F3 = .zero, soft: Bool = false) -> Int {
        bones.append(Bone(origin: origin, soft: soft))
        current = bones.count - 1
        weigh = nil
        return current
    }

    func use(_ index: Int) { current = index }

    func dress(_ s: Skin, _ h: F3) { skin = s; hue = h }

    private func add(_ p: F3, _ n: F3, _ uv: SIMD2<Float>, _ tone: F3, _ code: Skin) -> UInt32 {
        let local = p - bones[current].origin
        bones[current].low = simd_min(bones[current].low, local)
        bones[current].high = simd_max(bones[current].high, local)
        points += [local.x, local.y, local.z]
        normals += [n.x, n.y, n.z]
        colors += [tone.x, tone.y, tone.z, weigh?(local) ?? 0]
        let u = max(0.01, min(63.9, uv.x)), v = max(0.01, min(63.9, uv.y))
        coords += [u, v]
        links += [Float(current), Float(code.rawValue)]
        return UInt32(points.count / 3 - 1)
    }

    func face(_ p: [F3], _ n: [F3], _ uv: [SIMD2<Float>], _ tone: F3, _ code: Skin) {
        let id = p.indices.map { add(p[$0], n[$0], uv[$0], tone, code) }
        let size = thick * unit
        let grade = size >= Forge.grades[0] ? 0 : size >= Forge.grades[1] ? 1 : size >= Forge.grades[2] ? 2 : 3
        for i in 1..<(p.count - 1) {
            let normal = simd_cross(p[i] - p[0], p[i + 1] - p[0])
            if simd_length_squared(normal) < 1e-14 { continue }
            parts[grade] += simd_dot(normal, n[0] + n[i]) >= 0 ? [id[0], id[i], id[i + 1]] : [id[0], id[i + 1], id[i]]
        }
    }

    func flat(_ p: [F3], _ outward: F3, _ code: Skin? = nil) {
        var n = simd_cross(p[1] - p[0], p[2] - p[0])
        n = simd_length_squared(n) > 1e-14 ? simd_normalize(n) : outward
        if simd_dot(n, outward) < 0 { n = -n }
        let s = simd_normalize(p[1] - p[0]), t = simd_cross(n, s)
        let offset = SIMD2(random.span(5, 30), random.span(5, 30))
        face(p, p.map { _ in n }, p.map { offset + SIMD2(simd_dot($0 - p[0], s), simd_dot($0 - p[0], t)) }, hue, code ?? skin)
    }

    func beam(_ a: F3, _ b: F3, _ w: Float, _ d: Float, _ hint: F3 = up, pieces: Int = 1, taper: Float = 1) {
        let kept = thick
        thick = min(kept, max(min(w, d), 0.5 * max(w, d)))
        defer { thick = kept }
        let along = b - a, size = simd_length(along), dir = along / size
        var side = simd_cross(abs(simd_dot(hint, dir)) > 0.98 ? F3(0, 0, 1) : hint, dir)
        side = simd_normalize(side)
        let rise = simd_cross(dir, side)
        let narrow = min(w, d), c = min(narrow * 0.13, 0.0095)
        let x = w / 2, y = d / 2
        let ring: [SIMD2<Float>] = [SIMD2(x, -y + c), SIMD2(x, y - c), SIMD2(x - c, y), SIMD2(-x + c, y), SIMD2(-x, y - c), SIMD2(-x, -y + c), SIMD2(-x + c, -y), SIMD2(x - c, -y)]
        let u = random.span(4, 30), v = random.span(4, 40)
        let tone = hue * random.span(0.82, 1.18)
        let hewn = skin == .wood && narrow >= 0.085 && size > 1.1
        let pieces = hewn ? max(pieces, 3) : pieces
        var rings: [[F3]] = []
        for k in 0...pieces {
            let t = Float(k) / Float(pieces), s = 1 + (taper - 1) * t, free = hewn && k > 0 && k < pieces
            let bow = free ? side * random.span(-1, 1) * min(0.011, size * 0.003) + rise * random.span(-1, 1) * min(0.011, size * 0.003) : .zero
            rings.append(ring.map { q in
                let worn = free ? 1 - random.span(0, 0.0075) / narrow * 2 : 1
                return a + along * t + (side * q.x + rise * q.y) * s * worn + bow
            })
        }
        let faces = (0..<8).map { i -> F3 in
            let edge = ring[(i + 1) % 8] - ring[i]
            return simd_normalize(side * edge.y - rise * edge.x)
        }
        var walked: Float = 0
        for i in 0..<8 {
            let j = (i + 1) % 8, wide = simd_length(ring[j] - ring[i])
            let n0 = i % 2 == 1 ? faces[(i + 7) % 8] : faces[i], n1 = i % 2 == 1 ? faces[j] : faces[i]
            for k in 0..<pieces {
                let t0 = Float(k) / Float(pieces), t1 = Float(k + 1) / Float(pieces)
                face([rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]], [n0, n1, n1, n0], [SIMD2(u + size * t0, v + walked), SIMD2(u + size * t0, v + walked + wide), SIMD2(u + size * t1, v + walked + wide), SIMD2(u + size * t1, v + walked)], tone, skin)
            }
            walked += wide
        }
        for (end, n, s) in [(a, -dir, Float(1)), (b, dir, taper)] {
            face(ring.map { end + (side * $0.x + rise * $0.y) * s }, ring.map { _ in n }, ring.map { SIMD2(20 + $0.x + 0.03, 20 + $0.y) }, skin == .wood ? tone * 1.25 : tone, skin == .wood ? .cut : skin)
        }
        guard hewn, taper == 1 else { return }
        thick = min(thick, 0.03 / unit)
        for (end, inward) in [(a, dir), (b, -dir)] {
            for q in 0..<2 {
                let i = (Int(random.unit() * 2) * 2 + q * 4) % 8, n = faces[i], across = simd_cross(n, dir)
                let half = i % 4 == 0 ? y : x, high = i % 4 == 0 ? x : y
                let at = end + n * (high + 0.0025) + across * random.span(-0.55, 0.55) * half
                let long = random.span(0.12, 0.42), open = random.span(0.0035, 0.0085), drift = across * random.span(-0.02, 0.02)
                face([at - across * open, at + across * open, at + inward * long + drift], [n, n, n], [SIMD2(u, v), SIMD2(u, v + open * 2), SIMD2(u + long, v)], tone * 0.13, .wood)
            }
        }
    }

    func rod(_ a: F3, _ b: F3, _ r0: Float, _ r1: Float? = nil, _ sides: Int = 8, caps: Bool = true, pieces: Int = 1) {
        let kept = thick
        thick = min(kept, 2 * max(r0, r1 ?? r0))
        defer { thick = kept }
        let r1 = r1 ?? r0
        let along = b - a, size = simd_length(along), dir = along / size
        let turn = simd_quatf(from: up, to: dir.y < -0.9999 ? F3(0.0001, -1, 0) : dir)
        let u = random.span(4, 30), v = random.span(4, 40), tone = hue * random.span(0.86, 1.14)
        func round(_ i: Int) -> F3 {
            let g = Float(i) / Float(sides) * 2 * .pi
            return turn.act(F3(cos(g), 0, sin(g)))
        }
        for i in 0..<sides {
            let n0 = round(i), n1 = round(i + 1)
            let v0 = v + Float(i) / Float(sides) * r0 * 6.28, v1 = v + Float(i + 1) / Float(sides) * r0 * 6.28
            for k in 0..<pieces {
                let t0 = Float(k) / Float(pieces), t1 = Float(k + 1) / Float(pieces)
                let q0 = r0 + (r1 - r0) * t0, q1 = r0 + (r1 - r0) * t1
                face([a + along * t0 + n0 * q0, a + along * t0 + n1 * q0, a + along * t1 + n1 * q1, a + along * t1 + n0 * q1], [n0, n1, n1, n0],
                     [SIMD2(u + size * t0, v0), SIMD2(u + size * t0, v1), SIMD2(u + size * t1, v1), SIMD2(u + size * t1, v0)], tone, skin)
            }
        }
        guard caps else { return }
        for (end, n, r) in [(a, -dir, r0), (b, dir, r1)] where r > 0.004 {
            face((0..<sides).map { end + round($0) * r }, (0..<sides).map { _ in n }, (0..<sides).map { i in
                let g = Float(i) / Float(sides) * 2 * .pi
                return SIMD2(20 + cos(g) * r, 20 + sin(g) * r)
            }, tone, skin == .wood ? .cut : skin)
        }
    }

    func lathe(_ profile: [SIMD2<Float>], _ at: F3, _ dir: F3 = up, _ sides: Int = 10, squash: Float = 1, smooth: Bool = true, lump: Float = 0) {
        let kept = thick
        thick = min(kept, 2 * (profile.map(\.x).max() ?? 1))
        defer { thick = kept }
        let turn = simd_quatf(from: up, to: dir.y < -0.9999 ? F3(0.0001, -1, 0) : simd_normalize(dir))
        let tone = hue * random.span(0.9, 1.1), base = SIMD2(random.span(4, 30), random.span(4, 30))
        for k in 0..<(profile.count - 1) {
            let p = profile[k], q = profile[k + 1]
            let slope = simd_normalize(SIMD2(q.y - p.y, p.x - q.x) + SIMD2(0.00001, 0))
            for i in 0..<sides {
                let g0 = Float(i) / Float(sides) * 2 * .pi, g1 = Float(i + 1) / Float(sides) * 2 * .pi
                func spot(_ s: SIMD2<Float>, _ g: Float) -> F3 {
                    let k = 1 + lump * (sin(g * 3 + s.y * 9) * 0.5 + sin(g * 5 - s.y * 23 + 2) * 0.5)
                    return at + turn.act(F3(cos(g) * s.x * k, s.y + lump * 0.12 * sin(g * 2 + s.x * 30), sin(g) * s.x * squash * k))
                }
                func lean(_ g: Float) -> F3 { simd_normalize(turn.act(F3(cos(g) * slope.x, slope.y, sin(g) * slope.x / squash))) }
                let middle = lean((g0 + g1) / 2)
                let n0 = smooth ? lean(g0) : middle, n1 = smooth ? lean(g1) : middle
                face([spot(p, g0), spot(p, g1), spot(q, g1), spot(q, g0)], [n0, n1, n1, n0],
                     [base + SIMD2(g0 * p.x, p.y), base + SIMD2(g1 * p.x, p.y), base + SIMD2(g1 * p.x, q.y), base + SIMD2(g0 * p.x, q.y)], tone, skin)
            }
        }
    }

    func rim(_ center: F3, _ axis: F3, _ inner: Float, _ outer: Float, _ width: Float, _ sides: Int = 20) {
        let kept = thick
        thick = min(kept, max(width, outer - inner))
        defer { thick = kept }
        let h = width / 2
        lathe([SIMD2(inner, -h), SIMD2(outer, -h), SIMD2(outer, h), SIMD2(inner, h), SIMD2(inner, -h)], center, axis, sides, smooth: true)
    }

    func hoop(_ center: F3, _ axis: F3, _ radius: Float, _ pipe: Float, _ sides: Int = 12) {
        let kept = thick
        thick = min(kept, pipe * 2)
        defer { thick = kept }
        let ring = (0...6).map { i -> SIMD2<Float> in
            let g = Float(i) / 6 * 2 * .pi
            return SIMD2(radius + cos(g) * pipe, sin(g) * pipe)
        }
        lathe(ring, center, axis, sides)
    }

    func ball(_ at: F3, _ r: Float, squash: Float = 1, _ sides: Int = 8) {
        lathe([SIMD2(0, -r * squash), SIMD2(r * 0.7, -r * 0.7 * squash), SIMD2(r, 0), SIMD2(r * 0.7, r * 0.7 * squash), SIMD2(0, r * squash)], at, up, sides)
    }

    func star(_ center: F3, _ normal: F3, _ radius: Float, points count: Int = 8, depth: Float = 0.05) {
        let kept = thick
        thick = min(kept, radius * 0.5)
        defer { thick = kept }
        let n = simd_normalize(normal)
        let x = simd_normalize(simd_cross(abs(n.y) > 0.9 ? F3(0, 0, 1) : up, n)), y = simd_cross(n, x)
        func tip(_ i: Int) -> F3 {
            let g = Float(i) * .pi / Float(count)
            let r = i % 2 == 1 ? radius * 0.4 : (i % 4 == 0 ? radius : radius * 0.68)
            return center + (x * cos(g) + y * sin(g)) * r
        }
        for i in 0..<(count * 2) { flat([tip(i), tip(i + 1), center + n * depth], n) }
    }

    func wave(_ center: F3, _ normal: F3, _ radius: Float) {
        let kept = thick
        thick = min(kept, radius * 0.3)
        defer { thick = kept }
        let n = simd_normalize(normal)
        let x = simd_normalize(simd_cross(up, n)), y = simd_cross(n, x)
        for i in 0..<14 {
            func at(_ k: Int, _ out: Float) -> F3 {
                let t = Float(k) / 14
                let g = t * 5.4 - 0.6
                let r = radius * (1 - 0.72 * t)
                return center + (x * cos(g) + y * sin(g)) * (r + out * radius * 0.16 * (1 - 0.5 * t)) + n * (0.03 + 0.03 * t)
            }
            flat([at(i, -1), at(i, 1), at(i + 1, 1), at(i + 1, -1)], n)
        }
    }

    func boulder(_ at: F3, _ r: Float, fine: Bool = false) {
        let kept = thick
        thick = min(kept, r * 1.6)
        defer { thick = kept }
        let tone = hue * random.span(0.85, 1.15)
        let phase = random.span(0, 9)
        var cuts: [(F3, Float)] = []
        for n in 0..<11 {
            let y = 1 - 2 * (Float(n) + 0.5) / 11, g = Float(n) * 2.4 + phase, k = sqrt(1 - y * y)
            cuts.append((simd_normalize(F3(cos(g) * k, y, sin(g) * k) + F3(random.span(-0.2, 0.2), random.span(-0.2, 0.2), random.span(-0.2, 0.2))), random.span(0.84, 0.95)))
        }
        let chip = random.span(0, 6.28)
        cuts.append((simd_normalize(F3(cos(chip), 0.7, sin(chip))), 0.77))
        let across = fine ? 24 : 9, tall = fine ? 15 : 6
        func shape(_ a: Float, _ b: Float) -> F3 {
            let d = F3(sin(b) * cos(a), cos(b), sin(b) * sin(a))
            var far = 1 + 0.05 * sin(d.x * 4 + phase) * sin(d.y * 5 - phase) + 0.035 * sin(d.z * 7 + phase * 2)
            for (n, high) in cuts {
                let facing = simd_dot(d, n)
                if facing > 0.2 { far = min(far, high / facing) }
            }
            if fine { far += 0.010 * sin(d.x * 19 + phase) * sin(d.y * 17) + 0.008 * sin(d.z * 23 - phase) }
            return d * F3(1, 0.92, 0.96) * r * far
        }
        func spot(_ i: Int, _ j: Int) -> F3 { shape(Float(i % across) / Float(across) * 2 * .pi, Float(j) / Float(tall) * .pi) }
        for i in 0..<across {
            for j in 0..<tall {
                let p = [spot(i, j), spot(i + 1, j), spot(i + 1, j + 1), spot(i, j + 1)]
                var n = simd_cross(p[2] - p[0], p[3] - p[1])
                if simd_dot(n, p[0] + p[2]) < 0 { n = -n }
                n = simd_normalize(n)
                let side = abs(n.y) > 0.7 ? (F3(1, 0, 0), F3(0, 0, 1)) : abs(n.x) > abs(n.z) ? (F3(0, 0, 1), up) : (F3(1, 0, 0), up)
                face(p.map { at + $0 }, p.map { simd_normalize(n * 0.72 + simd_normalize($0) * 0.28) }, p.map { SIMD2(12 + simd_dot($0, side.0) * 2, 12 + simd_dot($0, side.1) * 2) }, tone, .stone)
            }
        }
    }

    func pelt(_ corner: F3, _ along: F3, _ down: F3, _ out: F3, _ wide: Float, _ tall: Float) {
        let phase = random.span(0, 20), tone = hue * random.span(0.8, 1.2), base = SIMD2(random.span(4, 28), random.span(4, 28))
        let curl = [random.span(0.01, 0.10), random.span(0.01, 0.10)], skew = random.span(-0.12, 0.12), leg = random.span(0.05, 0.13)
        func at(_ u: Float, _ v: Float) -> F3 {
            let edge = abs(u - 0.5) * 2
            let low = tall * (1 + 0.09 * sin(u * 9 + phase) + 0.05 * sin(u * 23 + phase * 3) - 0.10 * edge * edge * edge) + leg * exp(-pow((u - 0.16) * 11, 2)) + leg * 0.7 * exp(-pow((u - 0.86) * 12, 2))
            let sway = 0.035 * sin(v * 5 + phase) + 0.02 * sin(v * 13 + phase * 2)
            let turned = v * v * v * (0.02 + (u < 0.5 ? curl[0] : curl[1]) * edge * edge) + 0.02 * pow(edge, 6) * (0.4 + v)
            let ripple = 0.010 * sin(u * 14 + phase) * v + 0.006 * sin(v * 11 + u * 7 + phase)
            return corner + along * (u * wide + sway * (u * 2 - 1) + skew * v * tall) + down * (v * low) + out * (turned + ripple)
        }
        let across = 9, deep = 5
        func normal(_ u: Float, _ v: Float) -> F3 {
            let n = simd_normalize(simd_cross(at(u + 0.01, v) - at(u - 0.01, v), at(u, v + 0.01) - at(u, v - 0.01)))
            return simd_dot(n, out) < 0 ? -n : n
        }
        for i in 0..<across {
            for j in 0..<deep {
                let spots = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)].map { SIMD2(Float($0.0) / Float(across), Float($0.1) / Float(deep)) }
                face(spots.map { at($0.x, $0.y) }, spots.map { normal($0.x, $0.y) }, spots.map { base + SIMD2($0.x * wide, $0.y * tall) }, tone, .hide)
            }
        }
    }

    func cord(_ radius: Float, _ length: Float = 3) {
        let kept = thick
        thick = min(kept, radius * 2)
        defer { thick = kept }
        weigh = { 4 * $0.y * (1 - $0.y) }
        let old = random.unit()
        dress(.rope, Hue.rope)
        let origin = bones[current].origin
        let sides = 6
        for i in 0..<sides {
            let g0 = Float(i) / Float(sides) * 2 * .pi, g1 = Float(i + 1) / Float(sides) * 2 * .pi
            let n0 = F3(cos(g0), 0, sin(g0)), n1 = F3(cos(g1), 0, sin(g1))
            for k in 0..<8 {
                let t0 = Float(k) / 8, t1 = Float(k + 1) / 8
                face([origin + n0 * radius + up * t0, origin + n1 * radius + up * t0, origin + n1 * radius + up * t1, origin + n0 * radius + up * t1], [n0, n1, n1, n0],
                     [SIMD2(3 + old + t0 * length, 3 + g0 * 0.3), SIMD2(3 + old + t0 * length, 3 + g1 * 0.3), SIMD2(3 + old + t1 * length, 3 + g1 * 0.3), SIMD2(3 + old + t1 * length, 3 + g0 * 0.3)], Hue.rope, .rope)
            }
        }
        weigh = nil
    }

    func skein(_ at: F3, _ height: Float, _ radius: Float) {
        weigh = { max(0, 1 - abs($0.y) / (height / 2)) }
        dress(.rope, Hue.sinew)
        for i in 0..<9 {
            let g = Float(i) / 9 * 2 * .pi
            let o = at + F3(cos(g), 0, sin(g)) * radius
            rod(o - up * height / 2, o + up * height / 2, radius * 0.4, nil, 5, caps: false, pieces: 8)
        }
        weigh = nil
    }

    func tinder(_ count: Int, _ frame: Set<Int>) -> [(Int, F3)] {
        let total = links.count / 2
        guard total > 0 else { return [] }
        var out: [(Int, F3)] = [], tries = 0
        while out.count < count && tries < 6000 {
            tries += 1
            let a = Int(random.unit() * Float(total)) % total, k = Int(links[a * 2])
            guard frame.contains(k), links[a * 2 + 1] == 0 else { continue }
            let near = a / 4 * 4 + (a + 2) % 4
            let b = near < total && Int(links[near * 2]) == k ? near : a
            func point(_ i: Int) -> F3 { F3(points[i * 3], points[i * 3 + 1], points[i * 3 + 2]) }
            let p = point(a) + (point(b) - point(a)) * random.unit()
            if out.allSatisfy({ $0.0 != k || simd_distance($0.1, p) > 0.25 }) { out.append((k, p)) }
        }
        return out
    }

    func settle() {
        var ways: [F3] = []
        for x: Float in [-1, 0, 1] { for y: Float in [-1, 0, 1] { for z: Float in [-1, 0, 1] where x != 0 || y != 0 || z != 0 { ways.append(F3(x, y, z)) } } }
        var best = [[(Float, F3)]](repeating: ways.map { _ in (-Float.infinity, F3.zero) }, count: bones.count)
        for i in 0..<(points.count / 3) {
            let k = Int(links[i * 2])
            let p = F3(points[i * 3], points[i * 3 + 1], points[i * 3 + 2])
            for w in ways.indices {
                let d = simd_dot(p, ways[w])
                if d > best[k][w].0 { best[k][w] = (d, p) }
            }
        }
        for k in bones.indices {
            var hull: [F3] = []
            for (_, p) in best[k] where !hull.contains(where: { simd_distance($0, p) < 0.04 }) { hull.append(p) }
            var long: Float = 0
            for a in hull { for b in hull where simd_distance(a, b) > long { long = simd_distance(a, b); bones[k].axis = simd_normalize(b - a) } }
            bones[k].hull = hull
        }
    }

    func geometry(_ material: SCNMaterial) -> [SCNGeometry] {
        let count = points.count / 3
        func source(_ values: [Float], _ semantic: SCNGeometrySource.Semantic, _ format: MTLVertexFormat, _ width: Int) -> SCNGeometrySource? {
            values.withUnsafeBufferPointer { raw in
                MeshStore.buffer(raw).map { SCNGeometrySource(buffer: $0, vertexFormat: format, semantic: semantic, vertexCount: count, dataOffset: 0, dataStride: width * 4) }
            }
        }
        let sources = [source(points, .vertex, .float3, 3), source(normals, .normal, .float3, 3), source(colors, .color, .float4, 4), source(coords, .texcoord, .float2, 2), source(links, .texcoord, .float2, 2)].compactMap { $0 }
        return (0..<4).map { level in
            let g = SCNGeometry(sources: sources, elements: MeshStore.element(Array(parts[0..<(4 - level)].joined()), vertices: count).map { [$0] })
            g.materials = [material]
            return g
        }
    }
}

private enum Task {
    case stand, tread, crank, haul, load, push, carry, grease
}

private struct Station {
    var place: F3
    var yaw: Float
    var task: Task
}

private struct Figure {
    var body = 0, legL = 0, legR = 0, armL = 0, armR = 0

    init(_ f: Forge, _ attacker: Bool, _ n: Int) {
        f.unit = 1
        let cloth = (attacker ? Hue.ember : Hue.tide) * f.random.span(0.75, 1.3)
        body = f.bone()
        f.dress(.cloth, cloth)
        f.lathe([SIMD2(0.24, 0.66), SIMD2(0.2, 0.95), SIMD2(0.215, 1.25), SIMD2(0.17, 1.42), SIMD2(0.06, 1.48)], .zero, up, 8, squash: 0.72)
        f.dress(.hide, Hue.hide)
        f.rim(F3(0, 0.96, 0), up, 0.17, 0.215, 0.07, 8)
        f.beam(F3(-0.13, 1.4, 0.13), F3(0.13, 1.0, 0.16), 0.05, 0.03, F3(0, 0, 1))
        f.dress(.cloth, Hue.flesh * f.random.span(0.55, 1.05))
        f.ball(F3(0, 1.6, 0.01), 0.115, squash: 1.15)
        if n % 3 == 0 {
            f.dress(.cloth, cloth * 0.7)
            f.lathe([SIMD2(0.17, 1.42), SIMD2(0.145, 1.58), SIMD2(0.12, 1.7), SIMD2(0, 1.79)], F3(0, 0, -0.025), up, 8)
        } else {
            f.dress(.iron, Hue.iron * 1.5)
            f.lathe(attacker ? [SIMD2(0.21, 1.63), SIMD2(0.125, 1.67), SIMD2(0.09, 1.76), SIMD2(0, 1.8)] : [SIMD2(0.13, 1.61), SIMD2(0.125, 1.7), SIMD2(0.07, 1.8), SIMD2(0, 1.86)], .zero, up, 8)
        }
        for side: Float in [-1, 1] {
            let leg = f.bone(F3(side * 0.1, 0.86, 0))
            if side < 0 { legL = leg } else { legR = leg }
            f.dress(.cloth, Hue.hide * 0.9)
            f.rod(F3(side * 0.1, 0.88, 0), F3(side * 0.11, 0.45, 0.02), 0.095, 0.07, 6)
            f.dress(.hide, Hue.hide * 0.7)
            f.rod(F3(side * 0.11, 0.46, 0.02), F3(side * 0.115, 0.06, 0), 0.075, 0.055, 6)
            f.beam(F3(side * 0.115, 0.05, -0.06), F3(side * 0.115, 0.05, 0.19), 0.1, 0.09)
        }
        for side: Float in [-1, 1] {
            let arm = f.bone(F3(side * 0.24, 1.36, 0))
            if side < 0 { armL = arm } else { armR = arm }
            f.dress(.cloth, cloth * 1.1)
            f.rod(F3(side * 0.23, 1.39, 0), F3(side * 0.27, 1.08, 0.02), 0.07, 0.055, 6)
            f.dress(.cloth, Hue.flesh * 0.8)
            f.rod(F3(side * 0.27, 1.09, 0.02), F3(side * 0.25, 0.83, 0.1), 0.05, 0.038, 6)
            f.ball(F3(side * 0.25, 0.8, 0.11), 0.052)
        }
    }
}

private struct Debris {
    var bone: Int
    var rest: Mat
    var info: F4
    var center: F3
    var position: F3
    var velocity: F3
    var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var spin: F3
    var corners: [F3]
    var inertia: Float
    var still: Float = 0
}

private struct Walker {
    var at = F3()
    var yaw: Float = 0
    var lean: Float = 0
    var stride: Float = 0
    var arms = SIMD2<Float>()
    var pace: Float = 0
    var gait: Float = 0
    var busy: Float = 1
    var down: Float = 0
    var known = false
}

private struct Rig {
    var kind: MachineKind
    var frame: [Int] = []
    var named: [String: Int] = [:]
    var bones: Range<Int> = 0..<0
    var tinder: [(Int, F3)] = []
    var scale: Float = 1
    var walkers: [Walker] = []
    var sway = MachineSway()
    var tilt = matrix_identity_float4x4
    var crew: [Figure] = []
    var stations: [Station] = []
    var debris: [Debris] = []
    var broken = false
    var phase: Float = 0
    var lastTension: Float = 0

    subscript(_ name: String) -> Int { named[name]! }
}

private struct Sprite {
    var center: F3
    var axis: F3
    var tint: F4
    var size: Float
    var seed: Float
}

private struct Puff {
    var origin: F3
    var velocity: F3
    var born: Double
    var life: Float
    var size: Float
    var tone: F3
    var alpha: Float
    var glow: Bool
}

final class MachineView {
    private static let rows = 2048
    private static let spriteLimit = 640
    private static let trailLength = 14
    private let root = SCNNode()
    private var forges: [Forge] = []
    private var offsets: [Int] = []
    private var nodes: [SCNNode] = []
    private var frames: [[SCNGeometry]] = []
    private var anchors: [F3] = []
    private var levels: [Int] = []
    private var counts: [[Int]] = []
    private var missile = 0
    private var used = 0
    private var air = AirState()
    private var beats = 0
    private var damp: Float = 0.3
    private var lamps: [F4] = []
    var ground: (Float, Float) -> Float = { Float(MachineMap.ground(Double($0), Double($1))) }
    var grips: [Int: [SIMD3<Float>]] = [:]
    var pixels: (_ at: SIMD3<Float>, _ radius: Float) -> Float = { _, _ in 200 }
    var census: [[Int]] { counts }
    var people: [SIMD4<Float>] { rigs.flatMap { $0.walkers.map { SIMD4($0.at, $0.yaw) } } }
    var leans: [SIMD2<Float>] { rigs.map { SIMD2(Float($0.sway.pitch), Float($0.sway.roll)) } }
    var trianglesDrawn: Int { levels.indices.reduce(0) { $0 + (nodes[$1].isHidden ? 0 : counts[$1][levels[$1]]) } }
    private var texture: MTLTexture?
    private let skin = SCNMaterial()
    private var pales: [SCNMaterial] = []
    private var paled: [Bool] = []
    static let ghosts = 4
    private var written = [0, 0, 0]
    private var worn: [Int] = []
    private var rigs: [Rig] = []
    private var matrix = [Mat](repeating: nowhere, count: MachineView.rows)
    private var info = [F4](repeating: .zero, count: MachineView.rows)
    private var packed: [F4] = []
    private var bolts: [Int] = []
    private var rocks: [Int] = []
    private var trails: [Int: [F3]] = [:]
    private var puffs: [Puff] = []
    private var sprites: [Sprite] = []
    private var spriteNode = SCNNode()
    private var spriteFrames: [(MTLBuffer, SCNGeometry)] = []
    private var turn = 0
    private var last: Double?
    private var remainder: Float = 0
    private var fired = [Double](repeating: -100, count: 8)
    private var dice = Seed(state: 5)
    private(set) var triangles = 0
    private var loadTime: [Double] = MachineTuning.night.load

    static let every: [MachineTroupe.Role] = [(MachineKind.trebuchet, true), (.coveredRam, true), (.springald, true), (.ballista, false), (.ballista, false), (.dropCrane, false), (.powderCharge, true), (.powderCharge, true)]
        .map { MachineTroupe.Role(kind: $0.0, attacker: $0.1, scale: $0.0.spec.scale) }

    init(root parent: SCNNode?, roles: [MachineTroupe.Role] = MachineView.every) {
        root.name = "machines"
        parent?.addChildNode(root)
        fired = [Double](repeating: -100, count: roles.count)
        for (i, role) in roles.enumerated() {
            let kind = role.kind
            var rig: Rig
            let f = Forge()
            f.random = Seed(state: UInt64(i * 31 + 7))
            f.unit = Float(role.scale)
            switch kind {
            case .trebuchet: rig = MachineView.trebuchet(f)
            case .coveredRam: rig = MachineView.ram(f)
            case .springald: rig = MachineView.torsion(f, many: true)
            case .ballista: rig = MachineView.torsion(f, many: false)
            case .dropCrane: rig = MachineView.crane(f)
            case .powderCharge: rig = MachineView.charge(f)
            }
            rig.bones = 0..<f.bones.count
            rig.tinder = f.tinder(kind == .trebuchet ? 44 : kind == .coveredRam ? 32 : 18, Set(rig.frame))
            for n in rig.stations.indices { rig.crew.append(Figure(f, role.attacker, n + i)) }
            rig.scale = Float(role.scale)
            rig.walkers = rig.crew.map { _ in Walker() }
            rigs.append(rig)
            forges.append(f)
        }
        missile = forges.count
        forges.append(Forge())
        MachineView.missiles(forges[missile], &bolts, &rocks)
        var total = 0
        for f in forges {
            f.settle()
            offsets.append(total)
            for i in stride(from: 0, to: f.links.count, by: 2) { f.links[i] += Float(total) }
            total += f.bones.count
        }
        precondition(total <= MachineView.rows - 9)
        used = total
        anchors = forges.map { _ in .zero }
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let layout = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 12, height: total + 9, mipmapped: false)
        layout.usage = .shaderRead
        layout.storageMode = .shared
        guard let made = device.makeTexture(descriptor: layout) else { return }
        texture = made
        skin.lightingModel = .physicallyBased
        skin.diffuse.contents = NSColor.white
        skin.roughness.contents = 0.7
        skin.metalness.contents = 0.0
        skin.isDoubleSided = true
        let surface = Scans.shared.bind(skin, scanSet) ? scannedShader : surfaceShader
        skin.shaderModifiers = [.geometry: boneShader, .surface: surface].mapValues { $0.replacingOccurrences(of: "LASTROW", with: "\(total)") }
        skin.setValue(SCNMaterialProperty(contents: made), forKey: "machineRig")
        skin.setValue(SCNMaterialProperty(contents: made), forKey: "machineLamps")
        skin.setValue(NSNumber(value: Float(0)), forKey: "machinePhase")
        for _ in 0..<min(MachineView.ghosts, roles.count) {
            let p = SCNMaterial()
            p.lightingModel = .physicallyBased
            p.diffuse.contents = NSColor.white
            p.roughness.contents = 0.7
            p.metalness.contents = 0.0
            p.isDoubleSided = true
            _ = Scans.shared.bind(p, scanSet)
            p.shaderModifiers = [.geometry: boneShader, .surface: MachineView.ghostly(surface)].mapValues { $0.replacingOccurrences(of: "LASTROW", with: "\(total)") }
            p.setValue(SCNMaterialProperty(contents: made), forKey: "machineRig")
            p.setValue(SCNMaterialProperty(contents: made), forKey: "machineLamps")
            p.setValue(NSNumber(value: Float(0)), forKey: "machinePhase")
            p.setValue(NSNumber(value: Float(0)), forKey: "machinePale")
            p.setValue(NSNumber(value: Float(1)), forKey: "machineLeft")
            FlameField.shared.adopt(p)
            pales.append(p)
            paled.append(false)
        }
        packed = [F4](repeating: .zero, count: (total + 9) * 4)
        for (n, f) in forges.enumerated() {
            let set = f.geometry(skin)
            let box = n == missile ? (SCNVector3(-150, -10, -170), SCNVector3(150, 80, 95)) : (SCNVector3(-13, -4, -13), SCNVector3(13, n < roles.count && roles[n].kind == .trebuchet ? 19 : 11, 13))
            for g in set { g.boundingBox = (min: box.0, max: box.1) }
            let node = SCNNode(geometry: set[0])
            node.boundingBox = (min: box.0, max: box.1)
            node.castsShadow = n != missile
            root.addChildNode(node)
            nodes.append(node)
            frames.append(set)
            levels.append(0)
            worn.append(0)
            counts.append((0..<4).map { level in f.parts[0..<(4 - level)].reduce(0) { $0 + $1.count } / 3 })
            triangles += counts[n][0]
            f.points = []
            f.normals = []
            f.colors = []
            f.coords = []
            f.links = []
            f.parts = []
        }
        upload()
        makeSprites(device)
        if let pale = pales.first, let shape = frames.first?.first { for shade in [false, true] { Warmup.also(shape, [pale], shadow: shade) } }
        if let sprites = spriteFrames.first?.1 { Warmup.also(sprites, sprites.materials) }
    }

    func reset() {
        for i in rigs.indices {
            rigs[i].broken = false
            rigs[i].debris = []
            rigs[i].phase = 0
            rigs[i].lastTension = 0
            rigs[i].sway = MachineSway()
            rigs[i].tilt = matrix_identity_float4x4
            rigs[i].walkers = rigs[i].walkers.map { _ in Walker() }
        }
        trails = [:]
        puffs = []
        last = nil
        remainder = 0
        dice = Seed(state: 5)
        fired = [Double](repeating: -100, count: rigs.count)
    }

    func update(_ m: Machines, time: Double) { update(m.frame, time: time) }

    func update(_ m: MachineFrame, time: Double) {
        guard time.isFinite, texture != nil else { return }
        if let last, time < last { reset() }
        let dt = Float(min(2, max(0, time - (last ?? time))))
        last = time
        remainder += dt
        beats = Int(time * 60)
        var steps = 0
        while remainder >= 1.0 / 90 { remainder -= 1.0 / 90; steps += 1 }
        sprites.removeAll(keepingCapacity: true)
        lamps.removeAll(keepingCapacity: true)
        loadTime = m.load
        air = m.air
        damp = Float(m.wet)
        for i in m.all.indices where i < rigs.count {
            anchors[i] = F3(Float(m.all[i].x), Float(m.all[i].y), Float(m.all[i].z))
            choose(i)
            let gone = m.hidden.contains(i)
            if nodes[i].isHidden != gone { nodes[i].isHidden = gone }
            if gone { continue }
            pose(i, m.all[i], m.time, time, dt, steps)
            if m.all[i].kind == .coveredRam { harness(i, m) }
        }
        fly(m, time)
        smoke(time)
        turn = (turn + 1) % 3
        upload()
    }

    private func choose(_ i: Int) {
        let at = anchors[i], density = pixels(at + up * 2, 4)
        var level = 0
        for (n, size) in Forge.grades.reversed().enumerated() {
            let edge: Float = levels[i] > n ? 2.0 : 1.7
            if size * density < edge { level = n + 1 }
        }
        levels[i] = level
    }

    private func upload() {
        var owner = 0
        for i in 0..<used {
            while owner + 1 < offsets.count && i >= offsets[owner + 1] { owner += 1 }
            var a = matrix[i]
            a.columns.3 -= F4(anchors[owner], 0)
            packed[i * 4] = F4(a.columns.0.x, a.columns.1.x, a.columns.2.x, a.columns.3.x)
            packed[i * 4 + 1] = F4(a.columns.0.y, a.columns.1.y, a.columns.2.y, a.columns.3.y)
            packed[i * 4 + 2] = F4(a.columns.0.z, a.columns.1.z, a.columns.2.z, a.columns.3.z)
            packed[i * 4 + 3] = info[i]
        }
        if lamps.count > 8 { lamps.sort { $0.w > $1.w } }
        let lit = min(8, lamps.count)
        packed[used * 4] = F4(damp, Float(lit), 0, 0)
        for k in 0..<lit { packed[(used + 1 + k) * 4] = lamps[k] }
        packed.withUnsafeBytes {
            texture?.replace(region: MTLRegionMake2D(turn * 4, 0, 4, used + 1 + lit), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 64)
        }
        skin.setValue(NSNumber(value: Float(turn)), forKey: "machinePhase")
        for i in pales.indices where paled[i] { pales[i].setValue(NSNumber(value: Float(turn)), forKey: "machinePhase") }
        for n in nodes.indices where !nodes[n].isHidden {
            if nodes[n].simdPosition != anchors[n] { nodes[n].simdPosition = anchors[n] }
            if worn[n] != levels[n] { worn[n] = levels[n]; nodes[n].geometry = frames[n][levels[n]] }
        }
        guard spriteFrames.count == 3 else { return }
        let count = min(sprites.count, MachineView.spriteLimit)
        if spriteNode.isHidden != (count == 0) { spriteNode.isHidden = count == 0 }
        guard count > 0 else { return }
        let raw = spriteFrames[turn].0.contents().bindMemory(to: Float.self, capacity: MachineView.spriteLimit * 56)
        var at = 0
        for glowing in [false, true] {
            for s in sprites where (s.seed >= 1) == glowing && at < count {
                for c in 0..<4 {
                    let k = (at * 4 + c) * 14
                    raw[k] = s.center.x; raw[k + 1] = s.center.y; raw[k + 2] = s.center.z
                    raw[k + 3] = s.axis.x; raw[k + 4] = s.axis.y; raw[k + 5] = s.axis.z
                    raw[k + 6] = s.tint.x; raw[k + 7] = s.tint.y; raw[k + 8] = s.tint.z; raw[k + 9] = s.tint.w
                    raw[k + 10] = c == 0 || c == 3 ? -1 : 1
                    raw[k + 11] = c < 2 ? -1 : 1
                    raw[k + 12] = s.size; raw[k + 13] = s.seed
                }
                at += 1
            }
        }
        if written[turn] > count { (raw + count * 56).update(repeating: 0, count: (written[turn] - count) * 56) }
        written[turn] = count
        spriteNode.geometry = spriteFrames[turn].1
    }

    private static func ghostly(_ surface: String) -> String {
        var s = surface
        if let r = s.range(of: "#pragma arguments\n") { s.insert(contentsOf: "float machinePale;\nfloat machineLeft;\n", at: r.upperBound) }
        if let r = s.range(of: "#pragma body\n") {
            s.insert(contentsOf: "float2 msieve = fract(in.fragmentPosition.xy * float2(0.7548777, 0.5698403));\nif (fract(msieve.x + msieve.y) > machineLeft) discard_fragment();\n", at: r.upperBound)
        }
        return s + "\n_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.16 + 0.35 * dot(_surface.diffuse.rgb, float3(0.3333))), machinePale);\n_surface.emission.rgb *= 1.0 - machinePale;\n_surface.metalness *= 1.0 - machinePale;\n"
    }

    func pale(_ i: Int, _ amount: Float, left: Float) {
        guard pales.indices.contains(i), frames.indices.contains(i) else { return }
        let on = amount > 0.001 || left < 0.999
        if on {
            pales[i].setValue(NSNumber(value: min(1, max(0, amount))), forKey: "machinePale")
            pales[i].setValue(NSNumber(value: max(0, left) * (1 - 0.68 * min(1, max(0, amount)))), forKey: "machineLeft")
        }
        nodes[i].castsShadow = !on || amount < 0.5 && left > 0.5
        guard on != paled[i] else { return }
        paled[i] = on
        for g in frames[i] { g.materials = g.materials.map { _ in on ? pales[i] : skin } }
    }

    func rehearse(_ spot: SIMD3<Float>?) {
        for i in pales.indices { pale(i, spot == nil ? 0 : 0.5, left: 1) }
        for n in nodes.indices {
            nodes[n].isHidden = spot == nil && n != missile
            nodes[n].simdPosition = spot ?? .zero
        }
        spriteNode.isHidden = spot == nil
        spriteNode.simdPosition = spot ?? .zero
        if spriteNode.geometry == nil { spriteNode.geometry = spriteFrames.first?.1 }
    }

    func size(_ i: Int) -> SIMD3<Float> {
        var low = F3(repeating: 100), high = F3(repeating: -100)
        for k in rigs[i].frame {
            let bone = forges[i].bones[k]
            low = simd_min(low, bone.origin + bone.low)
            high = simd_max(high, bone.origin + bone.high)
        }
        return F3(max(high.x, -low.x) * 2, high.y, high.z - low.z) * rigs[i].scale
    }

    private func makeSprites(_ device: MTLDevice) {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.blendMode = .alpha
        material.shaderModifiers = [.geometry: spriteVertex, .fragment: spriteFragment]
        var order: [UInt32] = []
        for i in 0..<UInt32(MachineView.spriteLimit) { order += [0, 1, 2, 0, 2, 3].map { i * 4 + $0 } }
        let element = SCNGeometryElement(indices: order, primitiveType: .triangles)
        let count = MachineView.spriteLimit * 4
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(length: count * 56, options: .storageModeShared) else { return }
            func source(_ s: SCNGeometrySource.Semantic, _ f: MTLVertexFormat, _ o: Int) -> SCNGeometrySource {
                SCNGeometrySource(buffer: buffer, vertexFormat: f, semantic: s, vertexCount: count, dataOffset: o, dataStride: 56)
            }
            let g = SCNGeometry(sources: [source(.vertex, .float3, 0), source(.normal, .float3, 12), source(.color, .float4, 24), source(.texcoord, .float2, 40), source(.texcoord, .float2, 48)], elements: [element])
            g.materials = [material]
            g.boundingBox = (min: SCNVector3(-150, -10, -170), max: SCNVector3(150, 80, 95))
            spriteFrames.append((buffer, g))
        }
        spriteNode.castsShadow = false
        spriteNode.renderingOrder = 30
        spriteNode.isHidden = true
        root.addChildNode(spriteNode)
    }

    private func set(_ i: Int, _ bone: Int, _ value: Mat, _ extra: F4 = .zero, char: Float = 0) {
        let k = offsets[i] + bone
        matrix[k] = value
        info[k] = F4(char, extra.y, extra.z, extra.w)
    }

    private func part(_ i: Int, _ name: String, _ base: Mat, _ local: Mat = matrix_identity_float4x4, _ extra: F4 = .zero, char: Float = 0) {
        let bone = rigs[i][name]
        set(i, bone, base * shift(forges[i].bones[bone].origin) * local, extra, char: char)
    }

    private func rope(_ i: Int, _ name: String, _ a: F3, _ b: F3, sag: Float = 0, char: Float = 0) {
        var m = link(a, b)
        let k = rigs[i].scale
        m.columns.0 *= k
        m.columns.2 *= k
        let w = wind((a + b) / 2)
        set(i, rigs[i][name], m, F4(0, 0, (sag * (1 + 0.05 * simd_length(w)) + 0.004 * simd_length(w) * sin(Float(beats) * 0.09 + a.x)) / k, 0), char: char)
    }

    private func wind(_ p: F3) -> F3 {
        let w = Air.wind(air, x: p.x, z: p.z, above: max(0.4, p.y - ground(p.x, p.z)))
        return F3(w.x, 0, w.y)
    }

    private func flame(_ at: F3, _ reach: Float, _ n: Int, _ time: Double, _ strength: Float) {
        let k = Float(n), cycle = Float(time) * (1.1 + 0.07 * Float(n % 7)) + k * 0.37
        let t = cycle - floor(cycle), life = sin(t * .pi)
        let drift = (Float(time) * 0.021 + k * 0.137).truncatingRemainder(dividingBy: 1)
        let size = reach * (0.55 + 0.6 * t), lean = wind(at + up) * 0.11 * size
        sprites.append(Sprite(center: at + lean * 0.5 + up * (size * 0.35 + 0.3 * t * reach), axis: lean + up * size, tint: F4(1.7, 0.62, 0.13, 0.85 * life * strength), size: size * 0.3, seed: 1.999 - 0.99 * drift))
    }

    private func fume(_ at: F3, _ size: Float, _ n: Int, _ time: Double, _ strength: Float) {
        let rise = Float(time) * 0.2 + Float(n) * 0.29, u = rise - floor(rise), age = u * 5
        let w = wind(at + up * 3)
        sprites.append(Sprite(center: at + w * (age * 0.55) + up * (1.5 * age * (1 - 0.35 * u)), axis: .zero, tint: F4(simd_mix(F3(0.20, 0.085, 0.03), F3(0.066, 0.066, 0.072), F3(repeating: min(1, u * 3.5))), strength * (1 - u) * (1 - u) * min(1, u * 6)), size: size * (0.5 + 2.2 * u),
                              seed: (Float(n) * 0.13).truncatingRemainder(dividingBy: 0.95)))
    }

    private func hide(_ i: Int, _ name: String) { set(i, rigs[i][name], nowhere) }

    private func pose(_ i: Int, _ m: Machine, _ clock: Double, _ time: Double, _ dt: Float, _ steps: Int) {
        let foot = F3(Float(m.x), Float(m.y), Float(m.z))
        let since = Float(clock - m.firedAt)
        let delay = Float(m.kind.spec.releaseDelay)
        if m.firedAt > fired[i] {
            fired[i] = m.firedAt
            if m.kind != .coveredRam { kick(foot + F3(0, 0.3, 0), 5, 0.8, time + Double(delay)) }
        }
        let char = min(0.9, Float(1 - m.hp) * 0.3 + (m.heat > 0 ? 0.2 : 0)) + (m.heat > 0 ? 1 : 0)
        let scale = rigs[i].scale
        rock(i, m, foot, since - delay, steps)
        let base = shift(foot) * spin(Float(m.heading), up) * rigs[i].tilt * grow(scale)
        let tension = Float(m.tension)
        let effort = m.state == .winding && tension > rigs[i].lastTension + 0.00001
        rigs[i].lastTension = tension
        if effort { rigs[i].phase += dt * 1.7 }
        if m.state == .wrecked {
            if !rigs[i].broken {
                rigs[i].broken = true
                shatter(i, m, foot, char)
                if m.kind == .powderCharge && m.ammo == 0 { burst(foot, time) } else { kick(foot + F3(0, 1, 0), 26, 2.2, time) }
            }
            tumble(i, m, foot, steps)
            for d in rigs[i].debris {
                let k = offsets[i] + d.bone
                matrix[k] = shift(d.position) * Mat(d.turn) * shift(-d.center) * d.rest
                info[k] = d.info
            }
        } else {
            switch m.kind {
            case .trebuchet: poseTrebuchet(i, m, base, since, delay, char)
            case .coveredRam: poseRam(i, m, base, since, delay, char)
            case .springald, .ballista: poseTorsion(i, m, foot, since, delay, char)
            case .dropCrane: poseCrane(i, m, foot, since, char)
            case .powderCharge: poseCharge(i, m, base, since, time)
            }
        }
        if m.built < 1 && m.state != .wrecked { raise(i, m, base, foot, scale) }
        poseCrew(i, m, base, foot, effort, since, time, dt)
        if m.heat > 0 {
            let size = Float(m.kind.spec.size), heat = min(1, 0.35 + Float(m.heat))
            let tall: Float = m.kind == .trebuchet ? 6 : m.kind == .dropCrane ? 3 : 1.6
            lamps.append(F4(foot + up * (0.6 + tall * 0.45) + F3(sin(Float(m.heading)), 0, cos(Float(m.heading))) * size * 0.25, 9 * heat * (0.9 + 0.1 * sin(Float(beats) * 0.21))))
            let count = min(rigs[i].tinder.count, Int(Float(rigs[i].tinder.count) * heat))
            for n in 0..<count {
                let (bone, local) = rigs[i].tinder[n]
                let m = matrix[offsets[i] + bone]
                guard m.columns.1.y != 0 || m.columns.0.x != 0 else { continue }
                let at = place(m, local)
                guard at.y > foot.y - 3 else { continue }
                let reach = (0.7 + 1.05 * heat) * (0.55 + 0.17 * Float(n % 6)) * (size > 2 ? 1.25 : 0.8)
                flame(at, reach, n * 2, time, heat)
                flame(at + up * 0.12, reach * 0.7, n * 2 + 1, time, heat)
            }
            for n in 0..<18 {
                let k = Float(n), high = (k * 0.618).truncatingRemainder(dividingBy: 1)
                let near = size * (1 - 0.6 * high) * 0.5
                fume(foot + F3(sin(k * 2.4) * near, 0.8 + tall * high, cos(k * 2.4) * near), 0.55 * size, n, time, 0.6 * heat)
            }
        }
    }

    private func rock(_ i: Int, _ m: Machine, _ foot: F3, _ after: Float, _ steps: Int) {
        guard m.post == nil, m.kind != .dropCrane, m.kind != .powderCharge, m.state != .wrecked else { return }
        var s = rigs[i].sway
        let front = F3(sin(Float(m.heading)), 0, cos(Float(m.heading))), side = F3(front.z, 0, -front.x)
        let moving = m.state == .rolling || m.kind == .coveredRam
        var pitch: Float = 0, roll: Float = 0, bed = SIMD2<Float>()
        if moving {
            func level(_ p: F3) -> Float { ground(p.x, p.z) }
            bed.x = max(-0.2, min(0.2, (level(foot + front * 3) - level(foot - front * 3)) / 6))
            bed.y = max(-0.15, min(0.15, (level(foot + side * 1.6) - level(foot - side * 1.6)) / 3.2))
        }
        let drive = Float(m.drive), swing = Float(m.swing), way = Float(m.travel)
        let rough = min(1, abs(drive) / 0.2)
        pitch += rough * (0.0045 * sin(way * 1.9) + 0.003 * sin(way * 4.7 + 1))
        roll += rough * (0.006 * sin(way * 1.3 + 2) + 0.003 * sin(way * 3.9)) - 0.12 * swing * min(1, abs(swing) / 0.02)
        if m.state == .rolling && m.strain < 1 { pitch -= 0.006 * Float(m.strain) * (1 + 0.35 * sin(Float(beats) * 0.13)) }
        s.update(m.kind, bed: SIMD2(Double(bed.x), Double(bed.y)), shake: SIMD2(Double(pitch), Double(roll)), drive: m.drive, swing: m.swing, after: Double(after), steps: steps)
        rigs[i].sway = s
        rigs[i].tilt = spin(-Float(s.pitch), F3(1, 0, 0)) * spin(Float(s.roll), F3(0, 0, 1))
    }

    private func raise(_ i: Int, _ m: Machine, _ base: Mat, _ foot: F3, _ scale: Float) {
        let home = shift(foot) * spin(Float(m.home), up)
        let total = Float(rigs[i].bones.count)
        let done = Float(m.built) * (total + 1)
        let high = m.post != nil
        for (n, bone) in rigs[i].bones.enumerated() {
            let t = ease(0, 1, done - Float(n))
            if t >= 1 { continue }
            let k = offsets[i] + bone
            let b = forges[i].bones[bone]
            if b.soft { matrix[k] = nowhere; continue }
            var lay = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let target = high ? F3(1, 0, 0) : F3(0, 0, 1)
            let from = simd_dot(b.axis, target) < 0 ? -b.axis : b.axis
            if simd_length(from - target) > 0.01 { lay = simd_quatf(from: from, to: target) }
            let column = Float(n % 5), row = Float(n / 5)
            let slot = high ? F3(0.9 * (column - 2) * 0.5, 0.16 + row * 0.13, -1.25 + 0.16 * (row.truncatingRemainder(dividingBy: 2)))
                : F3((i == 2 ? 2.0 : 3.0) + column * 0.4, 0.16 + row * 0.2, (row.truncatingRemainder(dividingBy: 3) - 1) * 0.35)
            let rest = place(matrix[k], (b.low + b.high) / 2)
            let pile = place(high ? home : base, slot)
            let settled = high ? spin(Float(m.home), up) * Mat(lay) : spin(Float(m.heading), up) * Mat(lay)
            let current = simd_quatf(simd_float3x3(columns: (simd_normalize(xyz(matrix[k].columns.0)), simd_normalize(xyz(matrix[k].columns.1)), simd_normalize(xyz(matrix[k].columns.2)))))
            let turned = simd_slerp(simd_quatf(settled), current, t)
            let at = simd_mix(pile, rest, F3(repeating: t)) + up * (sin(t * .pi) * 1.1)
            matrix[k] = shift(at) * Mat(turned) * grow(scale) * shift(-(b.low + b.high) / 2)
        }
    }

    private func xyz(_ v: F4) -> F3 { F3(v.x, v.y, v.z) }

    private func poseTrebuchet(_ i: Int, _ m: Machine, _ base: Mat, _ since: Float, _ delay: Float, _ char: Float) {
        let axle = F3(0, Float(Machines.axle), 0)
        let long = Float(Machines.longArm), reach = Float(Machines.sling)
        let progress = min(1, Float(m.tension / max(0.01, m.goalTension)))
        let ready: Float = 2.79
        let loose = Float(Machines.armRelease)
        var angle = acos(max(-1, min(1, 1 - 1.94 * progress)))
        var pouch: F3
        var roped = progress > 0.02
        var swing: Float = 0
        var rock: Float = 0
        var bend = -0.10 * progress
        func tip(_ a: Float) -> F3 { axle + F3(0, long * cos(a), -long * sin(a)) }
        let q = since - delay
        if m.state == .firing {
            let u = max(0, min(1, since / delay))
            angle = ready + (loose - ready) * pow(u, 1.6)
            let lay = 1.5 * Float.pi + (Float(m.elevation) - 1.5 * .pi) * pow(u, 1.7)
            pouch = tip(angle) + F3(0, cos(lay), -sin(lay)) * reach
            pouch.y = max(0.36, pouch.y)
            roped = false
            swing = -0.5 * sin(u * .pi)
            rock = 0.012 * sin(u * 9) * u
            bend = -0.42 * sin(u * .pi)
        } else {
            let fade = q >= 0 && q < 12 ? exp(-0.8 * q) : 0
            angle += fade * (loose * cos(2.4 * q) - 1.02 * sin(2.4 * q))
            swing = fade * 0.7 * sin(3.1 * q)
            rock = fade * 0.035 * sin(7 * q)
            bend += fade * 0.3 * cos(13 * q) * exp(-1.4 * max(0, q))
            let hang = tip(angle) + F3(0, -reach * 0.94, reach * 0.3 * fade * sin(2.4 * q))
            let bed = F3(0, 0.36, 1.45)
            pouch = simd_mix(hang, bed, F3(repeating: ease(0.7, 0.99, progress)))
            pouch.y = max(0.36, pouch.y)
            roped = roped && q > 1.4 || m.firedAt < 0 && roped
        }
        let body = base * shift(F3(0, 0, -rock * 4)) * spin(rock, F3(1, 0, 0))
        for bone in rigs[i].frame { set(i, bone, body * shift(forges[i].bones[bone].origin), char: char) }
        let arm = spin(-(angle), F3(1, 0, 0))
        part(i, "arm", body, arm, F4(0, 0, bend, 0), char: char)
        let short = axle + F3(0, -1.25 * cos(angle), 1.25 * sin(angle))
        set(i, rigs[i]["weight"], body * shift(short) * spin(swing, F3(1, 0, 0)), char: char)
        let wound = rigs[i].phase * 1.4
        for name in ["drum", "wheelL", "wheelR"] { part(i, name, body, spin(wound, F3(1, 0, 0)), char: char) }
        part(i, "pawl", body, spin(0.12 * abs(sin(wound * 6)), F3(1, 0, 0)))
        let end = place(body, tip(angle) + F3(0, 0, 0))
        let world = place(body, pouch)
        let side = F3(body.columns.0.x, 0, body.columns.0.z)
        let away = q >= 0 && progress < 0.6
        rope(i, "slingL", end, world - side * 0.17, sag: m.state == .firing ? 0 : 0.18)
        rope(i, "slingR", end, away ? end + (world - end) * 0.97 + side * 0.45 : world + side * 0.17, sag: m.state == .firing ? 0 : 0.18)
        let k = rigs[i].scale
        set(i, rigs[i]["pouch"], shift(world) * spin(Float(m.heading), up) * grow(k))
        let shown = m.state == .firing || m.loaded ? 1 : ease(0.75, 1, Float(m.loading / max(0.01, m.kind == .coveredRam ? 1 : loadTime[m.kind.rawValue])))
        set(i, rigs[i]["stone"], shown > 0.01 ? shift(world + up * 0.1 * k) * grow(shown * k) : nowhere)
        if roped {
            let hook = axle + F3(0, cos(angle), -sin(angle)) * 3.7
            rope(i, "haul", place(body, F3(0, 1.4, -3.45)), place(body, hook), sag: progress < 0.05 ? 0.3 : 0.02)
        } else { hide(i, "haul") }
    }

    private func poseRam(_ i: Int, _ m: Machine, _ base: Mat, _ since: Float, _ delay: Float, _ char: Float) {
        let length: Float = 1.18
        let back: Float = 0.56, front: Float = 0.54
        var angle = -back * Float(m.tension)
        var shake: Float = 0
        if m.state == .firing {
            let u = max(0, min(1, since / delay))
            angle = -back * cos(u * .pi * 0.5) + front * sin(u * .pi * 0.5) * u
        } else if since > delay && since < delay + 6 {
            let q = since - delay
            angle += front * exp(-2.6 * q) * cos(5 * q)
            shake = 0.05 * exp(-6 * q) * sin(38 * q)
        }
        let jolt = Float(sin(m.travel * 5) * 0.012)
        let body = base * shift(F3(0, m.state == .rolling ? jolt : 0, -abs(shake)))
        for bone in rigs[i].frame { set(i, bone, body * shift(forges[i].bones[bone].origin), char: char) }
        for n in 0..<4 {
            let hang = place(body, F3(n % 2 == 0 ? -0.92 : 0.92, 1.58, n < 2 ? 3.05 : -3.05)), w = wind(hang)
            let sway = simd_quatf(angle: min(0.5, 0.035 * simd_length(w)) + 0.05 * sin(Float(beats) * 0.05 + Float(n)), axis: simd_normalize(simd_cross(up, w + F3(0.01, 0, 0))))
            let pot = shift(hang) * Mat(sway) * spin(Float(m.heading), up) * grow(rigs[i].scale)
            set(i, rigs[i]["pot\(n)"], pot)
            if m.built >= 1 {
                let mouth = place(pot, F3(0, -0.52, 0))
                for k in 0..<3 { flame(mouth + F3(sin(Float(k) * 2.1), 0, cos(Float(k) * 2.1)) * 0.09, 0.62, n * 5 + k, Double(beats) / 60, 0.9) }
                let beat = Float(beats) / 60 + Float(n) * 2.3
                lamps.append(F4(mouth + up * 0.22, 1.5 * (0.86 + 0.09 * sin(beat * 11) + 0.05 * sin(beat * 23.7))))
                fume(mouth + up * 0.7, 0.3, n * 3, Double(beats) / 60, 0.5)
            }
        }
        for name in ["roll0", "roll1", "roll2"] { part(i, name, body, spin(Float(m.travel) / 0.5, F3(1, 0, 0))) }
        let offset = F3(0, length * (1 - cos(angle)), length * sin(angle))
        part(i, "log", body, shift(offset), F4(0, shake * 0.5, 0, 0), char: char)
        for (n, z) in [Float(-1.65), 1.65].enumerated() {
            for (k, x) in [Float(-1), 1].enumerated() {
                rope(i, "sling\(n)\(k)", place(body, F3(x * 0.12, 2.30, z)), place(body, F3(x * 0.27, 1.12, z) + offset))
            }
        }
    }

    private func poseTorsion(_ i: Int, _ m: Machine, _ foot: F3, _ since: Float, _ delay: Float, _ char: Float) {
        let many = m.kind == .springald
        let wide: Float = many ? 0.8 : 0.42, long: Float = many ? 0.9 : 0.95, half: Float = many ? 1.72 : 1.42
        let heading = spin(Float(m.heading), up)
        let scale = grow(rigs[i].scale)
        let turned = shift(foot) * heading * rigs[i].tilt * scale
        let ground = many ? turned : shift(foot) * spin(Float(m.home), up) * scale
        let q = since - delay
        var draw = Float(m.tension)
        var kickback: Float = 0
        if q >= 0 && q < 3 {
            draw += exp(-7 * q) * 0.22 * cos(34 * q) - exp(-7 * q) * 0.1
            kickback = 0.085 * exp(-5 * q) * cos(20 * q)
        }
        let quiver = m.state == .winding ? 0.0015 * sin(Float(m.tension) * 900) : 0
        for bone in rigs[i].frame { set(i, bone, ground * shift(forges[i].bones[bone].origin), char: char) }
        let cradle = turned * shift(F3(0, 1.48, 0)) * spin(-Float(m.elevation) - kickback * 0.4, F3(1, 0, 0)) * shift(F3(0, quiver, -kickback))
        let bed = cradle * shift(F3(0, -1.48, 0))
        for name in ["stock", "winchframe"] { part(i, name, bed, char: char) }
        part(i, many ? "mantlet" : "yoke", turned, char: char)
        let theta = 0.436 - 1.27 * draw
        var tips: [F3] = []
        for (n, s) in [Float(-1), 1].enumerated() {
            let pivot = F3(s * wide, 0, 0)
            let dir = F3(s * cos(theta), 0, sin(theta))
            tips.append(pivot + dir * long)
            part(i, "skein\(n)", bed, matrix_identity_float4x4, F4(0, 0, 0, s * (2.4 + 1.27 * draw)))
            part(i, "arm\(n)", bed, spin(-s * theta, up), F4(0, 0, -0.10 * draw, 0), char: char)
        }
        let nock = tips[1].z - sqrt(max(0.01, half * half - tips[1].x * tips[1].x))
        let catch0 = F3(0, 0.06, nock)
        let grip: Float = many ? 0.46 : 0.03
        for n in 0..<2 { rope(i, "string\(n)", place(cradle, tips[n]), place(cradle, catch0 + F3(n == 0 ? -grip : grip, 0, 0))) }
        part(i, "claw", bed, shift(F3(0, 0, nock)))
        let wound = rigs[i].phase * 2.6
        part(i, "winch", bed, spin(-wound, F3(1, 0, 0)))
        rope(i, "haul", place(cradle, F3(0, 0.06, many ? -2.35 : -2.05)), place(cradle, F3(0, 0.05, nock - 0.08)), sag: m.state == .winding || m.tension > 0.5 ? 0 : 0.08)
        let shown = m.loaded ? 1 : ease(0.6, 1, Float(m.loading / max(0.01, m.kind == .coveredRam ? 1 : loadTime[m.kind.rawValue])))
        if shown > 0.01 { part(i, "bolts", bed, shift(F3(0, 0, nock)) * grow(shown)) } else { hide(i, "bolts") }
    }

    private func poseCrane(_ i: Int, _ m: Machine, _ foot: F3, _ since: Float, _ char: Float) {
        let ground = shift(foot) * spin(Float(m.home), up)
        let bounce = since > 0.1 && since < 4 ? exp(-1.8 * (since - 0.1)) * sin(9 * (since - 0.1)) : 0
        for bone in rigs[i].frame { set(i, bone, ground * shift(forges[i].bones[bone].origin), char: char) }
        let mast = shift(foot) * spin(Float(m.heading), up)
        part(i, "mast", mast, char: char)
        let luff = Float(m.elevation) + 0.035 * bounce
        let jib = mast * shift(F3(0, Float(Machines.mast), 0)) * spin(-luff, F3(1, 0, 0))
        let laden: Float = m.loaded && m.state != .firing ? 1 : 0
        set(i, rigs[i]["jib"], jib, F4(0, -0.16 * laden + 0.2 * bounce, 0, 0), char: char)
        let tip = place(jib, F3(0, -0.12 * laden, 6))
        let masthead = place(mast, F3(0, 3.7, -0.3))
        rope(i, "stay0", masthead, place(jib, F3(-0.1, 0.1, 5.5)))
        rope(i, "stay1", masthead, place(jib, F3(0.1, 0.1, 5.5)))
        rope(i, "back", masthead, place(mast, F3(0, 0.5, -1.25)))
        let drop = Float(Machines.hang) + (1 - Float(m.tension)) * 1.5
        let sway = F3(0.05 * sin(Float(m.heading) * 9 + since), 0, 0.08 * bounce)
        let hook = tip - up * (drop - 0.34) + sway
        rope(i, "hoist", tip, hook)
        rope(i, "fall", place(jib, F3(0, 0.12, 5.9)), place(mast, F3(0, 2.6, 0.15)), sag: 0.03)
        set(i, rigs[i]["tongs"], shift(hook) * spin(Float(m.heading), up))
        let shown = m.loaded ? 1 : ease(0.7, 1, Float(m.loading / max(0.01, m.kind == .coveredRam ? 1 : loadTime[m.kind.rawValue])))
        set(i, rigs[i]["stone"], shown > 0.01 ? shift(hook - up * 0.44) * grow(shown * 1.3) : nowhere)
        let wound = rigs[i].phase * 0.9
        part(i, "wheel", ground, spin(wound, F3(1, 0, 0)), char: char)
    }

    private func poseCrew(_ i: Int, _ m: Machine, _ base: Mat, _ foot: F3, _ effort: Bool, _ since: Float, _ time: Double, _ dt: Float) {
        let t = Float(time)
        let home = shift(foot) * spin(Float(m.home), up)
        let labourBeat: Float = m.state == .burning ? 5 : 2.6
        for n in rigs[i].crew.indices {
            let who = rigs[i].crew[n]
            if m.kind == .powderCharge && m.state == .wrecked {
                for part in [who.body, who.legL, who.legR, who.armL, who.armR] { set(i, part, nowhere) }
                continue
            }
            var post = rigs[i].stations[n]
            let own = t * (1.1 + 0.07 * Float(n)) + Float(n) * 2.1
            let alive = n < m.crew
            let fixed = m.kind == .dropCrane
            if m.state == .wrecked || !alive { post.place.y = 0 }
            if m.state == .wrecked { post.place += simd_normalize(F3(post.place.x, 0, post.place.z) + F3(0.01, 0, 0)) * 0.7 }
            if m.kind == .trebuchet && post.task == .load && m.state != .loading && m.state != .wrecked && alive { post.place.x = post.place.x < 0 ? -1.95 : 1.95 }
            let flee = m.kind == .powderCharge && m.state == .firing ? min(1, since / 7) : 0
            if flee > 0 { post.place = post.place + F3(0.5 * post.place.x, 0, -13) * flee; post.yaw = .pi }
            var at = place(fixed ? home : base, post.place)
            if m.post != nil {
                let out = F3(sin(Float(m.home)), 0, cos(Float(m.home))), side = F3(out.z, 0, -out.x), own = at - foot
                at = foot + up * own.y + out * max(-1.5, min(1.15, simd_dot(own, out))) + side * max(-3.1, min(3.1, simd_dot(own, side)))
            } else if post.place.y < 0.1 {
                at.y = ground(at.x, at.z)
            }
            let facing = post.yaw + (fixed ? Float(m.home) : Float(m.heading))
            var lean: Float = 0.03 * sin(own), stride: Float = 0, arms = SIMD2<Float>(0.12 + 0.05 * sin(own), 0.12 - 0.05 * sin(own))
            let straining = m.state == .rolling && m.strain < 1
            if !alive {
                lean = 0
                arms = SIMD2(-0.6, 0.9)
            } else if flee > 0 && flee < 1 {
                stride = 0.8 * sin(since * 11 + Float(n))
                lean = 0.3
                arms = SIMD2(0.7 * sin(since * 11), -0.7 * sin(since * 11))
            } else if m.kind == .powderCharge && (m.state == .rolling || m.state == .ready) {
                stride = m.state == .rolling ? 0.45 * sin(Float(m.travel) * 3.4 + Float(n)) : 0
                lean = 0.12
                arms = SIMD2(-0.35, -0.35)
            } else if m.state == .rolling && m.kind == .coveredRam {
                stride = 0.5 * sin(Float(m.travel) * 3.4 + Float(n))
                lean = straining ? 0.3 + 0.22 * Float(m.strain) + 0.03 * sin(t * 7 + Float(n) * 1.7) : 0.28
                if straining { stride = n % 2 == 0 ? 0.45 : -0.45 }
                arms = SIMD2(-1.25, -1.2)
            } else if m.state == .rolling {
                stride = straining ? (n % 2 == 0 ? 0.45 : -0.45) : 0.5 * sin(Float(m.travel) * 3.4 + Float(n) * 1.9)
                lean = 0.3 + (straining ? 0.24 * Float(m.strain) : 0)
                arms = SIMD2(-1.2, -1.1)
            } else if m.state != .wrecked && m.state != .abandoned {
                switch post.task {
                case .tread where effort:
                    stride = 0.55 * sin(rigs[i].phase * 6 + Float(n) * 1.6)
                    lean = 0.14
                    arms = SIMD2(-1.2, -1.2)
                case .crank where effort:
                    let g = rigs[i].phase * 2.6 + (n % 2 == 0 ? 0 : .pi)
                    lean = 0.28 + 0.16 * sin(g)
                    arms = SIMD2(-1.1 + 0.35 * cos(g), -1.1 + 0.35 * cos(g + 0.5))
                case .haul where effort || m.state == .firing:
                    let pull = m.state == .firing ? since * 2.5 : rigs[i].phase * 2
                    lean = -0.18 + 0.2 * sin(pull)
                    arms = SIMD2(-1.35, -1.1)
                    stride = 0.25
                case .push where m.state == .winding || m.state == .firing:
                    let swing = m.state == .firing ? since / 0.62 : -Float(m.tension)
                    lean = 0.12 + 0.24 * swing
                    arms = SIMD2(-1.2 - 0.2 * swing, -1.1 - 0.2 * swing)
                    stride = 0.22
                case .load where m.state == .loading:
                    lean = 0.35 + 0.3 * sin(t * 2.2 + Float(n))
                    arms = SIMD2(-1.0, -0.9)
                case .stand where m.state == .ready || m.state == .firing:
                    arms = SIMD2(0.1, m.state == .firing && since < 1 ? -2.6 : -0.5)
                case .grease where m.state != .firing:
                    lean = 0.06 + 0.04 * sin(own * 0.7)
                    arms = SIMD2(-2.05 + 0.24 * sin(own * 2.3), -0.7 + 0.1 * sin(own * 0.9))
                default: break
                }
                if m.state == .burning || m.state == .jammed || m.state == .assembling || m.state == .repairing {
                    lean = 0.25 + 0.2 * sin(t * labourBeat + Float(n))
                    arms = SIMD2(-1.2 + 0.5 * sin(t * labourBeat + Float(n)), -1.3 + 0.5 * sin(t * labourBeat + Float(n)))
                }
            }
            let height = (m.kind == .powderCharge ? 0.94 : 0.97) + 0.018 * Float(n % 4)
            var w = rigs[i].walkers[n]
            var gap = at - w.at
            let climb = gap.y
            gap.y = 0
            let far = simd_length(gap)
            if !w.known || far > 40 { w = Walker(at: at, yaw: facing, lean: lean, stride: stride, arms: arms, busy: 1, down: alive ? 0 : 1, known: true) }
            else if dt > 0 {
                let carried = abs(Float(m.drive)) + abs(Float(m.swing)) * simd_length(F3(at.x - foot.x, 0, at.z - foot.z))
                let top = (flee > 0 ? 4 : 1.35) + carried
                if alive && w.down < 0.05 {
                    let want = min(top, sqrt(2 * 1.6 * far))
                    w.pace += max(-2.6 * dt, min(1.6 * dt, want - w.pace))
                    w.pace = max(w.pace, min(carried, far / dt))
                    let step = min(far, w.pace * dt)
                    if far > 0.0001 { w.at += gap / far * step }
                    w.at.y += max(-1.4 * dt, min(1.4 * dt, climb))
                    if m.post == nil && post.place.y < 0.1 { w.at.y = ground(w.at.x, w.at.z) }
                } else {
                    w.pace = 0
                }
                let away = alive && far > 0.3 && w.pace > 0.25 && flee == 0
                w.busy = max(0, min(1, w.busy + (away ? -dt : dt) * 3.2))
                w.gait += w.pace * dt * 3.4
                if w.busy < 1 {
                    let k = w.busy, reach = min(1, w.pace / 0.8)
                    lean = lean * k + (0.07 + 0.08 * reach) * (1 - k)
                    stride = stride * k + 0.62 * reach * sin(w.gait) * (1 - k)
                    arms = arms * k + SIMD2(-0.45, 0.45) * reach * sin(w.gait) * (1 - k)
                }
                let aim = away ? atan2(gap.x, gap.z) : facing
                let off = (aim - w.yaw).remainder(dividingBy: 2 * .pi)
                w.yaw += max(-3.1 * dt, min(3.1 * dt, off * min(1, 7 * dt)))
                w.lean += max(-1.9 * dt, min(1.9 * dt, lean - w.lean))
                w.stride += max(-8 * dt, min(8 * dt, stride - w.stride))
                w.arms.x += max(-7 * dt, min(7 * dt, arms.x - w.arms.x))
                w.arms.y += max(-7 * dt, min(7 * dt, arms.y - w.arms.y))
                w.down = max(0, min(1, w.down + (alive ? -dt / 2.2 : dt / 0.75)))
            }
            rigs[i].walkers[n] = w
            lean = w.lean
            stride = w.stride
            arms = w.arms
            var frame = shift(w.at) * spin(w.yaw, up)
            if w.down > 0 {
                let fall = w.down * w.down
                let turned = spin(Float(n % 3 - 1) * 0.7 * fall, up), drop = shift(F3(0, 0.07 * fall, 0))
                frame = frame * turned * drop * spin(-1.5 * fall, F3(1, 0, 0))
            }
            let whole = frame * grow(height)
            let trunk = whole * shift(F3(0, 0.86, 0)) * spin(lean, F3(1, 0, 0)) * shift(F3(0, -0.86, 0))
            set(i, who.body, trunk)
            set(i, who.legL, whole * shift(F3(-0.1, 0.86, 0)) * spin(stride, F3(1, 0, 0)))
            set(i, who.legR, whole * shift(F3(0.1, 0.86, 0)) * spin(-stride, F3(1, 0, 0)))
            set(i, who.armL, trunk * shift(F3(-0.24, 1.36, 0)) * spin(arms.x, F3(1, 0, 0)))
            set(i, who.armR, trunk * shift(F3(0.24, 1.36, 0)) * spin(arms.y, F3(1, 0, 0)))
        }
    }

    private func shatter(_ i: Int, _ m: Machine, _ foot: F3, _ char: Float) {
        let blown = m.kind == .powderCharge && m.ammo == 0
        let middle = foot + up * Float(m.kind.spec.center) * 0.7
        var list: [Debris] = []
        for bone in rigs[i].bones {
            let k = offsets[i] + bone
            let rest = matrix[k]
            guard rest.columns.3.y > -20 else { continue }
            let b = forges[i].bones[bone]
            let center = place(rest, (b.low + b.high) / 2)
            let corners = b.hull.map { place(rest, $0) - center }
            var out = center - middle
            out.y = 0
            let gap = max(0.4, simd_length(out))
            let blast = F3(dice.span(-1, 1), dice.span(0.2, 2.6), dice.span(-1, 1))
            var velocity = out / gap * dice.span(0.4, 2.1) + blast * (b.soft ? 0.4 : 1)
            if blown { velocity = velocity * 3 + up * dice.span(6, 13) }
            let wide = corners.map { simd_length_squared($0) }.max() ?? 1
            var extra = info[k]
            if b.soft { extra.z += 0.35 }
            extra.x = max(extra.x - (extra.x >= 1 ? 1 : 0), char)
            list.append(Debris(bone: bone, rest: rest, info: extra, center: center, position: center, velocity: velocity,
                               spin: F3(dice.span(-1, 1), dice.span(-0.6, 0.6), dice.span(-1, 1)) * (1.9 / max(0.6, sqrt(wide))), corners: corners, inertia: max(0.03, wide / 3)))
        }
        rigs[i].debris = list
    }

    private func tumble(_ i: Int, _ m: Machine, _ foot: F3, _ steps: Int) {
        guard steps > 0, rigs[i].debris.contains(where: { $0.still < 0.6 }) else { return }
        let h: Float = 1.0 / 90
        let out = F3(sin(Float(m.home)), 0, cos(Float(m.home))), side = F3(out.z, 0, -out.x)
        for n in rigs[i].debris.indices where rigs[i].debris[n].still < 0.6 {
            var d = rigs[i].debris[n]
            for _ in 0..<min(steps, 180) {
                d.velocity.y -= 9.81 * h
                d.position += d.velocity * h
                let rate = simd_length(d.spin)
                if rate > 0.0001 { d.turn = simd_normalize(simd_quatf(angle: rate * h, axis: d.spin / rate) * d.turn) }
                let own = d.position - foot
                let raised = m.post != nil && abs(simd_dot(own, side)) < 3.6 && abs(simd_dot(own, out) + 0.2) < 1.95 && own.y > -0.7
                let floor = raised ? foot.y : ground(d.position.x, d.position.z)
                var deep: Float = 0
                var touched = false
                for c in d.corners {
                    let r = d.turn.act(c)
                    let low = floor + 0.02 - (d.position.y + r.y)
                    guard low > 0 else { continue }
                    touched = true
                    deep = max(deep, low)
                    let v = d.velocity + simd_cross(d.spin, r)
                    guard v.y < 0 else { continue }
                    let lever = simd_cross(r, up)
                    let push = -v.y * (v.y < -1.2 ? 1.22 : 1) / (1 + simd_length_squared(lever) / d.inertia)
                    var kick = up * push
                    let slide = F3(v.x, 0, v.z)
                    let speed = simd_length(slide)
                    if speed > 0.001 {
                        let across = simd_cross(r, slide / speed)
                        kick -= slide / speed * min(0.6 * push, speed / (1 + simd_length_squared(across) / d.inertia))
                    }
                    d.velocity += kick
                    d.spin += simd_cross(r, kick) / d.inertia
                }
                if touched {
                    d.position.y += deep * 0.5
                    d.spin *= 0.985
                    d.velocity *= 0.995
                    d.still = simd_length(d.velocity) < 0.22 && simd_length(d.spin) < 0.3 ? d.still + h : 0
                }
                if d.still >= 0.6 { break }
            }
            rigs[i].debris[n] = d
        }
    }

    private func fly(_ m: MachineFrame, _ time: Double) {
        for b in bolts + rocks { matrix[offsets[missile] + b] = nowhere }
        var nextBolt = 0, nextRock = 0
        var seen: Set<Int> = []
        for s in m.shots.reversed() {
            let heavy = s.mass > 20
            let p = F3(Float(s.position.x), Float(s.position.y), Float(s.position.z))
            let v = F3(Float(s.velocity.x), Float(s.velocity.y), Float(s.velocity.z))
            let speed = simd_length(v)
            let dir = speed > 0.01 ? v / speed : F3(0, -1, 0)
            if heavy {
                guard nextRock < rocks.count else { continue }
                let age = Float((s.landed ?? m.time) - s.born)
                matrix[offsets[missile] + rocks[nextRock]] = shift(F3(p.x, max(ground(p.x, p.z) + 0.2, p.y), p.z)) * spin(age * 5, simd_normalize(F3(1, 0.4, 0.2))) * grow(s.kind == .trebuchet ? 1.35 : 1.3)
                nextRock += 1
            } else {
                guard nextBolt < bolts.count else { continue }
                let turn = simd_quatf(from: up, to: dir.y < -0.999 ? F3(0.01, -1, 0) : dir)
                matrix[offsets[missile] + bolts[nextBolt]] = shift(p - dir * (s.landed == nil ? 0 : 0.35)) * Mat(turn) * grow(s.kind == .springald ? 1.12 : 1.35)
                nextBolt += 1
            }
            if s.landed != nil {
                if heavy && trails[s.id] != nil {
                    kick(p, 26, 1.7, time)
                    trails[s.id] = nil
                }
                continue
            }
            seen.insert(s.id)
            var trail = trails[s.id] ?? []
            if trail.last.map({ simd_distance($0, p) > (heavy ? 0.5 : 0.8) }) ?? true { trail.append(p) }
            if trail.count > MachineView.trailLength { trail.removeFirst(trail.count - MachineView.trailLength) }
            trails[s.id] = trail
            for k in 0..<max(0, trail.count - 1) where sprites.count < MachineView.spriteLimit - 80 {
                let t = Float(k + 1) / Float(trail.count)
                let gap = trail[k + 1] - trail[k]
                let alpha = (heavy ? 0.30 : 0.34) * t * t
                sprites.append(Sprite(center: (trail[k] + trail[k + 1]) / 2, axis: gap * 1.03, tint: heavy ? F4(0.42, 0.45, 0.5, alpha) : F4(0.62, 0.7, 0.8, alpha), size: heavy ? 0.24 * (0.5 + 0.5 * t) : 0.035 + 0.02 * t, seed: 0.3))
            }
        }
        if trails.count > seen.count { trails = trails.filter { seen.contains($0.key) } }
    }

    private func kick(_ at: F3, _ count: Int, _ size: Float, _ time: Double) {
        for _ in 0..<count {
            let g = dice.span(0, 6.28), out = dice.span(0.5, 1.6)
            puffs.append(Puff(origin: at + F3(cos(g), 0, sin(g)) * dice.span(0, 1.2), velocity: F3(cos(g) * out, dice.span(0.2, 1.4), sin(g) * out), born: time + Double(dice.span(0, 0.25)),
                              life: dice.span(1.2, 2.8), size: size * dice.span(0.6, 1.2), tone: F3(0.13, 0.13, 0.135) * dice.span(0.7, 1.2), alpha: 0.42, glow: false))
        }
    }

    private func burst(_ at: F3, _ time: Double) {
        kick(at + up * 0.4, 44, 3.4, time)
        for _ in 0..<26 {
            let g = dice.span(0, 6.28), lift = dice.span(0.1, 1), out = dice.span(4, 13)
            puffs.append(Puff(origin: at + up * 1.5, velocity: F3(cos(g) * out * (1 - 0.6 * lift), out * (0.2 + 0.8 * lift), sin(g) * out * (1 - 0.6 * lift)), born: time, life: dice.span(0.25, 0.8), size: dice.span(1.2, 2.8),
                              tone: F3(1.5, 0.56, 0.13) * dice.span(0.4, 1.0), alpha: 0.6, glow: true))
        }
        for _ in 0..<60 {
            let g = dice.span(0, 6.28), out = dice.span(1, 8)
            puffs.append(Puff(origin: at + up * dice.span(2, 4), velocity: F3(cos(g) * out, dice.span(2, 15), sin(g) * out), born: time + Double(dice.span(0.12, 0.8)), life: dice.span(4, 12), size: dice.span(2, 4.6),
                              tone: F3(0.074, 0.075, 0.080) * dice.span(0.45, 1.3), alpha: 0.8, glow: false))
        }
    }

    private func harness(_ i: Int, _ m: MachineFrame) {
        let ram = m.all[i], k = rigs[i].scale
        let points = m.hitches[i]
        let base = shift(anchors[i]) * spin(Float(ram.heading), up) * grow(k)
        for n in 0..<2 {
            guard ram.state != .wrecked, ram.built >= 1, n < points.count else {
                if ram.state != .wrecked { hide(i, "chain\(n)"); hide(i, "yoke\(n)") }
                continue
            }
            let p = points[n], held = (m.trolls[i] ?? 0) > Double(n) + 0.4
            if p.role == .push { hide(i, "chain\(n)"); hide(i, "yoke\(n)"); continue }
            let given = grips[i] ?? []
            let hand = held && n < given.count ? given[n] : F3(Float(p.x), Float(p.y) + (held ? 2.5 : 0.12), Float(p.z))
            set(i, rigs[i]["yoke\(n)"], shift(hand) * spin(Float(p.heading), up) * grow(k))
            let s: Float = n == 0 ? -1 : 1
            let root = p.role == .pull ? place(base, F3(s * 0.7, 0.62, 2.7)) : place(matrix[offsets[i] + rigs[i]["log"]], F3(s * 0.15, 0, -2.6))
            rope(i, "chain\(n)", root, hand, sag: ram.state == .rolling || ram.state == .firing ? 0.12 : 0.45)
        }
    }

    private func poseCharge(_ i: Int, _ m: Machine, _ base: Mat, _ since: Float, _ time: Double) {
        let set0 = m.state == .loading || m.state == .firing || m.loaded
        let lift: Float = set0 ? 0 : 0.34 + 0.012 * sin(Float(m.travel) * 14)
        for bone in rigs[i].frame { set(i, bone, base * shift(F3(0, lift, 0)) * shift(forges[i].bones[bone].origin)) }
        guard m.state == .firing else { return }
        let left = max(0, 1 - since / 18), tip = place(base, F3(0.05 + 0.9 * left, 0.1 + 0.5 * (1 - left), -0.4 - 1.6 * left))
        for n in 0..<5 {
            let t = (Float(time) * 5 + Float(n) * 0.2).truncatingRemainder(dividingBy: 1)
            sprites.append(Sprite(center: tip + F3(sin(Float(n) * 2.3 + Float(time) * 9) * 0.12 * t, 0.16 * t, cos(Float(n) * 1.9) * 0.12 * t), axis: .zero, tint: F4(3.4, 1.7, 0.6, 1 - t), size: 0.05 * (1.3 - t), seed: 1.2))
        }
        fume(tip, 0.16, Int(time * 2) % 5, time, 0.5)
    }

    private func smoke(_ time: Double) {
        puffs.removeAll { time - $0.born > Double($0.life) }
        for (n, p) in puffs.enumerated() where time >= p.born && sprites.count < MachineView.spriteLimit {
            let age = Float(time - p.born), t = age / p.life
            let at = p.origin + p.velocity * (1 - exp(-1.6 * age)) / 1.6 + (wind(p.origin + up * 2) * 0.35 + up * (p.glow ? 1.2 : 0.12)) * age
            let size = p.size * (0.4 + 0.9 * sqrt(t)), floor = ground(at.x, at.z) + size * 0.7
            let seat = F3(at.x, max(at.y, floor), at.z)
            sprites.append(Sprite(center: seat, axis: .zero, tint: F4(p.tone, p.alpha * (1 - t) * min(1, age * 8)), size: size, seed: Float(n % 9) * 0.1 + (p.glow ? 1 : 0)))
        }
    }
}

private extension MachineView {
    static func wheel(_ f: Forge, _ center: F3, _ radius: Float, _ width: Float) {
        f.dress(.wood, Hue.oak * 1.1)
        f.rim(center, F3(1, 0, 0), radius * 0.74, radius * 0.95, width, 18)
        f.dress(.iron, Hue.iron)
        f.rim(center, F3(1, 0, 0), radius * 0.94, radius, width * 1.12, 18)
        f.rod(center - F3(width * 0.9, 0, 0), center + F3(width * 0.9, 0, 0), radius * 0.2, nil, 8)
        f.dress(.wood, Hue.ash)
        for i in 0..<8 {
            let g = Float(i) * .pi / 4, d = F3(0, cos(g), sin(g))
            f.beam(center + d * radius * 0.14, center + d * radius * 0.78, width * 0.55, radius * 0.13, F3(1, 0, 0))
        }
    }

    static func treadwheel(_ f: Forge, _ center: F3, _ radius: Float, _ width: Float) {
        let x = F3(1, 0, 0)
        for s: Float in [-1, 1] {
            let c = center + x * s * width / 2
            f.dress(.wood, Hue.oak * 1.15)
            f.rim(c, x, radius * 0.9, radius * 1.03, 0.09, 24)
            f.dress(.wood, Hue.ash)
            for i in 0..<4 {
                let g = Float(i) * .pi / 4 + 0.2, d = F3(0, cos(g), sin(g))
                f.beam(c - d * radius * 0.93, c + d * radius * 0.93, 0.07, 0.09, x)
            }
            f.dress(.iron, Hue.iron)
            f.rim(c, x, 0.02, 0.17, 0.13, 10)
        }
        f.dress(.wood, Hue.ash * 0.8)
        for i in 0..<24 {
            let g = Float(i) / 24 * 2 * .pi, d = F3(0, cos(g), sin(g))
            f.beam(center + d * radius * 0.955 - x * width / 2, center + d * radius * 0.955 + x * width / 2, radius * 0.21, 0.04, d)
        }
    }

    static func ratchet(_ f: Forge, _ center: F3, _ radius: Float) {
        f.dress(.iron, Hue.iron * 1.1)
        f.rim(center, F3(1, 0, 0), 0.04, radius * 0.82, 0.06, 14)
        for i in 0..<14 {
            let g = Float(i) / 14 * 2 * .pi, h = g + 0.42
            let a = center + F3(0, cos(g), sin(g)) * radius * 0.8, b = center + F3(0, cos(g), sin(g)) * radius * 1.06, c = center + F3(0, cos(h), sin(h)) * radius * 0.8
            for s: Float in [-1, 1] { f.flat([a + F3(s * 0.03, 0, 0), b + F3(s * 0.03, 0, 0), c + F3(s * 0.03, 0, 0)], F3(s, 0, 0)) }
            f.flat([b - F3(0.03, 0, 0), b + F3(0.03, 0, 0), c + F3(0.03, 0, 0), c - F3(0.03, 0, 0)], F3(0, cos(g), sin(g)))
            f.flat([a - F3(0.03, 0, 0), a + F3(0.03, 0, 0), b + F3(0.03, 0, 0), b - F3(0.03, 0, 0)], F3(0, sin(g), -cos(g)))
        }
    }

    static func lash(_ f: Forge, _ center: F3, _ axis: F3, _ radius: Float, _ turns: Int = 4) {
        f.dress(.rope, Hue.rope)
        let d = simd_normalize(axis)
        for i in 0..<turns { f.hoop(center + d * (Float(i) - Float(turns - 1) / 2) * 0.062, d, radius, 0.034, 14) }
    }

    static func trebuchet(_ f: Forge) -> Rig {
        var rig = Rig(kind: .trebuchet)
        let top = Float(Machines.axle)
        for s: Float in [-1, 1] {
            rig.frame.append(f.bone(F3(s * 1.2, 0.2, 0)))
            f.dress(.wood, Hue.oak)
            f.beam(F3(s * 1.2, 0.2, -4.7), F3(s * 1.2, 0.2, 3.5), 0.34, 0.36)
            f.dress(.iron, Hue.iron)
            for z: Float in [-4.5, -2.6, 2.6, 3.3] { f.beam(F3(s * 1.2, 0.2, z - 0.05), F3(s * 1.2, 0.2, z + 0.05), 0.4, 0.42) }
            for z: Float in [-2.7, 2.7] {
                rig.frame.append(f.bone(F3(s * 1.18, 2.6, z / 2)))
                f.dress(.wood, Hue.oak)
                f.beam(F3(s * 1.2, 0.3, z), F3(s * 1.04, top + 0.3, z * 0.05), 0.27, 0.32, F3(1, 0, 0), taper: 0.85)
                f.dress(.iron, Hue.iron)
                f.beam(F3(s * 1.2, 0.36, z * 0.985), F3(s * 1.185, 0.85, z * 0.89), 0.33, 0.38, F3(1, 0, 0))
            }
            rig.frame.append(f.bone(F3(s * 1.1, 2.6, 0)))
            f.dress(.wood, Hue.ash)
            f.beam(F3(s * 1.15, 1.7, -2.0), F3(s * 1.15, 1.7, 2.0), 0.16, 0.2)
            f.beam(F3(s * 1.1, 3.4, -1.05), F3(s * 1.1, 3.4, 1.05), 0.15, 0.18)
            for z: Float in [-1, 1] {
                lash(f, F3(s * 1.15, 1.7, z * 1.98), F3(0, 1, z * -0.55), 0.24)
                lash(f, F3(s * 1.1, 3.4, z * 1.06), F3(0, 1, z * -0.55), 0.21)
            }
            rig.frame.append(f.bone(F3(s * 1.8, 2, 0)))
            f.dress(.wood, Hue.oak * 1.1)
            f.beam(F3(s * 2.3, 0.2, 0), F3(s * 1.2, 4.3, 0), 0.2, 0.22, F3(0, 0, 1))
            f.beam(F3(s * 1.0, 0.24, 0), F3(s * 2.5, 0.2, 0), 0.24, 0.24)
            rig.frame.append(f.bone(F3(s * 1.1, top, 0)))
            f.dress(.iron, Hue.iron)
            f.beam(F3(s * 1.04, top - 0.34, 0), F3(s * 1.04, top + 0.34, 0), 0.36, 0.42, F3(0, 0, 1))
            f.dress(.brass, Hue.brass)
            f.star(F3(s * 1.27, top, 0), F3(s, 0, 0), 0.46, depth: 0.12)
            f.dress(.iron, Hue.iron * 0.8)
            for z: Float in [-1, 1] {
                f.rod(F3(s * 1.04, top + 0.3, z * 0.1), F3(s * 1.04, top + 0.72, z * 0.32), 0.06, 0.035, 6)
                f.rod(F3(s * 1.04, top + 0.72, z * 0.32), F3(s * 1.04, top + 1.12, z * 0.2), 0.035, 0.004, 6)
            }
        }
        rig.frame.append(f.bone(F3(0, 0.3, 0)))
        f.dress(.wood, Hue.oak * 0.9)
        for z: Float in [-4.45, -2.4, 2.2, 3.25] { f.beam(F3(-1.55, 0.32, z), F3(1.55, 0.32, z), 0.28, 0.26) }
        rig.frame.append(f.bone(F3(0, 0.2, 0.2)))
        f.dress(.wood, Hue.ash * 0.85)
        for x: Float in [-0.36, 0.36] { f.beam(F3(x, 0.22, -2.2), F3(x, 0.22, 2.1), 0.1, 0.28) }
        for n in 0..<5 { f.beam(F3(-0.3 + Float(n) * 0.15, 0.1, -2.15), F3(-0.3 + Float(n) * 0.15, 0.1, 2.05), 0.14, 0.05) }

        rig.named["arm"] = f.bone(F3(0, top, 0))
        f.weigh = { $0.y > 0 ? $0.y * $0.y / 25 : 0 }
        f.dress(.wood, Hue.ash)
        f.beam(F3(0, top - 1.45, 0), F3(0, top + 1.8, 0), 0.38, 0.46, F3(1, 0, 0), pieces: 5)
        f.beam(F3(0, top + 1.5, 0.02), F3(0, top + 4.95, 0), 0.28, 0.34, F3(1, 0, 0), pieces: 10, taper: 0.55)
        f.dress(.iron, Hue.iron)
        for y: Float in [-1.25, -0.5, 0.5, 1.3] { f.beam(F3(0, top + y - 0.06, 0), F3(0, top + y + 0.06, 0), 0.44, 0.52, F3(1, 0, 0)) }
        f.rod(F3(0, top + 4.9, 0), F3(0, top + 5.12, 0.06), 0.045, 0.02, 6)
        f.weigh = { $0.y * abs($0.y) / 25 }
        for y: Float in [1.85, 2.5, 3.2, 3.7] { lash(f, F3(0, top + y, 0), up, 0.235 - y * 0.018, 5) }
        f.weigh = nil
        f.dress(.iron, Hue.iron * 1.2)
        f.rod(F3(-1.24, top, 0), F3(1.24, top, 0), 0.12, nil, 12)

        rig.named["weight"] = f.bone(.zero)
        f.dress(.iron, Hue.iron)
        f.rod(F3(-0.5, 0, 0), F3(0.5, 0, 0), 0.08, nil, 8)
        for x: Float in [-0.42, 0.42] {
            for z: Float in [-1, 1] { f.beam(F3(x, 0.04, 0), F3(x, -0.55, z * 0.42), 0.09, 0.07, F3(1, 0, 0)) }
        }
        f.dress(.wood, Hue.oak)
        for n in 0..<5 {
            let y = -0.66 - Float(n) * 0.27
            for s: Float in [-1, 1] {
                f.beam(F3(-0.72, y, s * 0.55), F3(0.72, y, s * 0.55), 0.09, 0.255)
                f.beam(F3(s * 0.68, y, -0.52), F3(s * 0.68, y, 0.52), 0.09, 0.255)
            }
        }
        f.beam(F3(-0.7, -1.9, 0), F3(0.7, -1.9, 0), 1.1, 0.1)
        f.dress(.iron, Hue.iron)
        for s: Float in [-1, 1] {
            for x: Float in [-0.55, 0.55] { f.beam(F3(x, -0.5, s * 0.6), F3(x, -1.96, s * 0.6), 0.12, 0.03, F3(0, 0, 1)) }
            f.beam(F3(-0.55, -1.8, s * 0.615), F3(0, -1.15, s * 0.615), 0.1, 0.03, F3(0, 0, 1))
            f.beam(F3(0, -1.15, s * 0.615), F3(0.55, -1.8, s * 0.615), 0.1, 0.03, F3(0, 0, 1))
            f.dress(.brass, Hue.brass)
            f.star(F3(0, -0.88, s * 0.61), F3(0, 0, s), 0.27)
            f.dress(.iron, Hue.iron)
        }
        f.dress(.stone, Hue.stone * 0.8)
        for n in 0..<8 { f.boulder(F3(Float(n % 4) * 0.36 - 0.54, -0.62 + f.random.span(-0.04, 0.05), n < 4 ? -0.24 : 0.24), 0.23) }

        let hub = F3(0, 1.4, -3.6)
        for s: Float in [-1, 1] {
            rig.frame.append(f.bone(hub + F3(s * 1.2, -0.6, 0)))
            f.dress(.wood, Hue.oak)
            for z: Float in [-0.55, 0.55] { f.beam(F3(s * 1.2, 0.3, hub.z + z), F3(s * 1.2, 1.55, hub.z + z * 0.25), 0.2, 0.2, F3(1, 0, 0)) }
            f.dress(.iron, Hue.iron)
            f.rim(F3(s * 1.2, 1.4, hub.z), F3(1, 0, 0), 0.12, 0.2, 0.24, 10)
        }
        rig.named["drum"] = f.bone(hub)
        f.dress(.wood, Hue.ash * 0.6)
        f.rod(hub - F3(1.45, 0, 0), hub + F3(1.45, 0, 0), 0.15, nil, 12)
        for n in 0..<9 { lash(f, hub + F3(Float(n - 4) * 0.075, 0, 0), F3(1, 0, 0), 0.17, 1) }
        ratchet(f, hub + F3(0.85, 0, 0), 0.34)
        rig.named["pawl"] = f.bone(hub + F3(0.85, 0.52, 0.42))
        f.dress(.iron, Hue.iron * 1.3)
        f.beam(hub + F3(0.85, 0.52, 0.42), hub + F3(0.85, 0.27, 0.12), 0.06, 0.07)
        for (name, s) in [("wheelL", Float(-1)), ("wheelR", 1)] {
            rig.named[name] = f.bone(hub + F3(s * 1.85, 0, 0))
            treadwheel(f, hub + F3(s * 1.85, 0, 0), 1.25, 0.72)
        }
        for (name, r) in [("slingL", Float(0.03)), ("slingR", 0.03), ("haul", 0.05)] {
            rig.named[name] = f.bone(.zero, soft: true)
            f.cord(r, 5)
        }
        rig.named["pouch"] = f.bone(.zero, soft: true)
        f.dress(.hide, Hue.hide * 1.2)
        f.lathe([SIMD2(0.02, -0.2), SIMD2(0.2, -0.17), SIMD2(0.3, -0.02), SIMD2(0.31, 0.03)], .zero, up, 10, squash: 0.8)
        rig.named["stone"] = f.bone(.zero)
        f.dress(.stone, Hue.stone)
        f.boulder(.zero, 0.27, fine: true)
        rig.stations = [Station(place: F3(-1.85, 0.27, -3.28), yaw: 0, task: .tread), Station(place: F3(1.85, 0.27, -3.28), yaw: 0, task: .tread),
                        Station(place: F3(-1.85, 0.27, -3.92), yaw: 0, task: .tread), Station(place: F3(1.85, 0.27, -3.92), yaw: 0, task: .tread),
                        Station(place: F3(0.78, 0, 1.5), yaw: -1.57, task: .load), Station(place: F3(-0.78, 0, 1.6), yaw: 1.57, task: .load),
                        Station(place: F3(2.75, 0, 1.8), yaw: 0.3, task: .stand), Station(place: F3(-1.85, 0, -1.5), yaw: 1.4, task: .haul),
                        Station(place: F3(-1.9, 0, 2.5), yaw: 2.4, task: .load), Station(place: F3(2.0, 0, -1.4), yaw: -1.3, task: .haul),
                        Station(place: F3(-2.55, 0, -3.5), yaw: 1.57, task: .grease), Station(place: F3(0.35, 0, -5.15), yaw: 0, task: .haul),
                        Station(place: F3(0.5, 0, 2.9), yaw: 3.0, task: .load), Station(place: F3(-2.6, 0, 0.8), yaw: 0.8, task: .stand)]
        return rig
    }

    static func ram(_ f: Forge) -> Rig {
        var rig = Rig(kind: .coveredRam)
        for s: Float in [-1, 1] {
            rig.frame.append(f.bone(F3(s * 1.05, 0.62, 0)))
            f.dress(.wood, Hue.oak)
            f.beam(F3(s * 1.05, 0.62, -2.65), F3(s * 1.05, 0.62, 2.65), 0.2, 0.26)
            f.beam(F3(s * 1.08, 1.62, -2.65), F3(s * 1.08, 1.62, 2.65), 0.15, 0.17)
            f.dress(.iron, Hue.iron)
            for z: Float in [-2.5, 0, 2.5] { f.beam(F3(s * 1.05, 0.62, z - 0.06), F3(s * 1.05, 0.62, z + 0.06), 0.25, 0.31) }
        }
        for z: Float in [-2.45, -0.82, 0.82, 2.45] {
            rig.frame.append(f.bone(F3(0, 1.8, z)))
            f.dress(.wood, Hue.oak)
            f.beam(F3(-1.05, 0.36, z), F3(1.05, 0.36, z), 0.17, 0.17)
            for s: Float in [-1, 1] { f.beam(F3(s * 0.98, 0.34, z), F3(s * 0.98, 0.66, z), 0.12, 0.12, F3(0, 0, 1)) }
            for s: Float in [-1, 1] {
                f.beam(F3(s * 1.05, 0.62, z), F3(s * 1.08, 1.70, z), 0.16, 0.16, F3(0, 0, 1))
                f.beam(F3(s * 1.4, 1.52, z), F3(0, 2.36, z), 0.13, 0.15, F3(0, 0, 1))
                f.dress(.wood, Hue.ash)
                f.beam(F3(s * 1.05, 1.3, z), F3(s * 0.55, 1.98, z), 0.09, 0.1, F3(0, 0, 1))
                f.dress(.wood, Hue.oak)
            }
        }
        rig.frame.append(f.bone(F3(0, 2.32, 0)))
        f.dress(.wood, Hue.oak * 1.1)
        f.beam(F3(0, 2.32, -2.85), F3(0, 2.32, 2.85), 0.2, 0.22)
        f.dress(.iron, Hue.iron)
        for n in 0..<7 {
            let z = Float(n - 3) * 0.8
            f.lathe([SIMD2(0.09, 0), SIMD2(0.045, 0.05), SIMD2(0.06, 0.09), SIMD2(0, 0.22)], F3(0, 2.47, z), up, 6, smooth: false)
        }
        f.dress(.brass, Hue.brass)
        for z: Float in [-1, 1] { f.star(F3(0, 2.23, z * 2.74), F3(0, 0, z), 0.18, depth: 0.05) }
        let slope = simd_normalize(F3(1.45, -0.89, 0))
        for s: Float in [-1, 1] {
            let down = F3(slope.x * s, slope.y, 0), out = simd_normalize(F3(0.89 * s, 1.45, 0))
            for panel in 0..<3 {
                let middle = Float(panel - 1) * 1.88
                let head = F3(0, 2.47, middle)
                rig.frame.append(f.bone(head + down * 0.85))
                f.dress(.wood, Hue.ash * 0.7)
                for n in 0..<6 {
                    let z = middle + (Float(n) - 2.5) * 0.313
                    f.beam(F3(0, 2.44, z) + down * 0.06, F3(0, 2.44, z) + down * (1.70 + f.random.span(-0.12, 0.09)), 0.3, 0.06, out)
                }
                for (row, from) in [Float(1.02), 0.53, 0.04].enumerated() {
                    f.dress(.hide, Hue.hide * f.random.span(0.92, 1.08))
                    var z = middle - 0.98 + f.random.span(-0.14, 0.02)
                    var layer = 0
                    while z < middle + 0.8 {
                        let wide = min(f.random.span(0.55, 1.05), middle + 1.08 - z)
                        let lift = 0.048 + Float(row) * 0.013 + Float(layer % 2) * 0.012
                        f.pelt(F3(0, 2.44, z) + down * (from + f.random.span(-0.05, 0.10)) + out * lift, F3(0, 0, 1), down, out, wide, f.random.span(0.54, 0.74))
                        z += wide - f.random.span(0.06, 0.16)
                        layer += 1
                    }
                }
            }
        }
        for (n, z) in [Float(-1.95), 0, 1.95].enumerated() {
            rig.named["roll\(n)"] = f.bone(F3(0, 0.5, z))
            f.dress(.iron, Hue.iron)
            f.rod(F3(-1.42, 0.5, z), F3(1.42, 0.5, z), 0.06, nil, 8)
            for s: Float in [-1, 1] { wheel(f, F3(s * 1.3, 0.5, z), 0.5, 0.15) }
        }
        rig.named["log"] = f.bone(F3(0, 1.12, 0))
        f.dress(.wood, Hue.ash * 0.75)
        f.rod(F3(0, 1.12, -2.7), F3(0, 1.12, 2.55), 0.21, 0.24, 12, pieces: 6)
        f.dress(.iron, Hue.iron)
        for z: Float in [-2.5, -1.65, -0.2, 1.65] { f.rim(F3(0, 1.12, z), F3(0, 0, 1), 0.2, 0.265, 0.12, 12) }
        let front = F3(0, 1.12, 0), ahead = F3(0, 0, 1)
        f.dress(.wood, Hue.oak * 0.75)
        f.lathe([SIMD2(0.24, 2.2), SIMD2(0.36, 2.34), SIMD2(0.44, 2.6), SIMD2(0.45, 2.86), SIMD2(0.41, 3.0)], front, ahead, 12)
        f.dress(.iron, Hue.iron * 1.1)
        for (z, r) in [(Float(2.36), Float(0.375)), (2.62, 0.455), (2.98, 0.43)] { f.rim(front + ahead * z, ahead, r - 0.05, r + 0.025, 0.07, 12) }
        f.dress(.coal, Hue.iron * 0.4)
        f.lathe([SIMD2(0.4, 3.0), SIMD2(0.24, 2.93), SIMD2(0, 2.92)], front, ahead, 12)
        f.dress(.iron, Hue.iron * 1.2)
        for n in 0..<8 {
            let g = (Float(n) + 0.5) * .pi / 4, d = F3(cos(g), sin(g), 0), e = F3(-sin(g), cos(g), 0)
            let root = front + d * 0.42, tip = front + d * 0.10
            let a = root + e * 0.125 + ahead * 2.99, b = root - e * 0.125 + ahead * 2.99, c = tip + ahead * 3.36, crest = root * 0.45 + tip * 0.55 + ahead * 3.29
            f.flat([a, c, crest], d + ahead + e)
            f.flat([b, c, crest], d + ahead - e)
            f.flat([a, b, crest], d + ahead * 0.2)
            f.flat([a, b, c], -d + ahead * 0.1)
        }
        f.lathe([SIMD2(0.12, 2.94), SIMD2(0.135, 3.2), SIMD2(0.13, 3.3), SIMD2(0.175, 3.345), SIMD2(0.198, 3.385), SIMD2(0.19, 3.425), SIMD2(0.14, 3.45), SIMD2(0.07, 3.44), SIMD2(0, 3.455)], front, ahead, 18, lump: 0.13)
        for n in 0..<9 {
            let g = (Float(n) - 4) * 0.3 + .pi / 2, d = F3(cos(g), sin(g), 0), long: Float = n % 2 == 0 ? 0.33 : 0.23
            let base = front + d * 0.43 + ahead * 2.62, elbow = base + d * long * 0.6 - ahead * 0.06
            f.rod(base, elbow, 0.055, 0.035, 6)
            f.rod(elbow, elbow + d * long * 0.5 + ahead * 0.2, 0.035, 0.004, 6)
        }
        f.dress(.brass, Hue.brass)
        for s: Float in [-1, 1] { f.star(front + F3(s * 0.45, -0.02, 2.74), F3(s, 0, 0.05), 0.17, depth: 0.06) }
        for n in 0..<4 {
            rig.named["pot\(n)"] = f.bone(.zero)
            f.dress(.iron, Hue.iron)
            for k in 0..<3 {
                let g = Float(k) * 2.094, d = F3(cos(g), 0, sin(g))
                f.rod(.zero, d * 0.15 - up * 0.48, 0.012, nil, 5)
            }
            f.lathe([SIMD2(0.03, -0.76), SIMD2(0.13, -0.7), SIMD2(0.18, -0.56), SIMD2(0.165, -0.47), SIMD2(0.14, -0.47), SIMD2(0.13, -0.53)], .zero, up, 10)
            for k in 0..<5 {
                let g = Float(k) * 1.257, d = F3(cos(g), 0, sin(g))
                f.rod(d * 0.165 - up * 0.48, d * 0.2 - up * 0.34, 0.016, 0.003, 5)
            }
            f.dress(.coal, Hue.iron * 0.4)
            f.lathe([SIMD2(0.14, -0.53), SIMD2(0.08, -0.48), SIMD2(0, -0.46)], .zero, up, 8)
            let s: Float = n % 2 == 0 ? -1 : 1, z: Float = n < 2 ? 1 : -1
            rig.frame.append(f.bone(F3(s * 0.92, 1.8, z * 2.8)))
            f.dress(.iron, Hue.iron)
            f.beam(F3(s * 1.02, 1.64, z * 2.5), F3(s * 0.92, 1.62, z * 3.1), 0.06, 0.07)
        }
        for n in 0..<2 {
            rig.named["chain\(n)"] = f.bone(.zero, soft: true)
            f.cord(0.045, 6)
            rig.named["yoke\(n)"] = f.bone(.zero)
            f.dress(.wood, Hue.oak)
            f.beam(F3(-0.62, 0, 0), F3(0.62, 0, 0), 0.13, 0.13)
            f.dress(.iron, Hue.iron)
            for x: Float in [-0.55, 0, 0.55] { f.beam(F3(x - 0.04, 0, 0), F3(x + 0.04, 0, 0), 0.17, 0.17) }
        }
        for n in 0..<2 {
            for k in 0..<2 {
                rig.named["sling\(n)\(k)"] = f.bone(.zero, soft: true)
                f.cord(0.036, 2)
            }
        }
        for n in 0..<12 {
            let s: Float = n % 2 == 0 ? -1 : 1
            rig.stations.append(Station(place: F3(s * 0.66, 0, -2.2 + Float(n / 2) * 0.86), yaw: s * -0.12, task: .push))
        }
        return rig
    }

    static func bolt(_ f: Forge, _ at: F3, _ length: Float) {
        f.dress(.wood, Hue.ash)
        f.rod(at, at + F3(0, 0, length * 0.86), 0.028, 0.028, 6)
        f.dress(.iron, Hue.iron * 1.6)
        f.lathe([SIMD2(0.03, length * 0.8), SIMD2(0.055, length * 0.87), SIMD2(0, length)], at, F3(0, 0, 1), 4, smooth: false)
        f.dress(.hide, Hue.hide * 1.6)
        for n in 0..<3 {
            let g = Float(n) * 2.094 + .pi / 2, d = F3(cos(g), sin(g), 0)
            f.flat([at + F3(0, 0, 0.05), at + d * 0.1 + F3(0, 0, 0.03), at + d * 0.09 + F3(0, 0, 0.2), at + F3(0, 0, 0.32)], F3(-d.y, d.x, 0))
        }
    }

    static func torsion(_ f: Forge, many: Bool) -> Rig {
        var rig = Rig(kind: many ? .springald : .ballista)
        let pivot = F3(0, 1.48, 0)
        let wide: Float = many ? 0.8 : 0.42, long: Float = many ? 0.9 : 0.95
        let metal = many ? Hue.iron : Hue.iron * 1.15
        if many {
            for s: Float in [-1, 1] {
                rig.frame.append(f.bone(F3(s * 0.62, 0.3, -0.3)))
                f.dress(.wood, Hue.oak)
                f.beam(F3(s * 0.62, 0.24, -2.2), F3(s * 0.62, 0.24, 1.3), 0.22, 0.24)
                f.dress(.iron, metal)
                for z: Float in [-2.05, 1.15] { f.beam(F3(s * 0.62, 0.24, z - 0.05), F3(s * 0.62, 0.24, z + 0.05), 0.27, 0.29) }
                rig.frame.append(f.bone(F3(s * 0.5, 0.9, 0)))
                f.dress(.wood, Hue.oak * 1.1)
                f.beam(F3(s * 0.62, 0.3, -0.75), F3(s * 0.44, 1.5, 0), 0.17, 0.18, F3(1, 0, 0))
                f.beam(F3(s * 0.62, 0.3, 0.75), F3(s * 0.44, 1.5, 0), 0.17, 0.18, F3(1, 0, 0))
                rig.frame.append(f.bone(F3(s * 0.98, 0.4, 0.5)))
                wheel(f, F3(s * 0.92, 0.42, 0.85), 0.42, 0.12)
            }
            rig.frame.append(f.bone(F3(0, 0.3, 0)))
            f.dress(.wood, Hue.ash * 0.8)
            for z: Float in [-1.9, -0.4, 0.85] { f.beam(F3(-0.85, 0.38, z), F3(0.85, 0.38, z), 0.16, 0.16) }
            rig.named["mantlet"] = f.bone(F3(0, 1, 1.35))
            f.dress(.wood, Hue.oak * 1.15)
            for n in 0..<9 where abs(n - 4) > 2 {
                let x = Float(n - 4) * 0.27
                f.beam(F3(x, 0.12, 1.62), F3(x, 2.05 + 0.1 * Float(n % 2), 1.36), 0.255, 0.075, F3(0, 0, 1))
            }
            for n in 2..<7 {
                let x = Float(n - 4) * 0.27
                f.beam(F3(x, 0.12, 1.62), F3(x, 1.12, 1.48), 0.255, 0.075, F3(0, 0, 1))
            }
            f.dress(.iron, metal)
            f.beam(F3(-1.2, 0.5, 1.64), F3(1.2, 0.5, 1.64), 0.1, 0.04, F3(0, 0, 1))
            f.beam(F3(-1.2, 1.0, 1.57), F3(1.2, 1.0, 1.57), 0.1, 0.04, F3(0, 0, 1))
            f.dress(.brass, Hue.brass)
            for s: Float in [-1, 1] { f.star(F3(s * 0.95, 1.55, 1.52), F3(0, 0.12, 1), 0.24) }
            rig.frame.append(f.bone(F3(0, 0.6, -2.75)))
            f.dress(.wood, Hue.ash * 0.85)
            for n in 0..<3 { f.beam(F3(-0.95, 0.75, -2.98 + Float(n) * 0.24), F3(0.95, 0.75, -2.98 + Float(n) * 0.24), 0.05, 0.22) }
            for x: Float in [-0.85, 0.85] { for z: Float in [-2.95, -2.55] { f.beam(F3(x, 0, z), F3(x, 0.72, z), 0.1, 0.1, F3(0, 0, 1)) } }
        } else {
            rig.frame.append(f.bone(F3(0, 0.1, 0)))
            f.dress(.wood, Hue.oak)
            f.beam(F3(-0.75, 0.1, 0), F3(0.75, 0.1, 0), 0.22, 0.2)
            f.beam(F3(0, 0.1, -0.75), F3(0, 0.1, 0.75), 0.22, 0.2)
            rig.frame.append(f.bone(F3(0, 0.7, 0)))
            f.rod(F3(0, 0.12, 0), F3(0, 1.08, 0), 0.15, 0.12, 10)
            f.dress(.iron, metal)
            for y: Float in [0.3, 0.98] { f.rim(F3(0, y, 0), up, 0.1, 0.175, 0.09, 10) }
            for n in 0..<4 {
                let g = Float(n) * .pi / 2, d = F3(cos(g), 0, sin(g))
                rig.frame.append(f.bone(F3(0, 0.45, 0) + d * 0.35))
                f.dress(.wood, Hue.ash)
                f.beam(d * 0.66 + up * 0.18, d * 0.1 + up * 0.84, 0.11, 0.11, F3(-d.z, 0, d.x))
            }
            rig.named["yoke"] = f.bone(F3(0, 1.2, 0))
            f.dress(.iron, metal)
            f.beam(F3(-0.2, 1.1, 0), F3(0.2, 1.1, 0), 0.16, 0.08)
            for s: Float in [-1, 1] { f.beam(F3(s * 0.17, 1.08, 0), F3(s * 0.17, 1.5, 0), 0.05, 0.13, F3(0, 0, 1)) }
            f.dress(.wood, Hue.ash * 0.85)
            for s: Float in [-1, 1] {
                f.beam(F3(s * 0.25, 0.68, -1.28), F3(s * 0.62, 0.68, -1.28), 0.42, 0.06)
                f.beam(F3(s * 0.42, 0.66, -1.28), F3(s * 0.1, 0.5, -0.12), 0.09, 0.1)
                f.beam(F3(s * 0.42, 0.66, -1.4), F3(s * 0.42, 0.02, -1.4), 0.08, 0.08, F3(0, 0, 1))
            }
        }
        rig.named["stock"] = f.bone(pivot)
        f.dress(.wood, Hue.ash)
        let tail: Float = many ? -2.4 : -2.1, nose: Float = many ? 1.35 : 1.0
        if many {
            for x: Float in [-0.38, 0.38] { f.beam(pivot + F3(x, -0.09, tail), pivot + F3(x, -0.09, 0.9), 0.13, 0.17) }
            f.beam(pivot + F3(0, 0.0, -0.3), pivot + F3(0, 0.0, nose), 0.95, 0.045)
            for n in 0..<6 { f.beam(pivot + F3((Float(n) - 2.5) * 0.17, 0.05, -0.2), pivot + F3((Float(n) - 2.5) * 0.17, 0.05, nose), 0.03, 0.06) }
        } else {
            f.beam(pivot + F3(0, -0.07, tail), pivot + F3(0, -0.07, nose), 0.2, 0.17)
            for x: Float in [-0.07, 0.07] { f.beam(pivot + F3(x, 0.03, tail + 0.2), pivot + F3(x, 0.03, nose), 0.035, 0.06) }
        }
        let high: Float = many ? 0.42 : 0.4
        f.dress(.wood, Hue.oak)
        for y: Float in [-1, 1] { f.beam(pivot + F3(-wide - 0.26, y * high, 0), pivot + F3(wide + 0.26, y * high, 0), 0.34, 0.1) }
        for s: Float in [-1, 1] {
            f.beam(pivot + F3(s * (wide + 0.24), -high, 0.03), pivot + F3(s * (wide + 0.24), high, 0.03), 0.09, 0.24, F3(0, 0, 1))
            f.beam(pivot + F3(s * (wide - 0.24), -high, 0.03), pivot + F3(s * (wide - 0.24), high, 0.03), 0.09, 0.24, F3(0, 0, 1))
        }
        f.dress(.iron, metal)
        for y: Float in [-1, 1] {
            f.beam(pivot + F3(-wide - 0.3, y * (high + 0.055), 0.12), pivot + F3(wide + 0.3, y * (high + 0.055), 0.12), 0.06, 0.02)
            f.beam(pivot + F3(-wide - 0.3, y * (high + 0.055), -0.12), pivot + F3(wide + 0.3, y * (high + 0.055), -0.12), 0.06, 0.02)
        }
        f.dress(.brass, Hue.brass)
        for s: Float in [-1, 1] {
            for y: Float in [-1, 1] {
                f.rim(pivot + F3(s * wide, y * (high + 0.1), 0), up, 0.08, 0.145, 0.1, 12)
                f.beam(pivot + F3(s * wide - 0.15, y * (high + 0.15), 0), pivot + F3(s * wide + 0.15, y * (high + 0.15), 0), 0.035, 0.035)
            }
            if !many { f.wave(pivot + F3(s * 0.44, 0.66, 0.1), F3(0, 0, 1), 0.17); f.wave(pivot + F3(s * 0.44, 0.66, -0.1), F3(0, 0, -1), 0.17) }
        }
        if !many {
            f.dress(.iron, Hue.tide * 2.2)
            f.rod(pivot + F3(0, 0.44, 0.16), pivot + F3(0, 0.44, 0.2), 0.13, 0.1, 12)
        }
        rig.named["winchframe"] = f.bone(pivot + F3(0, 0, tail))
        f.dress(.iron, metal)
        let half: Float = many ? 0.42 : 0.17
        for s: Float in [-1, 1] { f.beam(pivot + F3(s * half, -0.16, tail + 0.05), pivot + F3(s * half, 0.16, tail + 0.05), 0.04, 0.16, F3(0, 0, 1)) }
        rig.named["winch"] = f.bone(pivot + F3(0, 0.06, tail + 0.05))
        let axis = pivot + F3(0, 0.06, tail + 0.05)
        f.dress(.wood, Hue.ash)
        f.rod(axis - F3(half + 0.14, 0, 0), axis + F3(half + 0.14, 0, 0), 0.055, nil, 8)
        for s: Float in [-1, 1] {
            for n in 0..<2 {
                let d = n == 0 ? up : F3(0, 0, 1)
                f.rod(axis + F3(s * (half + 0.1), 0, 0) - d * 0.34, axis + F3(s * (half + 0.1), 0, 0) + d * 0.34, 0.022, nil, 6)
            }
        }
        ratchet(f, axis + F3(half - 0.07, 0, 0), 0.13)
        for (n, s) in [Float(-1), 1].enumerated() {
            rig.named["skein\(n)"] = f.bone(pivot + F3(s * wide, 0, 0))
            f.skein(pivot + F3(s * wide, 0, 0), high * 2 + 0.2, 0.072)
            rig.named["arm\(n)"] = f.bone(pivot + F3(s * wide, 0, 0))
            f.weigh = { $0.x * $0.x / (long * long) }
            f.dress(.wood, Hue.ash * 1.1)
            f.beam(pivot + F3(s * (wide - 0.16), 0, 0), pivot + F3(s * (wide + long), 0, 0), 0.1, 0.12, pieces: 7, taper: 0.6)
            f.dress(.iron, metal)
            f.beam(pivot + F3(s * (wide + long - 0.08), 0, 0), pivot + F3(s * (wide + long + 0.03), 0, 0), 0.075, 0.1)
            f.weigh = nil
            lash(f, pivot + F3(s * (wide + 0.3), 0, 0), F3(1, 0, 0), 0.068, 3)
        }
        for name in ["string0", "string1", "haul"] {
            rig.named[name] = f.bone(.zero, soft: true)
            f.cord(name == "haul" ? 0.022 : 0.018, 2)
        }
        rig.named["claw"] = f.bone(pivot)
        f.dress(.iron, metal * 1.2)
        if many { f.beam(pivot + F3(-0.48, 0.07, -0.05), pivot + F3(0.48, 0.07, -0.05), 0.08, 0.1) }
        f.beam(pivot + F3(0, 0.05, -0.2), pivot + F3(0, 0.05, 0.02), 0.09, 0.09)
        rig.named["bolts"] = f.bone(pivot)
        for n in 0..<(many ? 5 : 1) { bolt(f, pivot + F3(many ? Float(n - 2) * 0.17 : 0, 0.09, 0), many ? 1.15 : 1.5) }
        rig.stations = many
            ? [Station(place: F3(-0.62, 0.78, -2.72), yaw: 0.1, task: .crank), Station(place: F3(0.62, 0.78, -2.72), yaw: -0.1, task: .crank), Station(place: F3(-0.95, 0, -1.9), yaw: 1.2, task: .haul), Station(place: F3(1.7, 0, -1.7), yaw: -0.9, task: .load), Station(place: F3(1.15, 0, -1.0), yaw: -1.3, task: .load), Station(place: F3(-1.25, 0, -0.9), yaw: 1.3, task: .stand)]
            : [Station(place: F3(-0.42, 0.72, -1.28), yaw: 3.0, task: .crank), Station(place: F3(0.42, 0.72, -1.28), yaw: -3.0, task: .crank), Station(place: F3(-1.3, 0, -0.6), yaw: 1.4, task: .stand), Station(place: F3(1.0, 0, -1.0), yaw: -1.3, task: .load)]
        return rig
    }

    static func crane(_ f: Forge) -> Rig {
        var rig = Rig(kind: .dropCrane)
        let reach = Float(Machines.boom), tall = Float(Machines.mast)
        rig.frame.append(f.bone(F3(0, 0.12, 0)))
        f.dress(.wood, Hue.oak)
        for z: Float in [-0.95, 0.95] { f.beam(F3(-2.6, 0.12, z), F3(1.5, 0.12, z), 0.22, 0.22) }
        rig.frame.append(f.bone(F3(0, 0.25, 0)))
        for x: Float in [-2.4, -0.95, 0, 1.3] { f.beam(F3(x, 0.26, -1.15), F3(x, 0.26, 1.15), 0.2, 0.16) }
        for n in 0..<4 {
            let g = Float(n) * .pi / 2 + .pi / 4, d = F3(cos(g) * 0.95, 0, sin(g) * 0.95)
            rig.frame.append(f.bone(d * 0.6 + up))
            f.dress(.wood, Hue.ash)
            f.beam(d + up * 0.25, d * 0.18 + up * 1.7, 0.14, 0.14, F3(-d.z, 0, d.x))
        }
        rig.frame.append(f.bone(F3(0, 1.75, 0)))
        f.dress(.iron, Hue.iron)
        f.rim(F3(0, 1.75, 0), up, 0.17, 0.3, 0.16, 14)
        rig.named["mast"] = f.bone(F3(0, 1.8, 0))
        f.dress(.wood, Hue.oak * 1.1)
        f.rod(F3(0, 0.3, 0), F3(0, 2.7, 0), 0.17, 0.15, 12)
        for s: Float in [-1, 1] { f.beam(F3(s * 0.22, 1.95, 0.05), F3(s * 0.1, 3.75, -0.3), 0.11, 0.15, F3(1, 0, 0)) }
        f.beam(F3(0, 2.0, 0.2), F3(0, 0.75, -1.2), 0.15, 0.16)
        f.dress(.stone, Hue.stone * 0.8)
        f.boulder(F3(0, 0.55, -1.3), 0.32)
        f.dress(.iron, Hue.iron)
        f.rod(F3(-0.32, tall, 0), F3(0.32, tall, 0), 0.06, nil, 8)
        f.rim(F3(0, 2.6, 0.12), F3(1, 0, 0), 0.05, 0.16, 0.09, 12)
        f.dress(.brass, Hue.brass)
        for s: Float in [-1, 1] { f.wave(F3(s * 0.05, 3.98, -0.3), F3(s, 0, 0), 0.24) }
        rig.named["jib"] = f.bone(.zero)
        f.weigh = { max(0, $0.z) * max(0, $0.z) / 36 }
        f.dress(.wood, Hue.ash)
        for s: Float in [-1, 1] { f.beam(F3(s * 0.2, 0, -0.3), F3(s * 0.07, 0, reach), 0.11, 0.17, pieces: 10, taper: 0.7) }
        for n in 1..<7 {
            let z = Float(n) * 0.82
            let x = 0.2 - 0.13 * z / reach
            f.beam(F3(-x, 0, z), F3(x, 0, z), 0.08, 0.08)
        }
        f.dress(.iron, Hue.iron)
        for z: Float in [1.6, 3.4, 5.45] { for s: Float in [-1, 1] { f.beam(F3(s * (0.2 - 0.13 * z / reach), 0, z - 0.05), F3(s * (0.2 - 0.13 * z / reach), 0, z + 0.05), 0.15, 0.2) } }
        f.rim(F3(0, 0, reach - 0.05), F3(1, 0, 0), 0.03, 0.15, 0.08, 14)
        f.dress(.brass, Hue.brass)
        for s: Float in [-1, 1] { f.wave(F3(s * 0.13, 0.05, reach), F3(s, 0, 0), 0.2) }
        f.weigh = nil
        for name in ["stay0", "stay1", "back", "hoist", "fall"] {
            rig.named[name] = f.bone(.zero, soft: true)
            f.cord(name == "hoist" ? 0.034 : 0.026, 4)
        }
        rig.named["tongs"] = f.bone(.zero)
        f.dress(.iron, Hue.iron * 1.2)
        f.hoop(F3(0, 0.02, 0), F3(0, 0, 1), 0.07, 0.02, 10)
        for s: Float in [-1, 1] {
            f.rod(F3(-s * 0.05, -0.05, 0), F3(s * 0.33, -0.2, 0), 0.026, nil, 6)
            f.rod(F3(s * 0.33, -0.2, 0), F3(s * 0.27, -0.45, 0), 0.026, 0.014, 6)
        }
        rig.named["stone"] = f.bone(.zero)
        f.dress(.stone, Hue.stone * 1.1)
        f.boulder(.zero, 0.29)
        let hub = F3(-1.75, 1.42, 0)
        for x: Float in [-2.38, -1.1] {
            rig.frame.append(f.bone(F3(x, 0.8, 0)))
            f.dress(.wood, Hue.oak)
            for z: Float in [-0.85, 0.85] { f.beam(F3(x, 0.25, z), F3(x, 1.52, z * 0.12), 0.14, 0.15, F3(1, 0, 0)) }
            f.dress(.iron, Hue.iron)
            f.rim(F3(x, hub.y, 0), F3(1, 0, 0), 0.08, 0.15, 0.16, 10)
        }
        rig.named["wheel"] = f.bone(hub)
        treadwheel(f, hub, 1.12, 0.78)
        f.dress(.wood, Hue.ash)
        f.rod(hub - F3(0.75, 0, 0), hub + F3(1.2, 0, 0), 0.08, nil, 10)
        ratchet(f, hub + F3(0.95, 0, 0), 0.24)
        for n in 0..<5 { lash(f, hub + F3(0.72 - Float(n) * 0.0 + 0.36 + Float(n) * 0.07, 0, 0), F3(1, 0, 0), 0.1, 1) }
        rig.frame.append(f.bone(F3(2.3, 0.3, -0.8)))
        f.dress(.stone, Hue.stone)
        for n in 0..<8 { f.boulder(F3(2.1 + Float(n % 3) * 0.44, n < 6 ? 0.24 : 0.62, -1.0 + Float(n / 3 % 2) * 0.48 + (n < 6 ? 0 : 0.22)), 0.26) }
        rig.stations = [Station(place: F3(1.15, 0, 0.55), yaw: 0.2, task: .haul), Station(place: F3(-1.62, 0.36, -0.1), yaw: 0, task: .tread), Station(place: F3(-1.92, 0.38, 0.22), yaw: 0, task: .tread), Station(place: F3(1.9, 0, -0.5), yaw: 1.2, task: .load)]
        return rig
    }

    static func charge(_ f: Forge) -> Rig {
        var rig = Rig(kind: .powderCharge)
        rig.frame.append(f.bone(F3(0, 0.1, 0)))
        f.dress(.wood, Hue.ash)
        for x: Float in [-0.3, 0.3] { f.beam(F3(x, 0.08, -1.35), F3(x, 0.08, 1.2), 0.08, 0.09) }
        for z: Float in [-0.55, -0.1, 0.35, 0.8] { f.beam(F3(-0.34, 0.14, z), F3(0.34, 0.14, z), 0.12, 0.05) }
        for (x, z, y) in [(Float(-0.19), Float(-0.2), Float(0.17)), (0.2, -0.24, 0.17), (0.0, 0.32, 0.17), (0.01, -0.1, 0.72)] {
            rig.frame.append(f.bone(F3(x, y + 0.3, z)))
            f.dress(.wood, Hue.oak * f.random.span(0.8, 1.2))
            f.lathe([SIMD2(0, y), SIMD2(0.155, y), SIMD2(0.195, y + 0.16), SIMD2(0.2, y + 0.27), SIMD2(0.195, y + 0.38), SIMD2(0.155, y + 0.54), SIMD2(0.14, y + 0.52), SIMD2(0, y + 0.52)], F3(x, 0, z), up, 12)
            f.dress(.iron, Hue.iron)
            for (h, r) in [(Float(0.07), Float(0.172)), (0.19, 0.198), (0.36, 0.198), (0.48, 0.172)] { f.rim(F3(x, y + h, z), up, r - 0.02, r + 0.008, 0.035, 12) }
        }
        rig.frame.append(f.bone(F3(0, 0.5, 0)))
        lash(f, F3(0, 0.5, -0.1), F3(0, 0.2, 1), 0.42, 2)
        f.rod(F3(0.03, 1.24, -0.1), F3(0.05, 0.62, -0.42), 0.014, nil, 5)
        f.rod(F3(0.05, 0.62, -0.42), F3(0.95, 0.03, -2.0), 0.014, nil, 5)
        for n in 0..<6 {
            let s: Float = n % 2 == 0 ? -1 : 1
            rig.stations.append(Station(place: F3(s * 0.64, 0, -1.1 + Float(n / 2) * 1.05), yaw: 0, task: .carry))
        }
        return rig
    }

    static func missiles(_ f: Forge, _ bolts: inout [Int], _ rocks: inout [Int]) {
        for _ in 0..<26 {
            bolts.append(f.bone())
            f.dress(.wood, Hue.ash * 1.2)
            f.rod(F3(0, -0.9, 0), F3(0, 0.1, 0), 0.026, nil, 5)
            f.dress(.iron, Hue.iron * 1.6)
            f.lathe([SIMD2(0.03, 0.05), SIMD2(0.055, 0.12), SIMD2(0, 0.3)], .zero, up, 4, smooth: false)
            f.dress(.hide, Hue.hide * 1.8)
            for n in 0..<3 {
                let g = Float(n) * 2.094, d = F3(cos(g), 0, sin(g))
                f.flat([F3(0, -0.85, 0), d * 0.1 + F3(0, -0.88, 0), d * 0.09 + F3(0, -0.7, 0), F3(0, -0.58, 0)], F3(-d.z, 0, d.x))
            }
        }
        for _ in 0..<8 {
            rocks.append(f.bone())
            f.dress(.stone, Hue.stone * 1.1)
            f.boulder(.zero, 0.27, fine: true)
        }
    }
}
