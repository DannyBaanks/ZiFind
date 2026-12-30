"""Simulate only an already authenticated desktop inside isolated test homes."""
import os
from pathlib import Path
import tempfile
import time


def active_fixture(home, seconds=180, previous_boot=False):
    home = home.resolve()
    assert home.is_relative_to(Path(tempfile.gettempdir()).resolve())
    assert home != Path.home().resolve()
    (home / ".zifind/searches.jsonl").touch(mode=0o600,exist_ok=True)
    boot = Path("/proc/sys/kernel/random/boot_id").read_text().strip()
    if previous_boot:
        boot = "0" * len(boot)
    expires = time.clock_gettime_ns(time.CLOCK_BOOTTIME) + seconds * 10**9
    fd = os.open(home / ".zifind/access",
                 os.O_CREAT | os.O_WRONLY | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(f"{boot} {expires}")
