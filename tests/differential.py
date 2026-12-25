"""Run identical Claire programs in fresh processes and compare observable state."""
import argparse
import os
import subprocess
from itertools import zip_longest


def run(binary, compiled, stress, seed, steps, trace):
    label = ("compiled" if compiled else "interpreted") + (" gcstress" if stress else " normal")
    args = [binary]
    if stress:
        args.append("-gcstress")
    if not compiled:
        args.extend(["-f", "init.cl", "-eval", "load(ClaireTests)"])
    args.extend(["-eval", f"ClaireTests/reliability({str(trace).lower()})", "-q"])
    env = dict(os.environ, CLAIRE_RELIABILITY="1", CLAIRE_TEST_SEED=str(seed),
               CLAIRE_TEST_STEPS=str(steps), CLAIRE_TEST_GCSTRESS=str(int(stress)))
    print(f"{label} seed={seed} steps={steps}", flush=True)
    proc = subprocess.run(args, env=env, text=True, capture_output=True, timeout=300)
    lines = proc.stdout.splitlines()
    if (proc.returncode or proc.stderr or len(lines) != (steps if trace else 0) + 2
            or lines[-1] != "PASS reliability" or not lines[-2].startswith("RESULT 33 ")
            or any(not line.startswith(f"STEP {i} ") for i, line in enumerate(lines[:-2], 1))):
        raise SystemExit(f"{label} failed ({proc.returncode})\n{proc.stdout[-1200:]}{proc.stderr}")
    return lines


def compare(args, trace):
    steps = 32 if trace else args.steps
    reference = None
    for stress in ([False, True] if trace else [False]):
        for compiled, binary in enumerate([args.interpreter, args.compiled]):
            result = run(binary, compiled, stress, args.seed, steps, trace)
            if reference is None:
                reference = result
            for expected, actual in zip_longest(reference, result):
                if expected != actual:
                    raise SystemExit(f"seed={args.seed} expected {expected!r}, got {actual!r}")
            print(result[-2], "OK", flush=True)


parser = argparse.ArgumentParser()
parser.add_argument("interpreter")
parser.add_argument("compiled")
parser.add_argument("mode", choices=["differential", "torture", "both"])
parser.add_argument("--seed", type=int, default=os.getenv("CLAIRE_TEST_SEED", "381"))
parser.add_argument("--steps", type=int, default=os.getenv("CLAIRE_TEST_STEPS", "100000"))
args = parser.parse_args()
if not 1 <= args.seed < 2147483647 or args.steps <= 0:
    parser.error("expected seed in 1..2147483646 and positive steps")
if args.mode != "differential":
    compare(args, False)
if args.mode != "torture":
    compare(args, True)
