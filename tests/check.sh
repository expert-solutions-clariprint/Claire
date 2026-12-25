#!/bin/sh
# Run make tmpclaire2 before the native and instrumented suites.
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
build=$(cd "$build" && pwd)
trap 'rm -rf "$build"' EXIT
cxx=${CXX:-g++}
flags="-Iinclude -Wno-write-strings -g -fno-omit-frame-pointer"
case ${1:-all} in
  signals)
    "$cxx" $flags -Dmain=claire_console_main -c console/clConsole.cpp -o "$build/console.o"
    "$cxx" $flags tests/signals.cpp "$build/console.o" csrc/*.o -ledit -o "$build/signals"
    "$build/signals"
    ;;
  full|sanitizers)
    status=0
    if [ "$1" = full ]; then
      set -- all torture differential signals address undefined full-address full-undefined
    else
      set -- full-address full-undefined
    fi
    for suite in "$@"; do
      echo "=== $suite ==="
      sh tests/check.sh "$suite" || { echo "FAILED $suite" >&2; status=1; }
    done
    exit "$status"
    ;;
  full-address|full-undefined)
    sh tests/instrument.sh "${1#full-}" "$build"
    driver="$PWD/tests"
    cd "$build/ClaireTests"
    set -- "$build"/local/claire/claire-*/*/bin/claire */ClaireTests
    test "$#" -eq 2 && test -x "$1" && test -x "$2" || exit 1
    python3 "$driver/pressure.py" "$1" "$2"
    python3 "$driver/interrupt.py" "$1" --compiled "$2" --stress-ready-timeout 60
    python3 "$driver/differential.py" "$1" "$2" both
    ;;
  all|interrupts|pressure|torture|differential)
    claire=$(command -v "${CLAIRE:-claire}")
    case "$claire" in /*) ;; *) claire="$PWD/$claire" ;; esac
    driver="$PWD/tests"
    mkdir "$build/ClaireTests"
    cp tests/ClaireTests/*.cl "$build/ClaireTests/"
    cd "$build/ClaireTests"
    case ${1:-all} in
      torture|differential) export CLAIRE_RELIABILITY=1 ;;
    esac
    "$claire" -cm
    set -- "${1:-all}" */ClaireTests
    test "$#" -eq 2 && test -x "$2" || exit 1
    case $1 in
      torture|differential) python3 "$driver/differential.py" "$claire" "$2" "$1"; exit 0 ;;
    esac
    if [ "$1" != interrupts ]; then
      python3 "$driver/pressure.py" "$claire" "$2"
    fi
    if [ "$1" = pressure ]; then exit 0; fi
    if [ "$1" = interrupts ]; then
      python3 "$driver/interrupt.py" "$claire" --compiled "$2" --interrupts-only
    else
      python3 "$driver/interrupt.py" "$claire" --compiled "$2"
    fi
    ;;
  address|undefined)
    "$cxx" $flags -fsanitize="$1" -fno-sanitize-recover=all kernel/Kernel.cpp console/clConsole.o csrc/*.o -ledit -o "$build/claire"
    cd tests/ClaireTests
    python3 ../pressure.py "$build/claire"
    # Instrumented kernels take longer to load ClaireTests under -gcstress.
    python3 ../interrupt.py "$build/claire" --stress-ready-timeout 60
    ;;
  *) exit 2 ;;
esac
