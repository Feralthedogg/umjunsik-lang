#!/bin/sh
set -eu

build=${1:-build/openbsd-x86_64}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$build" in
    /*) ;;
    *) build="$root/$build" ;;
esac
tmp=${TMPDIR:-/tmp}/umjunsik-openbsd-test.$$
rm -rf "$tmp"
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

driver="$build/umjunsik"
compiler="$build/umjunsik-cc"
linker="$build/umjunsik-ld"
selftest="$build/layout-f23-selftest"
regalloc_selftest="$build/regalloc-selftest"

"$regalloc_selftest"

"$driver" examples/hello.umm -o "$tmp/hello"
test "$("$tmp/hello")" = 'Hello, world!'
readelf -S "$tmp/hello.o" | grep -q '\.openbsd.syscalls'
readelf -r "$tmp/hello.o" | grep -q 'R_X86_64_32.*_start'
readelf -h "$tmp/hello" | grep -q 'UNIX - OpenBSD'
readelf -l "$tmp/hello" | grep -Eq 'OPENBSD_SYSCALLS|LOOS.*65a3dbe9'
! readelf -l "$tmp/hello" | grep -q INTERP
! readelf -d "$tmp/hello" 2>/dev/null | grep -q NEEDED

"$compiler" examples/hello.umm -o "$tmp/separate.o"
"$linker" "$tmp/separate.o" -o "$tmp/separate"
test "$("$tmp/separate")" = 'Hello, world!'

"$driver" examples/addition.umm -o "$tmp/addition"
test "$(printf '2\n3\n' | "$tmp/addition")" = '5'
cp "$tmp/addition.umpgo" "$tmp/pgo-before.umpgo"
printf '4\n5\n' | "$tmp/addition" >/dev/null
! cmp -s "$tmp/pgo-before.umpgo" "$tmp/addition.umpgo"
cp "$tmp/addition.umpgo" "$tmp/pgo-collected.umpgo"
"$driver" examples/addition.umm -o "$tmp/addition"
cmp "$tmp/pgo-collected.umpgo" "$tmp/addition.umpgo"

"$driver" tests/programs/regalloc.umm -o "$tmp/regalloc"
test "$(printf '1\n2\n3\n4\n5\n6\n7\n8\n' | "$tmp/regalloc")" = '12345678'

"$driver" tests/programs/unicode.umm -o "$tmp/unicode"
test "$("$tmp/unicode")" = '엄🙂€'
"$driver" tests/programs/math.umm -o "$tmp/math"
set +e
math_output=$("$tmp/math")
math_status=$?
set -e
test "$math_output" = '-18'
test "$math_status" -eq 3

"$driver" tests/fixtures/profile-alias-a.umm -o "$tmp/alias-a"
"$driver" tests/fixtures/profile-alias-b.umm -o "$tmp/alias-b"
fp_a=$(od -An -tx8 -j16 -N8 "$tmp/alias-a.umpgo" | tr -d ' \n')
fp_b=$(od -An -tx8 -j16 -N8 "$tmp/alias-b.umpgo" | tr -d ' \n')
test "$fp_a" != "$fp_b"
cp "$tmp/alias-a.umpgo" "$tmp/alias-reject.umpgo"
if "$compiler" tests/fixtures/profile-alias-b.umm -o "$tmp/alias-reject.o" \
    >"$tmp/reject.stdout" 2>"$tmp/reject.stderr"; then
    exit 1
fi
grep -q '오류: UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$tmp/reject.stderr"

"$selftest"
"$driver" --help | grep -q '사용법:'
"$driver" --version | grep -q 'umjunsik-asm 2.0'

printf '%s\n' 'openbsd amd64 tests: ok'
