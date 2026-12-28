#!/usr/bin/env python3
"""guard.py SECONDS command...   Run a command, and kill its whole process group if it
takes too long or system-wide free memory drops by more than 10 points."""
import os, re, signal, subprocess, sys, time

def free_pct():
    out = subprocess.run(['memory_pressure', '-Q'], capture_output=True, text=True).stdout
    return int(re.search(r'free percentage: (\d+)%', out).group(1))

limit, start = float(sys.argv[1]), free_pct()
p = subprocess.Popen(sys.argv[2:], start_new_session=True)
t0, low, why = time.time(), start, None
while p.poll() is None:
    now = free_pct()
    low = min(low, now)
    if now < start - 10: why = 'memory'
    if time.time() - t0 > limit: why = 'time'
    if why:
        break
    time.sleep(0.5)
try:
    os.killpg(p.pid, signal.SIGKILL)  # also sweeps up any worker left behind
except ProcessLookupError:
    pass
p.wait()
print(f'guard: {why or "finished"}, exit {p.returncode}, {time.time()-t0:.1f}s, free memory {start}% -> lowest {low}%', file=sys.stderr)
sys.exit(3 if why else p.returncode)
