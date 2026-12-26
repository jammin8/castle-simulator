import os, signal, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WANT = ('@wonderwhy-er/desktop-commander', '@modelcontextprotocol/server-pdf', '/.bin/desktop-commander', '/.bin/mcp-pdf-server')
rows = {}
for l in subprocess.run(['ps', '-axo', 'pid=,ppid=,command='], capture_output=True, text=True).stdout.splitlines():
    p, q, c = l.split(None, 2)
    rows[int(p)] = (int(q), c)
ours, pid = set(), 0
for l in subprocess.run(['lsof', '-a', '-d', 'cwd', '-c', 'claude', '-Fpn'], capture_output=True, text=True).stdout.splitlines():
    if l[0] == 'p':
        pid = int(l[1:])
    elif l[0] == 'n' and (l[1:] + '/').startswith(ROOT + '/'):
        ours.add(pid)
found = []
for p, (q, c) in rows.items():
    word = c.split()[0]
    if (word.endswith('node') or word == 'npm') and any(w in c for w in WANT):
        top = q
        for _ in range(6):
            if top in ours or top not in rows:
                break
            top = rows[top][0]
        if top in ours:
            found.append(p)
if '--stop' in sys.argv:
    for p in found:
        os.kill(p, signal.SIGTERM)
print(len(found), 'unused helpers of this project\'s agents', 'stopped' if '--stop' in sys.argv else 'running (about 60 MB each; --stop ends them)')
