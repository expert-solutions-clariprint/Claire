# XL Claire 3.8.0

Reliability and hardening release for the Claire / XL Claire runtime and compiler.

## Highlights

- **GC and memory safety**
  - Stabilized the GC mark worklist and `gcStack` handling.
  - Fixed `ERROR_FREE` and handler cleanup.
  - Deferred freeable callbacks outside the sweep phase and fixed freeable marking.
  - Fixed `kill!` / `kill()` deallocation and symbol-table removal; bounded symbol-table probing.
  - Hardened allocator, string, buffer and copy routines.

- **I/O and serialization**
  - Retried descriptor/socket I/O and `select`/`sleep` on `EINTR`.
  - Bounded buffers and string operations across ports and the reader.
  - Fixed 64-bit integer serialization and hardened `unserialize` (bounded reads, system class/global checks).
  - Restored reader and option state on errors.

- **Compiler**
  - Fixed `stat_construct` GC protection generation.
  - Fixed lexical variable shadowing and generated C++ names.
  - Hardened string/comment escaping and C++ keyword handling.
  - Fixed method resolution (`restriction!`), `Printf` interpreted execution and several compiler edge cases.

- **Build, documentation and toolchain**
  - Added Makefile/header/meta dependencies for reliable rebuilds.
  - Made generated API documentation anchors deterministic and validated links.
  - Removed obsolete kernel copies and stale release files.
  - Documented dangerous APIs (`shell`, `popen`, `externC`, `unserialize`, `kill!`, raw pointers).
  - Removed deprecated `register` storage specifier for C++17 cleanliness.

- **Audit**
  - `AUDIT_CLAIRE.md` now records remediation status and validation results.
  - Validated on macOS arm64 and Linux x86_64.

## Validation

- Full bootstrap `stable2/claire -> tmpclaire1 -> tmpclaire2`.
- `-gcstress` allocation loops, `kill(0)` rejection, 64-bit serialization round-trip.
- Compiler shadowing regression checked in generated C++.
- Deterministic `-apidoc` generation and link validation.
- Package build and smoke tests for `xlclaire-v3.8.0`.

## Known limitations

- `kernel/Kernel.cpp` remains a single compilation unit (monolith).
- `longjmp`-based error handling is kept in this release.
- `stable2` remains the historical bootstrap snapshot (3.5.0).
- No dedicated automated test suite/CI is added in this release; targeted validation commands are documented in `AUDIT_CLAIRE.md`.

**Full Changelog**: https://github.com/expert-solutions-clariprint/Claire/compare/v3.7.8...v3.8.0
