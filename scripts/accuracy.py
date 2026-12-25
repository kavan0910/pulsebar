#!/usr/bin/env python3
"""Compares Pulsebar's figures with macOS's own tools, idle and under load. Takes about 30 seconds.
Usage: accuracy.py <path to the Pulsebar binary>"""
import json, os, re, subprocess, sys, tempfile, threading, time
APP, WINDOW = sys.argv[1], 8
bad = 0

def start(*c): return subprocess.Popen(c, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
def out(*c): return subprocess.run(c, capture_output=True, text=True).stdout
def netstat():
    for l in out("netstat", "-ibn", "-I", "en0").splitlines():
        if "<Link" in l: f = l.split(); return int(f[6]), int(f[9])
def disk():
    t = out("ioreg", "-r", "-c", "IOBlockStorageDriver", "-d", "1", "-w", "0")
    return sum(map(int, re.findall(r'"Bytes \(Read\)"=(\d+)', t))), sum(map(int, re.findall(r'"Bytes \(Write\)"=(\d+)', t)))
def row(name, ours, ref, tol, unit):
    global bad
    ok = abs(ours - ref) <= tol; bad += not ok
    print(f"  {'PASS' if ok else 'FAIL'}  {name:<16}{ours:>10.1f} {unit:<5} macOS {ref:>10.1f}   allowed ±{tol:.1f}")

def compare(label):
    print(label)
    n0, d0, t0 = netstat(), disk(), time.time()
    app, top = start(APP, "--dump", str(WINDOW)), start("top", "-l", "2", "-s", str(WINDOW), "-n", "0")
    j = json.loads(app.communicate()[0]); dt = time.time() - t0
    n1, d1 = netstat(), disk(); t = top.communicate()[0]
    idle = float(re.findall(r"([\d.]+)% idle", t)[-1])
    cpu = (j["cpu"]["user"] + j["cpu"]["system"]) * 100
    row("CPU", cpu, 100 - idle, 6, "%")
    m = j["memory"]; used = (m["app"] + m["wired"] + m["compressed"]) / 2**30
    v = out("vm_stat"); pg = lambda k: int(re.search(k + r":\s+(\d+)", v)[1]) * 16384 / 2**30
    row("Memory", used, pg("Anonymous pages") - pg("Pages purgeable") + pg("Pages wired down") + pg("Pages occupied by compressor"), 0.8, "GB")
    for i, (name, k) in enumerate([("Download", "downRate"), ("Upload", "upRate")]):
        ref = (n1[i] - n0[i]) / dt / 1e6; row(name, j["network"][k] / 1e6, ref, max(0.1, ref * .2), "MB/s")
    for i, (name, k) in enumerate([("Disk read", "readRate"), ("Disk write", "writeRate")]):
        ref = (d1[i] - d0[i]) / dt / 1e6; row(name, j["disk"][k] / 1e6, ref, max(8, ref * .25), "MB/s")
    return j

compare("As the Mac is now")
stop = threading.Event(); procs = [start("/usr/bin/yes") for _ in range(3)]
for p in procs: threading.Thread(target=lambda p=p: [None for _ in iter(lambda: p.stdout.read(65536), "")], daemon=True).start()
procs.append(start("curl", "-s", "-o", "/dev/null", "--limit-rate", "4M", "https://speed.cloudflare.com/__down?bytes=50000000"))
def write():
    with tempfile.TemporaryFile() as f:
        while not stop.is_set():
            f.seek(0); f.write(os.urandom(1 << 20) * 40); f.flush(); os.fsync(f.fileno()); time.sleep(.4)
w = threading.Thread(target=write); w.start(); time.sleep(1.5)
try: compare("Under load: three busy processes, a download and steady disk writes")
finally:
    stop.set(); [p.kill() for p in procs]; w.join()
print("All within tolerance" if not bad else f"{bad} outside tolerance"); sys.exit(bool(bad))
