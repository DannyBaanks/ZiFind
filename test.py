"""Black-box tests against Linux and sqlite3. All changes are under a fresh HOME."""
import os
from pathlib import Path
from test_access import active_fixture
import signal
import sqlite3
import subprocess as sp
import sys
import tempfile
import time

binary = Path(sys.argv[1]).resolve(strict=True)
home = Path(tempfile.mkdtemp(prefix="zifind-test-"))
env = dict(os.environ, HOME=str(home))
db = home / ".zifind/index.sqlite"


def run(*args, ok=True):
    out = sp.run([binary, *args], env=env, capture_output=True, timeout=10)
    assert (out.returncode == 0) == ok, (args, out)
    return out


def results(term, *flags):
    raw = run("--exact", term, "--null", *flags).stdout
    return set(raw.split(b"\0")[:-1])


def wait_for(test, timeout=8):
    end = time.monotonic() + timeout
    while not test():
        assert service.poll() is None, service.returncode
        if time.monotonic() > end:
            raise AssertionError(test)
        time.sleep(.04)


def start(*args):
    p = sp.Popen([binary, "--watch", *args], env=env, stderr=sp.PIPE)
    assert b"indexado" in p.stderr.readline()
    return p


def stop():
    service.send_signal(signal.SIGCONT)
    service.terminate()
    service.wait(timeout=5)


def row(sql):
    conn = sqlite3.connect(db)
    try:
        return conn.execute(sql).fetchone()[0]
    finally:
        conn.close()


assert b"Sin" in run("none", ok=False).stderr
name = "naranja-en-la-niebla-4050.mp4"
names = [".config", ".cache", ".git", "Vídeos", "node_modules", ".local"]
targets = [home / n / name for n in names]
for path in targets:
    path.parent.mkdir()
    path.write_bytes(b"one")
link = home / "hard"
os.link(targets[0], link)
(home / "outside").symlink_to("/tmp")
(home / "cycle").symlink_to(home)
(home / "strange\n%_").touch()
(home / "--index").touch()
os.mkfifo(home / "pipe")
denied = home / "denied"
denied.mkdir()
(denied / "secret").touch()
denied.chmod(0)
run("--index")
for args in [(name,), ("--status",), ("--contains", "naranja"), ("-i", "naranja", "-mp4")]:
    blocked = run(*args,ok=False)
    assert not blocked.stdout and b"bloqueado" in blocked.stderr
assert b"InvalidDuration" in run("0m", "on",ok=False).stderr
assert b"bloqueado" in run("--session").stderr
active_fixture(home)
lease = (home / ".zifind/access").read_bytes()
assert results(name) == set(map(bytes, targets))
assert results("hard") == {bytes(link)}
assert results("--index") == {bytes(home / "--index")}
assert results("pipe", "--type", "other") == {bytes(home / "pipe")}
assert results("cycle", "--type", "link") == {bytes(home / "cycle")}
assert not results("cycle", "--type", "dir")
assert not results("index.sqlite") and not results("outside", "--type", "dir")
assert run("--contains", "%_", "--null").stdout == bytes(home / "strange\n%_") + b"\0"
assert b"strange\\x0a" in run("--contains", "%_").stdout
assert db.stat().st_mode & 0o077 == 0
assert row("SELECT count(DISTINCT ino) FROM entries WHERE name IN ('hard','" + name + "')") == 6
if os.geteuid():
    assert not results("secret") and b"open\t" in run("--status").stdout
denied.chmod(0o700)
run("--index", "--exclude", ".git")
assert b"excluded\t" in run("--status").stdout and len(results(name)) == 5
assert results("secret")
targets[1].unlink()
assert len(results(name)) == 4 and b"desactualizadas" in run(name).stderr
print("ok: snapshot, hidden, duplicates, hard links, symlinks, FIFO, denied, exclusions, stale")

service = start()
try:
    assert b"AlreadyIndexing" in run("--index", ok=False).stderr
    src = home / "old"
    src.mkdir()
    (src / "deep").mkdir()
    f = src / "deep/item"
    f.touch()
    wait_for(lambda: results("item") == {bytes(f)})
    dest = home / "new"
    src.rename(dest)
    f = dest / "deep/item"
    wait_for(lambda: results("item") == {bytes(f)})
    (dest / "second").touch()
    wait_for(lambda: results("second") == {bytes(dest / "second")})
    f.write_text("updated")
    wait_for(lambda: row("SELECT size FROM entries WHERE name='item'") == 7)
    f.unlink()
    wait_for(lambda: row("SELECT count(*) FROM entries WHERE name='item'") == 0)
    assert b"en servicio" in run("--status").stderr
    print("ok: live create, rename, write, delete, single writer")

    # Fill the real kernel queue while the consumer is stopped. Alternate
    # names to prevent coalescing and leave a file after the dropped events.
    maximum = int(Path("/proc/sys/fs/inotify/max_queued_events").read_text())
    assert maximum <= 1000000
    service.send_signal(signal.SIGSTOP)
    os.waitpid(service.pid, os.WUNTRACED)
    for i in range(maximum // 2 + 12):
        p = home / ("burst" + str(i % 2))
        p.touch()
        p.unlink()
    lost = home / "lost"
    lost.touch()
    assert not results("lost")
    service.send_signal(signal.SIGCONT)
    wait_for(lambda: row("SELECT overflows FROM state") > 0 and results("lost") == {bytes(lost)}, 40)
    assert not results("burst0")
    print("ok: kernel IN_Q_OVERFLOW, recovered missing event, no ghost paths")
finally:
    stop()

# Simulate a missing row in a quiet tree to test timer repair independently.
service = start("--interval", "1")
try:
    with sqlite3.connect(db) as con:
        con.execute("DELETE FROM entries WHERE name='lost'")
    wait_for(lambda: results("lost") == {bytes(lost)})
    print("ok: periodic reconciliation")
finally:
    stop()
assert b"instant" in run("--status").stderr
print("ok: offline state")
assert lease == (home / ".zifind/access").read_bytes()
run("off")
assert b"bloqueado" in run("--session").stderr
assert not run(name,ok=False).stdout
active_fixture(home, previous_boot=True)
assert b"bloqueado" in run(name, ok=False).stderr
print("ok: locked reads, background indexing, fixed deadline, lock, reboot")

# A restored DB must not return real files under its previous HOME.
restored = home / "restored"
restored.mkdir()
env["HOME"] = str(restored)
run("--index")
active_fixture(restored)
with sqlite3.connect(db) as source, sqlite3.connect(restored / ".zifind/index.sqlite") as dest:
    source.backup(dest)
assert not results("lost") and b"desactualizadas" in run("lost").stderr
print("ok: snapshot copied from a different HOME")
