#!/bin/sh
set -eu

build=${1:-build/linux-x86_64}
root=$(pwd)
case "$build" in
    /*) ;;
    *) build="$root/$build" ;;
esac
tmp=${TMPDIR:-/tmp}/umjunsik-linux-test.$$
mkdir -p "$tmp"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Integrated compilation must retain its ELF object and emit a static binary.
"$build/regalloc-selftest"
"$build/umjunsik" examples/hello.umm -o "$tmp/hello"
test "$("$tmp/hello")" = 'Hello, world!'
test -f "$tmp/hello.o"
file "$tmp/hello.o" | grep -q 'ELF 64-bit LSB relocatable, x86-64'
file "$tmp/hello" | grep -q 'ELF 64-bit LSB executable, x86-64'
readelf -r "$tmp/hello.o" | grep -q 'R_X86_64_PC32.*_variables - 4'
readelf -l "$tmp/hello" | grep -q 'LOAD'
test "$(readelf -h "$tmp/hello" | awk '/Entry point address:/ {print $4}')" = 0x401000
! readelf -l "$tmp/hello" | grep -q INTERP
! readelf -d "$tmp/hello" 2>/dev/null | grep -q NEEDED

# Match the reference CLI: one positional source, optional -o in either order,
# help/version switches, and no manual PGO switches.
mkdir "$tmp/default-driver" "$tmp/default-compiler"
(cd "$tmp/default-driver" && "$build/umjunsik" "$root/examples/hello.umm")
test -x "$tmp/default-driver/a.out"
test -f "$tmp/default-driver/a.out.o"
test -f "$tmp/default-driver/a.out.umpgo"
test "$("$tmp/default-driver/a.out")" = 'Hello, world!'
(cd "$tmp/default-compiler" && "$build/umjunsik-cc" "$root/examples/hello.umm")
test -f "$tmp/default-compiler/a.out.o"
test -f "$tmp/default-compiler/a.out.umpgo"
"$build/umjunsik" -o "$tmp/option-order" examples/hello.umm
test "$("$tmp/option-order")" = 'Hello, world!'
"$build/umjunsik" --help >"$tmp/help.stdout" 2>"$tmp/help.stderr"
grep -q '^사용법: umjunsik' "$tmp/help.stdout"
test ! -s "$tmp/help.stderr"
test "$("$build/umjunsik" --version)" = 'umjunsik-asm 2.0'
if "$build/umjunsik" examples/hello.umm --pgo "$tmp/obsolete.umpgo" \
    >"$tmp/obsolete.stdout" 2>"$tmp/obsolete.stderr"; then
    exit 1
fi
grep -q '^사용법:' "$tmp/obsolete.stderr"

# The split compiler and linker path must preserve input and arithmetic.
"$build/umjunsik-cc" examples/addition.umm -o "$tmp/addition.o"
"$build/umjunsik-ld" "$tmp/addition.o" -o "$tmp/addition"
test "$(printf '7 35\n' | "$tmp/addition")" = 42

# Fixed-point folding, branch DCE, dead stores, and unreachable code.
"$build/umjunsik" tests/programs/optimizer.umm -o "$tmp/optimizer"
test "$("$tmp/optimizer")" = 6

# Unknown input keeps the producer live while exercising native strength rules.
"$build/umjunsik" tests/programs/optimizer-strength.umm \
    -o "$tmp/optimizer-strength"
expected_strength=$(printf '56\n12\n-7\n0')
test "$(printf '7\n' | "$tmp/optimizer-strength")" = "$expected_strength"
objdump -d "$tmp/optimizer-strength.o" > "$tmp/optimizer-strength.dis"
grep -Eq 'shlq?[[:space:]]+\$0x3,%r(8|9|10|11)' "$tmp/optimizer-strength.dis"
grep -Eq 'addq?[[:space:]]+\$0x5,%r(8|9|10|11)' "$tmp/optimizer-strength.dis"
grep -Eq 'negq?[[:space:]]+%r(8|9|10|11)' "$tmp/optimizer-strength.dis"

# A READ in the second factor exercises generated call-site stack alignment.
"$build/umjunsik" tests/programs/call-alignment.umm -o "$tmp/call-alignment"
test "$(printf '6 7\n' | "$tmp/call-alignment")" = 42
objdump -d "$tmp/call-alignment.o" > "$tmp/call-alignment.dis"
grep -Eq 'subq?[[:space:]]+\$0x8,%rsp' "$tmp/call-alignment.dis"
grep -Eq 'addq?[[:space:]]+\$0x8,%rsp' "$tmp/call-alignment.dis"

# Five ABI-stable registers hold the hottest globals; remaining globals keep
# using the same data tape. Runtime calls between accesses test preservation.
"$build/umjunsik" tests/programs/regalloc.umm -o "$tmp/regalloc"
test "$(printf '1\n2\n3\n4\n5\n6\n7\n8\n' | "$tmp/regalloc")" = 12345678
objdump -d "$tmp/regalloc.o" > "$tmp/regalloc.dis"
grep -Eq 'xorq?[[:space:]]+%r12,%r12' "$tmp/regalloc.dis"
grep -Eq 'xorq?[[:space:]]+%rbp,%rbp' "$tmp/regalloc.dis"
grep -Eq 'movq?[[:space:]]+%r8,0x28\(%r15\)' "$tmp/regalloc.dis"
grep -Eq 'movq?[[:space:]]+0x38\(%r15\),%r8' "$tmp/regalloc.dis"

# Signed output, explicit status, tilde units, and full UTF-8 encoding.
"$build/umjunsik" tests/programs/math.umm -o "$tmp/math"
set +e
"$tmp/math" > "$tmp/math.out"
math_status=$?
set -e
test "$math_status" -eq 3
test "$(cat "$tmp/math.out")" = -18
"$build/umjunsik" tests/programs/oneline.umm -o "$tmp/oneline"
test "$("$tmp/oneline")" = 10
"$build/umjunsik" tests/programs/unicode.umm -o "$tmp/unicode"
test "$("$tmp/unicode")" = '엄🙂€'

# Invalid operations must include the original one-based source line.
if "$build/umjunsik-cc" tests/programs/invalid.umm -o "$tmp/invalid.o" \
    >"$tmp/invalid.stdout" 2>"$tmp/invalid.stderr"; then
    exit 1
fi
grep -q 'invalid.umm:2: 오류:' "$tmp/invalid.stderr"

# Generated code must record, accumulate, and automatically consume UMPGO.
"$build/umjunsik" examples/addition.umm -o "$tmp/template"
cp "$tmp/template.o" "$tmp/template-first.o"
test "$(wc -c < "$tmp/template.umpgo" | tr -d ' ')" = 112
test "$(dd if="$tmp/template.umpgo" bs=1 count=7 2>/dev/null)" = UMPGO64
test "$(od -An -tu4 -j8 -N4 "$tmp/template.umpgo" | tr -d ' \n')" -eq 2
i=0
while test "$i" -lt 5; do
    count=$(od -An -tu8 -j$((40 + 16 * i)) -N8 "$tmp/template.umpgo" | tr -d ' \n')
    test "$count" -eq 0
    i=$((i + 1))
done
test "$(printf '100 1\n' | "$tmp/template")" = 101
nonzero=0
i=0
while test "$i" -lt 5; do
    count=$(od -An -tu8 -j$((40 + 16 * i)) -N8 "$tmp/template.umpgo" | tr -d ' \n')
    test "$count" -gt 0 && nonzero=1
    i=$((i + 1))
done
test "$nonzero" -eq 1
cp "$tmp/template.umpgo" "$tmp/template-after-run.umpgo"
"$build/umjunsik" examples/addition.umm -o "$tmp/template"
cmp "$tmp/template-after-run.umpgo" "$tmp/template.umpgo"
! cmp -s "$tmp/template-first.o" "$tmp/template.o"
test "$(printf '2 3\n' | "$tmp/template")" = 5
! cmp -s "$tmp/template-after-run.umpgo" "$tmp/template.umpgo"

# More than 4096 optimized IR instructions must use a stable, uninstrumented
# zero-record profile rather than silently skipping the requested template.
{
    printf '%s\n' '어떻게'
    i=0
    while test "$i" -lt 2049; do
        printf '%s\n' '식식?!'
        i=$((i + 1))
    done
    printf '%s\n' '화이팅!' '이 사람이름이냐ㅋㅋ'
} > "$tmp/oversize.umm"
"$build/umjunsik" "$tmp/oversize.umm" -o "$tmp/oversize"
test "$(wc -c < "$tmp/oversize.umpgo" | tr -d ' ')" = 32
test "$(dd if="$tmp/oversize.umpgo" bs=1 count=7 2>/dev/null)" = UMPGO64
test "$(od -An -tu4 -j24 -N4 "$tmp/oversize.umpgo" | tr -d ' \n')" -eq 0
yes 0 | head -n 2049 | "$tmp/oversize" >/dev/null
cp "$tmp/oversize.umpgo" "$tmp/oversize-before.umpgo"
"$build/umjunsik" "$tmp/oversize.umm" -o "$tmp/oversize"
cmp "$tmp/oversize-before.umpgo" "$tmp/oversize.umpgo"

# Relative output paths are bound to the compilation directory.
mkdir "$tmp/pgo-relative"
(cd "$tmp/pgo-relative" && "$build/umjunsik" "$root/examples/addition.umm" -o app)
cp "$tmp/pgo-relative/app.umpgo" "$tmp/pgo-relative-before.umpgo"
(cd / && printf '3\n4\n' | "$tmp/pgo-relative/app" >/dev/null)
! cmp -s "$tmp/pgo-relative-before.umpgo" "$tmp/pgo-relative/app.umpgo"

# Any profile identity or schema mismatch is a hard compilation error.
cp "$tmp/template.umpgo" "$tmp/reject.umpgo"
printf X | dd of="$tmp/reject.umpgo" bs=1 seek=0 conv=notrunc 2>/dev/null
if "$build/umjunsik-cc" examples/addition.umm -o "$tmp/reject.o" \
    >"$tmp/reject.stdout" 2>"$tmp/reject.stderr"; then
    exit 1
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$tmp/reject.stderr"

# UMPGO v1 is intentionally incompatible with the canonical v2 identity.
cp "$tmp/template.umpgo" "$tmp/v1.umpgo"
printf '\001\000\000\000' | dd of="$tmp/v1.umpgo" bs=1 seek=8 conv=notrunc 2>/dev/null
if "$build/umjunsik-cc" examples/addition.umm -o "$tmp/v1.o" \
    >"$tmp/v1.stdout" 2>"$tmp/v1.stderr"; then
    exit 1
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$tmp/v1.stderr"

# Equal CFG shape is insufficient: canonical optimized IR operands bind a
# profile to its actual program. These programs differ only in a loop constant.
"$build/umjunsik" "$root/tests/fixtures/profile-alias-a.umm" -o "$tmp/alias-first"
"$build/umjunsik" "$root/tests/fixtures/profile-alias-b.umm" -o "$tmp/alias-second"
alias_fp_first=$(od -An -tx8 -j16 -N8 "$tmp/alias-first.umpgo" | tr -d ' \n')
alias_fp_second=$(od -An -tx8 -j16 -N8 "$tmp/alias-second.umpgo" | tr -d ' \n')
test "$alias_fp_first" != "$alias_fp_second"
cp "$tmp/alias-first.umpgo" "$tmp/alias-reject.umpgo"
cp "$tmp/alias-reject.umpgo" "$tmp/alias-before.umpgo"
if "$build/umjunsik-cc" "$root/tests/fixtures/profile-alias-b.umm" -o "$tmp/alias-reject.o" \
    >"$tmp/alias-reject.stdout" 2>"$tmp/alias-reject.stderr"; then
    exit 1
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$tmp/alias-reject.stderr"
cmp "$tmp/alias-before.umpgo" "$tmp/alias-reject.umpgo"

# The linker must reject an object whose ELF magic is not intact.
cp "$tmp/addition.o" "$tmp/bad.o"
printf X | dd of="$tmp/bad.o" bs=1 seek=0 conv=notrunc 2>/dev/null
if "$build/umjunsik-ld" "$tmp/bad.o" -o "$tmp/reject" \
    >"$tmp/link-reject.stdout" 2>"$tmp/link-reject.stderr"; then
    exit 1
fi
grep -q 'x86-64 ELF 오브젝트가 올바르지 않거나' "$tmp/link-reject.stderr"

# Every command-line usage diagnostic must be Korean.
if "$build/umjunsik" >"$tmp/usage.stdout" 2>"$tmp/usage.stderr"; then
    exit 1
fi
grep -q '^사용법:' "$tmp/usage.stderr"
if "$build/umjunsik-cc" >"$tmp/cc-usage.stdout" 2>"$tmp/cc-usage.stderr"; then
    exit 1
fi
grep -q '^사용법:' "$tmp/cc-usage.stderr"
if "$build/umjunsik-ld" >"$tmp/ld-usage.stdout" 2>"$tmp/ld-usage.stderr"; then
    exit 1
fi
grep -q '^사용법:' "$tmp/ld-usage.stderr"

# The certificate solver must cover every SCC edge and run all eight starts.
# It also asserts certificate/candidate diversity and a hard whole-solver
# operation budget; the wall-clock limit catches accidental budget bypasses.
timeout 2s "$build/layout-f23-selftest"

for tool in "$build/umjunsik" "$build/umjunsik-cc" "$build/umjunsik-ld"; do
    test -z "$(nm -u "$tool")"
    ! readelf -d "$tool" 2>/dev/null | grep -q NEEDED
done

printf '%s\n' 'linux x86-64 tests: ok'
