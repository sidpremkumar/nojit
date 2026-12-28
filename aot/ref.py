#!/usr/bin/env python3
"""ref.py program.exe starts.bin arm.res out.res [parts]
Runs the reference (original x86 under Rosetta) side in independent parts at the same time,
each under guard.py, and joins the results."""
import os, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
exe, starts_p, arm_p, out_p = sys.argv[1:5]
parts = int(sys.argv[5]) if len(sys.argv) > 5 else 4
REC, SEEDS = 56, 4
starts, arm = open(starts_p, 'rb').read(), open(arm_p, 'rb').read()
n = len(starts) // 4
runner = os.path.join(here, '..', 'build', 'aot', 'run-x64')
tmp = tempfile.mkdtemp(prefix='ref-')
def launch(i, s, m, r, log):
    # The stall that sometimes follows Rosetta aborts is intermittent, so a part that times out is simply run again.
    return subprocess.Popen([sys.executable, os.path.join(here, 'guard.py'), '20', 'arch', '-x86_64', runner, exe, s, r, str(SEEDS), '2'],
                            env=dict(os.environ, OTHER=m, AOT_MAX_CRASH='100'), stdout=log, stderr=log)

procs = []
for i in range(parts):
    a, b = n * i // parts, n * (i + 1) // parts
    s, m, r = (os.path.join(tmp, f'{x}{i}') for x in ('starts', 'arm', 'res'))
    open(s, 'wb').write(starts[a * 4:b * 4])
    open(m, 'wb').write(arm[a * SEEDS * REC:b * SEEDS * REC])
    log = open(os.path.join(tmp, f'log{i}'), 'w')
    procs.append((launch(i, s, m, r, log), (s, m, r, log), (b - a) * SEEDS * REC, i))
with open(out_p, 'wb') as out:
    for p, files, size, i in procs:
        p.wait()
        tries = 1
        while p.returncode == 3 and tries < 3:
            p = launch(i, *files); p.wait(); tries += 1
        r = files[2]
        data = open(r, 'rb').read() if os.path.exists(r) else b''
        print(f'part {i}: exit {p.returncode} after {tries} attempt(s)')
        out.write(data.ljust(size, b'\0'))
