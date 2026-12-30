"""Measure complete local CLI invocations on a warm, real index."""
import hashlib
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import time

binary = shutil.which("zifind")
target = Path(sys.argv[1]).absolute()
term = sys.argv[2]
assert target.exists() and term and term in target.name
print("sha256", hashlib.sha256(Path(binary).read_bytes()).hexdigest())
for label, args, repeat in [
    ("exact", ["--exact", target.name], 50),
    ("partial", ["--contains", term], 5),
]:
    times = []
    for _ in range(repeat):
        start = time.perf_counter_ns()
        result = subprocess.run([binary, *args, "--null"], capture_output=True, check=True)
        times.append(round((time.perf_counter_ns() - start) / 1e6, 3))
        assert os.fsencode(target) in result.stdout.split(b"\0")
    print(label, "samples_ms", times)
    print(label, "median_ms", round(statistics.median(times), 3), "max_ms", max(times))
