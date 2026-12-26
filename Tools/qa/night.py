import fcntl, os, signal, subprocess, sys, threading, time

root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.chdir(root)
build, extra = sys.argv[1], sys.argv[2:]
binary = os.environ.get("QA", f"Build/QA/{build}/plain/qa")
limit = float(os.environ.get("LIMIT", 2 * 3600))
logs = f"Build/QA/{build}/logs"
os.makedirs(logs, exist_ok=True)
tag = os.environ.get("TAG", "")
job = os.environ.get("JOB", "night")
recorder = {}
if os.environ.get("FLIGHT"):
    flight = os.path.abspath(f"{logs}/{job}{tag}-flight.txt")
    recorder = {"DYLD_INSERT_LIBRARIES": os.path.abspath("Build/Processor/flight.dylib"), "FLIGHT_OUT": flight}
notes = open(f"{logs}/{job}{tag}-pauses.txt", "w", buffering=1)
heart = os.path.abspath(f"{logs}/{job}{tag}-heart.txt")
lane = None
game = None
held = False


def say(text):
    line = time.strftime("%H:%M:%S ") + text
    print(line, flush=True)
    notes.write(line + "\n")


def quiet():
    try:
        return time.time() - os.stat(os.environ.get("QUIET_FILE", "Build/QUIET")).st_mtime < 60
    except FileNotFoundError:
        return False


def timing():
    return subprocess.run(["pgrep", "-qf", r"^(/bin/)?zsh [^ ]*Tools/render\.sh time "]).returncode == 0


def take():
    global lane
    for name in ("heavy2", "heavy"):
        f = open(f"Build/{name}.lock", "a")
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            f.close()
            continue
        lane = (name, f)
        return True
    return False


def give():
    global lane
    if lane:
        lane[1].close()
    lane = None


def stop(*_):
    if game and game.poll() is None:
        os.kill(game.pid, signal.SIGCONT)
        game.terminate()
        try:
            game.wait(5)
        except subprocess.TimeoutExpired:
            game.kill()
    give()
    say("night stopped from outside")
    sys.exit(1)


for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
    signal.signal(s, stop)


def wait_clear():
    clear = 0
    while True:
        clear = 0 if quiet() or timing() else clear + 1
        if clear >= 3 and take():
            return
        time.sleep(1)


def beating():
    taken, last, pid = 0, 0.0, game.pid
    while game.poll() is None:
        time.sleep(0.25)
        if held:
            last = 0.0
            continue
        try:
            still = float(open(heart).read().split()[0])
        except (OSError, ValueError, IndexError):
            continue
        if still < 2:
            last = 0.0
            continue
        if last and still < last * 8:
            continue
        last = still
        taken += 1
        if taken > 40:
            continue
        path = f"{logs}/freeze{tag}-{time.strftime('%H%M%S')}.txt"
        r = subprocess.run(["/usr/bin/sample", str(pid), "2", "-file", path], capture_output=True, text=True)
        say(f"FREEZE: no new picture for {still:.1f} s, load {os.getloadavg()[0]:.0f}, sample {'in ' + path if r.returncode == 0 else 'failed: ' + r.stderr.strip()[:200]}")


wait_clear()
try:
    os.remove(heart)
except FileNotFoundError:
    pass
say(f"started in lane {lane[0]}: {binary} {job} {' '.join(extra)}")
out = open(f"{logs}/{job}{tag}.txt", "w")
game = subprocess.Popen([binary, job, "--siege", *extra], stdout=out, stderr=subprocess.STDOUT, env={**os.environ, "QA_LANE": "1", "QA_HEART": heart, **recorder}, close_fds=True)
threading.Thread(target=beating, daemon=True).start()


def swap():
    f = open(f"{logs}/{job}{tag}-swap.txt", "w", buffering=1)
    while game.poll() is None:
        used = subprocess.run(["sysctl", "-n", "vm.swapusage"], capture_output=True, text=True).stdout.strip()
        f.write(f"{time.strftime('%H:%M:%S')} {used} load {os.getloadavg()[0]:.0f}{' paused' if held else ''}\n")
        time.sleep(60)


threading.Thread(target=swap, daemon=True).start()
began, still, short, beat = time.time(), 0.0, 0, 0
while game.poll() is None:
    time.sleep(1)
    beat += 1
    why = "quiet window" if quiet() else "timing run waiting" if beat % 5 == 0 and timing() else None
    if why:
        held = True
        os.kill(game.pid, signal.SIGSTOP)
        give()
        t = time.time()
        say(f"paused: {why}")
        wait_clear()
        still += time.time() - t
        say(f"went on in lane {lane[0]} after {time.time() - t:.0f} s")
        out.write(f"FROZEN by the test itself from {time.strftime('%H:%M:%S', time.localtime(t))} to {time.strftime('%H:%M:%S')} ({why}), not a stall of the game\n")
        out.flush()
        os.kill(game.pid, signal.SIGCONT)
        time.sleep(1.5)
        held = False
    if beat % 10 == 0:
        level = int(subprocess.run(["sysctl", "-n", "kern.memorystatus_level"], capture_output=True, text=True).stdout or 100)
        short = short + 1 if level < 10 else 0
        if short >= 6:
            say(f"ended: only {level}% of memory free for a minute")
            stop()
    if time.time() - began - still > limit:
        say("ended: over its time limit")
        stop()
give()
say(f"finished with exit code {game.returncode} after {time.time() - began:.0f} s, {still:.0f} s of them paused")
sys.exit(game.returncode)
