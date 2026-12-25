#!/bin/sh
# Run after make tmpclaire2. Only instrument Kernel.cpp.
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
cxx=${CXX:-g++}
flags="-Iinclude -Wno-write-strings -g -fno-omit-frame-pointer"
case ${1:-all} in
  signals)
    "$cxx" $flags -Dmain=claire_console_main -c console/clConsole.cpp -o "$build/console.o"
    "$cxx" $flags tests/signals.cpp "$build/console.o" csrc/*.o -ledit -o "$build/signals"
    "$build/signals"
    ;;
  all|interrupts|pressure)
    claire=$(command -v "${CLAIRE:-claire}")
    case "$claire" in /*) ;; *) claire="$PWD/$claire" ;; esac
    driver="$PWD/tests"
    mkdir "$build/ClaireTests"
    cp tests/ClaireTests/*.cl "$build/ClaireTests/"
    cd "$build/ClaireTests"
    "$claire" -cm
    set -- "${1:-all}" */ClaireTests
    test "$#" -eq 2 && test -x "$2" || exit 1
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
