#!/bin/sh
set -eu

build=${1:-build/windows-x86_64}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=build/windows-test.$$
rm -rf "$tmp"
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

case $(uname -s) in
    MINGW*|MSYS*|CYGWIN*)
        run() { "$@"; }
        ;;
    *)
        run() { WINEDEBUG=-all wine "$@"; }
        ;;
esac

driver="$root/$build/umjunsik.exe"
compiler="$root/$build/umjunsik-cc.exe"
linker="$root/$build/umjunsik-ld.exe"
selftest="$root/$build/layout-f23-selftest.exe"
regalloc_selftest="$root/$build/regalloc-selftest.exe"

run "$regalloc_selftest"

run "$driver" examples/hello.umm -o "$tmp/hello.exe"
test -f "$tmp/hello.exe.o"
test -f "$tmp/hello.exe.umpgo"
test "$(run "$tmp/hello.exe")" = 'Hello, world!'

objdump_tool=${COFF_OBJDUMP:-x86_64-w64-mingw32-objdump}
"$objdump_tool" -r "$tmp/hello.exe.o" | grep -q 'IMAGE_REL_AMD64_REL32.*_variables'
"$objdump_tool" -p "$tmp/hello.exe" | grep -q 'PE32+'
"$objdump_tool" -p "$tmp/hello.exe" | grep -q 'KERNEL32.dll'

run "$compiler" examples/hello.umm -o "$tmp/separate.o"
run "$linker" "$tmp/separate.o" -o "$tmp/separate.exe"
test "$(run "$tmp/separate.exe")" = 'Hello, world!'

run "$driver" examples/addition.umm -o "$tmp/addition.exe"
test "$(printf '2\n3\n' | run "$tmp/addition.exe")" = '5'
cp "$tmp/addition.exe.umpgo" "$tmp/pgo-before.umpgo"
printf '4\n5\n' | run "$tmp/addition.exe" >/dev/null
! cmp -s "$tmp/pgo-before.umpgo" "$tmp/addition.exe.umpgo"
cp "$tmp/addition.exe.umpgo" "$tmp/pgo-collected.umpgo"
run "$driver" examples/addition.umm -o "$tmp/addition.exe"
cmp "$tmp/pgo-collected.umpgo" "$tmp/addition.exe.umpgo"
test "$(printf '6\n7\n' | run "$tmp/addition.exe")" = '13'

# Generated PE entry code aligns the incoming stack before runtime calls, and
# promoted globals remain live across Win32-backed input/output routines.
run "$driver" tests/programs/regalloc.umm -o "$tmp/regalloc.exe"
test "$(printf '1\n2\n3\n4\n5\n6\n7\n8\n' | run "$tmp/regalloc.exe")" = '12345678'
"$objdump_tool" -d "$tmp/regalloc.exe.o" >"$tmp/regalloc.dis"
grep -Eq 'andq?[[:space:]]+\$0xfffffffffffffff0,%rsp' "$tmp/regalloc.dis"
grep -Eq 'xorq?[[:space:]]+%r12,%r12' "$tmp/regalloc.dis"
grep -Eq 'xorq?[[:space:]]+%rbp,%rbp' "$tmp/regalloc.dis"
grep -Eq 'movq?[[:space:]]+%r8,0x28\(%r15\)' "$tmp/regalloc.dis"

run "$driver" tests/programs/unicode.umm -o "$tmp/unicode.exe"
test "$(run "$tmp/unicode.exe")" = '엄🙂€'
run "$driver" tests/programs/math.umm -o "$tmp/math.exe"
set +e
math_output=$(run "$tmp/math.exe")
math_status=$?
set -e
test "$math_output" = '-18'
test "$math_status" -eq 3

run "$driver" tests/fixtures/profile-alias-a.umm -o "$tmp/alias-a.exe"
run "$driver" tests/fixtures/profile-alias-b.umm -o "$tmp/alias-b.exe"
fp_a=$(od -An -tx8 -j16 -N8 "$tmp/alias-a.exe.umpgo" | tr -d ' \n')
fp_b=$(od -An -tx8 -j16 -N8 "$tmp/alias-b.exe.umpgo" | tr -d ' \n')
test "$fp_a" != "$fp_b"
cp "$tmp/alias-a.exe.umpgo" "$tmp/alias-reject.umpgo"
if run "$compiler" tests/fixtures/profile-alias-b.umm -o "$tmp/alias-reject.o" \
    >"$tmp/reject.stdout" 2>"$tmp/reject.stderr"; then
    exit 1
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$tmp/reject.stderr"

run "$selftest"
run "$driver" --help | grep -q '사용법:'
run "$driver" --version | grep -q 'umjunsik-asm 2.0'

printf '%s\n' 'windows x86-64 tests: ok'
