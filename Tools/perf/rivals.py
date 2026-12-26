import re, subprocess, sys, time
def look():
    t = subprocess.run(['ioreg', '-r', '-c', 'AGXDeviceUserClient', '-d', '1', '-w', '0'], capture_output=True, text=True).stdout
    out = {}
    for b in t.split('+-o ')[1:]:
        who = re.search(r'"IOUserClientCreator" = "pid (\d+), ([^"]*)"', b)
        if who: out[who.group(1) + ' ' + who.group(2)] = out.get(who.group(1) + ' ' + who.group(2), 0) + sum(int(x) for x in re.findall(r'"accumulatedGPUTime"=(\d+)', b))
    return out
wait = float(sys.argv[1]) if len(sys.argv) > 1 else 5
a, t = look(), time.time(); time.sleep(wait); b, u = look(), time.time()
for k, v in sorted(((k, v - a.get(k, 0)) for k, v in b.items()), key=lambda x: -x[1])[:10]:
    if v > 1e6: print('%6.1f%%  %s' % (v / 1e7 / (u - t), k))
