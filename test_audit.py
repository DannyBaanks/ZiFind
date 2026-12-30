"""Unprivileged integration tests. Never set inode flags or invoke sudo."""
import datetime
import json
import resource
import signal
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from test_access import active_fixture

real, fixture = [Path(arg).resolve(strict=True) for arg in sys.argv[1:]]
home = Path(tempfile.mkdtemp(prefix="zifind-log-",dir="/tmp"))
env = dict(os.environ, HOME=str(home))
log = home / ".zifind/searches.jsonl"


def run(binary, *args, error=None):
    p = subprocess.run([binary, *args],env=env,capture_output=True,timeout=4)
    if error is not None:
        assert p.returncode and not p.stdout and error in p.stderr, p
    else:
        assert p.returncode == 0, p
    return p.stdout


name = 'naranja"\nsegunda.MP4'
(home / name).touch()
run(real,"--index")
run(real,"--history",error=b"Locked")
active_fixture(home)
run(real,"--contains","naranja",error=b"AuditProtectionLost")
run(real,"--history",error=b"AuditProtectionLost")
assert log.stat().st_size==0
print("ok: production denies unaudited query and history without append-only flag")
assert run(fixture,"--exact",name,"--null")==os.fsencode(home/name)+b"\0"
before=log.read_bytes()
assert run(fixture,"naranja","-mp4","-mkv","--null")==os.fsencode(home/name)+b"\0"
assert run(fixture,"--contains","no result","--type","file")==b""
history=run(fixture,"--history")
assert history.startswith(before) and history==log.read_bytes()
rows=[json.loads(line) for line in history.splitlines()]
assert [r["query"] for r in rows]==[name,"naranja","no result"]
assert rows[1]["extensions"]==["mp4","mkv"]
assert rows[2]["kind"]=="file"
for row in rows:
    assert row["source"]=="cli" and row["uid"]==os.getuid()
    assert datetime.datetime.fromisoformat(row["utc"]).utcoffset()==datetime.timedelta()
run(fixture,"--index")
assert log.read_bytes()==history
print("ok: UTC, literal names, filters, no hits, preserved history after rebuild")
def full_disk():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))


failed = subprocess.run([fixture, "naranja", "-mp4"], env=env, capture_output=True,
                        preexec_fn=full_disk, timeout=5)
assert failed.returncode and not failed.stdout and b"AuditWrite" in failed.stderr, failed
assert log.read_bytes()==history
print("ok: failed append blocks results and preserves prior records")
log.chmod(0o644)
run(fixture,"naranja","-mp4",error=b"UnsafeAuditFile")
log.chmod(0o600)
alias=log.with_suffix(".alias")
os.link(log,alias)
run(fixture,"naranja","-mp4",error=b"UnsafeAuditFile")
assert log.read_bytes()==history
print("ok: fail closed on unsafe permissions and hard links")
