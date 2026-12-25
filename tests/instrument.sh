#!/bin/sh
# Build a private release. The generated makefiles also call the C++ driver,
# so use the same wrapper for the runtime, compiler and generated test module.
set -eu
kind=$1
work=$2
mkdir -p "$work/dist/docs" "$work/dist/csrc" "$work/bin" "$work/local" "$work/ClaireTests"
cp -R include "$work/dist/"
cp csrc/*.cpp kernel/Kernel.cpp console/*.cpp "$work/dist/csrc/"
cp csrc/claire-s.cpp "$work/dist/csrc/sclaire-s.cpp"
for module in Optimize Generate; do
  cp "csrc/$module.cpp" "$work/dist/csrc/$module.cpp.in"
done
cp release/Makefile.in.unix "$work/dist/Makefile.unix.in"
cp release/Makefile.in.mvs "$work/dist/Makefile.mvs.in"
cp release/configure release/init.cl release/install.cl release/ccmain.cl "$work/dist/"
cp tests/ClaireTests/*.cl "$work/ClaireTests/"
TEST_CXX=$(command -v "${CXX:-g++}")
export TEST_CXX
export TEST_SANITIZER=$kind
cat >"$work/bin/g++" <<'DRIVER'
#!/bin/sh
exec "$TEST_CXX" -g -fno-omit-frame-pointer -fsanitize="$TEST_SANITIZER" -fno-sanitize-recover=all "$@"
DRIVER
chmod +x "$work/bin/g++"
cd "$work/dist"
CXX=g++ ./configure --prefix="$work/local"
export PATH="$work/bin:$PATH"
make -j4
CLAIRE_INSTALL=1 make install
set -- "$work"/local/claire/claire-*/*/bin/claire
test "$#" = 1 && test -x "$1" || exit 1
cd "$work/ClaireTests"
CLAIRE_RELIABILITY=1 "$1" -cm
