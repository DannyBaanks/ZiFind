"""Real ncurses in a PTY. Only the final Nautilus invocation is mocked."""
import json
import os
import pathlib
import pty
import select
import struct
import subprocess
import sys
import tempfile
import termios
import time
import fcntl
from test_access import active_fixture

binary = pathlib.Path(sys.argv[1]).resolve(strict=True)
home = pathlib.Path(tempfile.mkdtemp(prefix="zifind-ui-"))
env = dict(os.environ, HOME=str(home), TERM="xterm-256color", LC_ALL="C.UTF-8",
           PATH=str(home), LANG="C.UTF-8")
stub = home / "nautilus"
stub.write_text("#!/bin/sh\nprintf '%s\\0' \"$@\" >> \"$HOME/calls\"\n")
stub.chmod(0o700)
name = "Vídeo $(false) & 'a'.mp4"
for parent in ["A", "B"]:
    (home / parent).mkdir()
    (home / parent / name).touch()
(home / "C").mkdir()
(home / "C" / (name + ".bak")).touch()
for i in range(505):
    (home / f"sample-{i:03d}").touch()
# All of these non-video files sort before the video in the same directory.
for i in range(1200):
    (home / f"naranja-{i:04d}.md").touch()
video = home / "naranja-último.MP4"
custom = home / "naranja.isy-42"
archive = home / "naranja.tar.gz"
for path in (video, custom, archive, home / "naranja.mp4.bak", home / "naranjaXmp4"):
    path.touch()
(home / "naranja-folder.mp4").mkdir()
gone = home / "gone"
gone.touch()
subprocess.run([binary, "--index"], env=env, check=True, capture_output=True)
active_fixture(home)
assert subprocess.run([binary, "-i"], capture_output=True, env=env).returncode != 0


def start(*args):
    global master, slave, proc, original
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 18, 90, 0, 0))
    original = termios.tcgetattr(slave)
    proc = subprocess.Popen([binary, *args], stdin=slave, stdout=slave, stderr=slave, env=env)


def expect(marker):
    data = b""
    end = time.monotonic() + 4
    while marker.encode() not in data:
        if not select.select([master], [], [], max(0, end - time.monotonic()))[0]:
            raise AssertionError((marker, data))
        data += os.read(master, 4096)
    return data


def finish(keys, success=True):
    os.write(master, keys)
    assert (proc.wait(timeout=4) == 0) == success
    assert termios.tcgetattr(slave) == original
    os.close(master)
    os.close(slave)


# Infer traversal order from the ordinary CLI, independent of readdir order.
paths = subprocess.check_output([binary, "--exact", name, "--null"],
                                env=env, stderr=subprocess.DEVNULL).split(b"\0")[:-1]
assert len(paths) == 2
start("-i", name)
expect("1/3")
finish(b"\x1b[B\r")
calls = home / "calls"
expected = b"--select\0" + paths[1] + b"\0"
assert calls.read_bytes() == expected

start("--tui")
expect("Escribe")
os.write(master, "Vídeox".encode() + b"\x7f")
expect("1/3")
finish(b"\x1b[B\x1b[A\r")
expected += b"--select\0" + paths[0] + b"\0"
assert calls.read_bytes() == expected
print("ok: arrows, duplicate names, exact first, accents, literal argv, Enter selects only")

start("-i", "--exact", name, "--type", "file")
expect("1/2")
finish(b"\x1b")
start("-i", "sample-")
expect("500+")
os.write(master, b"\x15not-found")
expect("Sin coincidencias")
finish(b"\r\x03")
start("-i", "gone")
expect("1/1")
gone.unlink()
finish(b"\r", success=False)
assert calls.read_bytes() == expected
print("ok: exact filter, limit, cancel, empty, stale selection, terminal restored")


def query(*args):
    output = subprocess.check_output([binary, *args, "--null"], env=env, stderr=subprocess.DEVNULL)
    return output.split(b"\0")[:-1]


assert query("naranja", "-mp4") == [bytes(video)]
assert query("--contains", "naranja", "-tar.gz") == [bytes(archive)]
assert set(query("naranja", "-isy-42", "-mP4", "-mp4")) == {bytes(custom), bytes(video)}
assert len(query("naranja", "-md")) == 1200
assert query("--exact", "naranja", "-mp4") == []
assert query("--exact", video.name, "-mp4") == [bytes(video)]
assert subprocess.run([binary, "naranja", "--mp4"], env=env, capture_output=True).returncode != 0
start("-i", "naranja", "-mp4")
screen = expect("1/1")
assert b"Formato" in screen and b".mp4" in screen and video.name.encode() in screen
finish(b"\r")
expected += b"--select\0" + bytes(video) + b"\0"
assert calls.read_bytes() == expected
start("-i", "-isy-42")
expect("1/1")
os.write(master, b"other")
expect("Sin coincidencias")
os.write(master, b"\x15")
expect("1/1")
finish(b"\x1b")
assert calls.read_bytes() == expected
print("ok: extensions before cap, 1200 decoys, custom, compound, multiple, single dash, live filter")

start("-i", "naranja", "-mp4")
expect("1/1")
subprocess.run([binary, "--lock"],env=env,check=True,capture_output=True)
expect("SessionExpired")
finish(b"", success=False)
active_fixture(home, seconds=1)
start("-i", "naranja", "-mp4")
expect("1/1")
expect("SessionExpired")
finish(b"",success=False)
assert calls.read_bytes() == expected
assert b"bloqueado" in subprocess.run([binary,"--session"],env=env,capture_output=True).stderr
start("on")
expect("45m")
finish(b"0s\r",success=False)
print("ok: duration prompt, idle expiry and cross-terminal revocation without launching GNOME")

audit = [json.loads(line) for line in (home / ".zifind/searches.jsonl").read_bytes().splitlines()]
edits = [event["query"] for event in audit if event["source"]=="tui"]
assert edits[:4] == [name, "Vídeo", name, "sample-"], edits
assert "not-found" in edits and "" in edits
assert any(e["query"]=="naranja" and e["source"]=="tui" and e["extensions"]==["mp4"] for e in audit)
print("ok: TUI logs executed edits once, navigation adds no events")
