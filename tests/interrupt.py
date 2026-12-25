"""Send real signals to a dedicated Claire process for each scenario."""
import argparse
import os
import signal
import subprocess
import sys
import time
from selectors import DefaultSelector, EVENT_READ


def run(binary, compiled, stress, mode, stress_ready_timeout):
    args = [binary] + (["-gcstress"] if stress else [])
    if not compiled:
        args += ["-f", "init.cl", "-eval", "load(ClaireTests)"]
    args += ["-eval", f'ClaireTests/run_test("{mode}")', "-q"]
    env = dict(os.environ, CLAIRE_TEST_GCSTRESS="1" if stress else "0")
    with subprocess.Popen(args, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, start_new_session=True) as child:
        try:
            with DefaultSelector() as selector:
                selector.register(child.stdout, EVENT_READ)
                pending = bytearray()

                def expect(marker, timeout=4):
                    deadline = time.monotonic() + timeout
                    while b"\n" not in pending:
                        if not selector.select(deadline - time.monotonic()):
                            raise RuntimeError(f"timeout waiting for {marker}")
                        data = os.read(child.stdout.fileno(), 4096)
                        if not data:
                            raise RuntimeError(f"EOF before {marker}: {pending!r}")
                        pending.extend(data)
                    line, _, rest = pending.partition(b"\n")
                    pending[:] = rest
                    if line.strip() != marker.encode():
                        raise RuntimeError(f"expected {marker}, got {line!r} {rest!r}")

                if mode != "runtime":
                    expect("READY", stress_ready_timeout if stress else 15)
                if mode in ("loop", "sleep"):
                    for _ in range(2):
                        time.sleep(0.05)
                        child.send_signal(signal.SIGUSR1)
                        expect("USR1", 0.8)
                if mode != "runtime":
                    time.sleep(0.1)
                    child.send_signal(signal.SIGINT)
                    expect("INT", 0.8)
                expect(f"PASS {mode}", 60 if mode == "runtime" else 4)
                if child.wait(timeout=4):
                    raise RuntimeError("nonzero exit")
        finally:
            if child.poll() is None:
                child.kill()


parser = argparse.ArgumentParser()
parser.add_argument("interpreter")
parser.add_argument("--compiled")
parser.add_argument("--interrupts-only", action="store_true")
parser.add_argument("--stress-ready-timeout", type=float, default=15)
args = parser.parse_args()
failures = 0
modes = ["loop", "sleep", "pipe", "socket", "wait"]
if not args.interrupts_only:
    modes.insert(0, "runtime")
for compiled, binary in [(False, args.interpreter), (True, args.compiled)]:
    if not binary:
        continue
    for stress in (False, True):
        for mode in modes:
            try:
                run(binary, compiled, stress, mode, args.stress_ready_timeout)
                result = "OK"
            except (RuntimeError, subprocess.TimeoutExpired) as error:
                failures += 1
                result = str(error)
            print("compiled" if compiled else "interpreted",
                  "gcstress" if stress else "normal", mode, result, flush=True)
sys.exit(bool(failures))
