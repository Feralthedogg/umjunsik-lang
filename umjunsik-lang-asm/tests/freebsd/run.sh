#!/bin/sh
set -eu

build=${1:-build/freebsd-x86_64}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=${TMPDIR:-/tmp}/umjunsik-freebsd-test.$$
rm -rf "$tmp"
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

driver="$root/$build/umjunsik"
compiler="$root/$build/umjunsik-cc"
linker="$root/$build/umjunsik-ld"
selftest="$root/$build/layout-f23-selftest"
regalloc_selftest="$root/$build/regalloc-selftest"

"$regalloc_selftest"

"$driver" examples/hello.umm -o "$tmp/hello"
file "$tmp/hello.o" | grep -q 'ELF 64-bit LSB relocatable, x86-64.*FreeBSD'
file "$tmp/hello" | grep -q 'ELF 64-bit LSB executable, x86-64.*FreeBSD'
test "$("$tmp/hello")" = 'Hello, world!'
elfdump -e "$tmp/hello" | grep -q ELFOSABI_FREEBSD
! elfdump -p "$tmp/hello" | grep -q PT_INTERP
! elfdump -d "$tmp/hello" | grep -q NEEDED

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

printf '%s\n' 'freebsd amd64 tests: ok'
