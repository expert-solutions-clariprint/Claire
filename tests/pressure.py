"""Check completed collections within the allocation loop, excluding startup."""
import errno
import os
import pty
import re
import select
import subprocess
import sys
import time


def measure(binary, compiled, mode):
    args = [binary, "-s", "0", "0", "-logo"]
    if mode in ("growth", "gc-growth"):
        args.append("-auto")
    if not compiled:
        args += ["-f", "init.cl", "-eval", "load(ClaireTests)"]
    args += ["-eval", f'ClaireTests/run_test("{mode}")', "-q"]
    # Claire disables its GC trace when stdout is a pipe.
    master, slave = pty.openpty()
    output = bytearray()
    try:
        with subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=slave,
                              stderr=slave) as child:
            os.close(slave)
            slave = None
            try:
                deadline = time.monotonic() + 30
                while select.select([master], [], [], max(0, deadline - time.monotonic()))[0]:
                    try:
                        data = os.read(master, 8192)
                    except OSError as exc:
                        if exc.errno == errno.EIO:  # Linux PTY closed
                            break
                        raise
                    if not data:
                        break
                    output.extend(data)
                else:
                    raise TimeoutError("pressure test timed out")
                status = child.wait(timeout=3)
            finally:
                if child.poll() is None:
                    child.kill()
    finally:
        os.close(master)
        if slave is not None:
            os.close(slave)

    trace = output.decode(errors="replace").replace("\r", "")
    label = "compiled" if compiled else "interpreted"
    if mode in ("eval-stack", "gc-stack", "gc-growth"):
        marker = "PASS eval-stack" if mode == "eval-stack" else "PASS gc-stack"
        if status or marker not in trace.splitlines():
            raise RuntimeError(f"{mode} failed\n{trace[-1500:]}")
        print(label, mode, "OK")
        return
    if mode in ("world", "growth"):
        count = trace.count("World stack congestion, increase memory.")
        expected = 2 if mode == "growth" else 0
        if status or count != expected or "PASS world" not in trace.splitlines():
            raise RuntimeError(f"{mode} failed\n{trace[-1500:]}")
        print(label, mode, "OK,", count, "expansions")
        return

    _, begin, body = trace.partition("BEGIN pressure\n")
    loop, end, result = body.partition("END pressure\n")
    cause = "Object" if mode == "short" else "Chunk"
    count = len(re.findall(rf"^GC [0-9]+ end {cause}$", loop, re.MULTILINE))
    if status or not begin or not end or count < 2 or "PASS pressure" not in result.splitlines():
        raise RuntimeError(f"{cause} failed ({count} collections)\n{trace[-1500:]}")
    print(label, cause, "OK,", count, "collections")


for compiled, binary in enumerate(sys.argv[1:]):
    modes = ["short", "pressure", "world", "growth", "eval-stack"]
    if compiled:
        modes.extend(["gc-stack", "gc-growth"])
    for mode in modes:
        measure(binary, compiled, mode)
