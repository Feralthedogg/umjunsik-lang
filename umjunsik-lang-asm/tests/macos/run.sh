#!/bin/sh
set -eu

BUILD=${1:-build/macos-arm64}
ROOT=$(pwd)
case "$BUILD" in
    /*) ;;
    *) BUILD="$(pwd)/$BUILD" ;;
esac

DRIVER="$BUILD/umjunsik"
COMPILER="$BUILD/umjunsik-cc"
LINKER="$BUILD/umjunsik-ld"
LAYOUT_SELFTEST="$BUILD/layout-f23-selftest"
REGALLOC_SELFTEST="$BUILD/regalloc-selftest"
TEMP=$(mktemp -d "${TMPDIR:-/tmp}/umjunsik-arm.XXXXXX")
trap 'rm -rf "$TEMP"' EXIT HUP INT TERM

fail() {
    echo "테스트 실패: $1" >&2
    exit 1
}

# The assembly-only late-layout harness verifies block/edge identity, the
# built-in exact 2-of-8 certificate, and original-score non-regression.
"$LAYOUT_SELFTEST" || fail "F23 배치 인증 자체 테스트에 실패했습니다."
"$REGALLOC_SELFTEST" || fail "PGO 전역 레지스터 할당 자체 테스트에 실패했습니다."

# Both bounded-layout cutoffs must remain successful compiler integration
# paths. They publish a zero-edge template, validate it on a second call, and
# return the original IR with no partially installed PGO markers.
LIMIT_IR_PROFILE="$TEMP/layout-limit-ir.umpgo"
LIMIT_BLOCK_PROFILE="$TEMP/layout-limit-blocks.umpgo"
{
    printf '%s\n' \
        '.include "constants.inc"' \
        '.include "um_ir.inc"' \
        '.section __TEXT,__text,regular,pure_instructions' \
        '.p2align 2' \
        '.globl _start' \
        '.extern _um_layout_f23' \
        '_start:' \
        '    LOAD_ADDR x0, Llarge_ir' \
        '    mov x1, #4097' \
        '    mov x2, #0' \
        '    mov x3, #0' \
        '    mov x4, #0' \
        '    LOAD_ADDR x5, Llarge_path' \
        '    bl _um_layout_f23' \
        '    cbnz x2, Lfail' \
        '    LOAD_ADDR x9, Llarge_ir' \
        '    cmp x0, x9' \
        '    b.ne Lfail' \
        '    LOAD_ADDR x0, Llarge_ir' \
        '    mov x1, #4097' \
        '    mov x2, #0' \
        '    mov x3, #0' \
        '    LOAD_ADDR x4, Llarge_path' \
        '    mov x5, #0' \
        '    bl _um_layout_f23' \
        '    cbnz x2, Lfail' \
        '    LOAD_ADDR x0, Lblocks_ir' \
        '    mov x1, #129' \
        '    mov x2, #0' \
        '    mov x3, #0' \
        '    mov x4, #0' \
        '    LOAD_ADDR x5, Lblocks_path' \
        '    bl _um_layout_f23' \
        '    cbnz x2, Lfail' \
        '    LOAD_ADDR x9, Lblocks_ir' \
        '    cmp x0, x9' \
        '    b.ne Lfail' \
        '    LOAD_ADDR x0, Lblocks_ir' \
        '    mov x1, #129' \
        '    mov x2, #0' \
        '    mov x3, #0' \
        '    LOAD_ADDR x4, Lblocks_path' \
        '    mov x5, #0' \
        '    bl _um_layout_f23' \
        '    cbnz x2, Lfail' \
        '    mov x0, #0' \
        '    b Lexit' \
        'Lfail:' \
        '    mov x0, #1' \
        'Lexit:' \
        '    mov x16, #SYS_EXIT' \
        '    svc #0x80' \
        '    brk #0' \
        '.section __TEXT,__const'
    printf 'Llarge_path: .asciz "%s"\n' "$LIMIT_IR_PROFILE"
    printf 'Lblocks_path: .asciz "%s"\n' "$LIMIT_BLOCK_PROFILE"
    printf '%s\n' \
        '.section __DATA,__data' \
        '.p2align 3' \
        'Llarge_ir: .zero 131104' \
        'Lblocks_ir:' \
        '    .rept 128' \
        '    .long UMIR_SKIP_NONZERO, 1' \
        '    .quad 0, 0, 0' \
        '    .endr' \
        '    .long UMIR_EXIT, 129' \
        '    .quad 0, 0, 0'
} | xcrun clang -arch arm64 -I "$ROOT/src/arm/macos" -x assembler -c \
        -o "$TEMP/layout-limit.o" -
xcrun ld -arch arm64 -syslibroot "$(xcrun --sdk macosx --show-sdk-path)" \
    -e _start -o "$TEMP/layout-limit-test" "$TEMP/layout-limit.o" \
    "$BUILD/layout_f23.o" "$BUILD/common.o" -lSystem
"$TEMP/layout-limit-test" || fail "oversize F23 fallback이 PGO 템플릿을 보존하지 못했습니다."
for PROFILE in "$LIMIT_IR_PROFILE" "$LIMIT_BLOCK_PROFILE"; do
    [ "$(wc -c <"$PROFILE" | tr -d ' ')" -eq 32 ] || \
        fail "oversize F23 fallback 템플릿 크기가 올바르지 않습니다."
    PROFILE_EDGES=$(od -An -tu4 -j24 -N4 "$PROFILE" | tr -d ' \n')
    [ "$PROFILE_EDGES" -eq 0 ] || fail "oversize F23 fallback이 edge를 계측했습니다."
done

# A generated executable records edge counts without an external profiler.
"$DRIVER" examples/addition.umm -o "$TEMP/pgo-base"
[ -f "$TEMP/pgo-base.umpgo" ] || fail "PGO 사이드카가 자동 생성되지 않았습니다."
cp "$TEMP/pgo-base.o" "$TEMP/pgo-first.o"
PGO_MAGIC=$(od -An -tx1 -N8 "$TEMP/pgo-base.umpgo" | tr -d ' \n')
[ "$PGO_MAGIC" = "554d50474f363400" ] || fail "PGO 템플릿 magic이 다릅니다."
PGO_VERSION=$(od -An -tu4 -j8 -N4 "$TEMP/pgo-base.umpgo" | tr -d ' \n')
[ "$PGO_VERSION" -eq 2 ] || fail "PGO 템플릿이 UMPGO v2가 아닙니다."
PGO_EDGES=$(od -An -tu4 -j24 -N4 "$TEMP/pgo-base.umpgo" | tr -d ' \n')
[ "$PGO_EDGES" -eq 5 ] || fail "PGO 템플릿 edge 수가 다릅니다."
PGO_INDEX=0
while [ "$PGO_INDEX" -lt "$PGO_EDGES" ]; do
    PGO_OFFSET=$((40 + 16 * PGO_INDEX))
    PGO_COUNT=$(od -An -tu8 -j"$PGO_OFFSET" -N8 "$TEMP/pgo-base.umpgo" | tr -d ' \n')
    [ "$PGO_COUNT" -eq 0 ] || fail "최초 PGO 카운터가 0이 아닙니다."
    PGO_INDEX=$((PGO_INDEX + 1))
done
[ "$(printf '100\n1\n' | "$TEMP/pgo-base")" = "101" ] || fail "계측 실행이 프로그램 의미를 바꿨습니다."
PGO_NONZERO=0
PGO_INDEX=0
while [ "$PGO_INDEX" -lt "$PGO_EDGES" ]; do
    PGO_OFFSET=$((40 + 16 * PGO_INDEX))
    PGO_COUNT=$(od -An -tu8 -j"$PGO_OFFSET" -N8 "$TEMP/pgo-base.umpgo" | tr -d ' \n')
    [ "$PGO_COUNT" -gt 0 ] && PGO_NONZERO=1
    PGO_INDEX=$((PGO_INDEX + 1))
done
[ "$PGO_NONZERO" -eq 1 ] || fail "실행이 PGO edge 카운터를 기록하지 않았습니다."
cp "$TEMP/pgo-base.umpgo" "$TEMP/pgo-after-run.umpgo"
"$DRIVER" examples/addition.umm -o "$TEMP/pgo-base"
cmp "$TEMP/pgo-after-run.umpgo" "$TEMP/pgo-base.umpgo" || fail "재컴파일이 수집한 PGO를 덮어썼습니다."
cmp -s "$TEMP/pgo-first.o" "$TEMP/pgo-base.o" && fail "수집한 PGO가 블록 배치에 반영되지 않았습니다."
[ "$(printf '2\n3\n' | "$TEMP/pgo-base")" = "5" ] || fail "PGO 재컴파일이 프로그램 의미를 바꿨습니다."
cmp -s "$TEMP/pgo-after-run.umpgo" "$TEMP/pgo-base.umpgo" && fail "반복 실행의 PGO 카운터가 누적되지 않았습니다."

# Relative output paths are bound to the compilation directory.
mkdir "$TEMP/pgo-relative"
(cd "$TEMP/pgo-relative" && "$DRIVER" "$ROOT/examples/addition.umm" -o app)
cp "$TEMP/pgo-relative/app.umpgo" "$TEMP/pgo-relative-before.umpgo"
(cd / && printf '3\n4\n' | "$TEMP/pgo-relative/app" >/dev/null)
cmp -s "$TEMP/pgo-relative-before.umpgo" "$TEMP/pgo-relative/app.umpgo" && fail "다른 작업 디렉터리의 실행이 PGO를 기록하지 않았습니다."

cp "$TEMP/pgo-base.umpgo" "$TEMP/pgo-mismatch.umpgo"
if "$COMPILER" tests/programs/optimizer.umm -o "$TEMP/pgo-mismatch.o" 2>"$TEMP/pgo-mismatch.err"; then
    fail "다른 CFG의 PGO 프로필을 허용했습니다."
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$TEMP/pgo-mismatch.err" || fail "PGO 불일치 진단이 예상과 다릅니다."

# UMPGO v1 is intentionally incompatible with the canonical v2 identity.
cp "$TEMP/pgo-base.umpgo" "$TEMP/pgo-v1.umpgo"
printf '\001\000\000\000' | dd of="$TEMP/pgo-v1.umpgo" bs=1 seek=8 conv=notrunc 2>/dev/null
if "$COMPILER" examples/addition.umm -o "$TEMP/pgo-v1.o" 2>"$TEMP/pgo-v1.err"; then
    fail "UMPGO v1 프로필을 허용했습니다."
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$TEMP/pgo-v1.err" || fail "UMPGO v1 거부 진단이 예상과 다릅니다."

# Equal CFG shape is insufficient: canonical optimized IR operands bind a
# profile to its actual program. These programs differ only in a loop constant.
"$DRIVER" "$ROOT/tests/fixtures/profile-alias-a.umm" -o "$TEMP/pgo-alias-first"
"$DRIVER" "$ROOT/tests/fixtures/profile-alias-b.umm" -o "$TEMP/pgo-alias-second"
ALIAS_FP_FIRST=$(od -An -tx8 -j16 -N8 "$TEMP/pgo-alias-first.umpgo" | tr -d ' \n')
ALIAS_FP_SECOND=$(od -An -tx8 -j16 -N8 "$TEMP/pgo-alias-second.umpgo" | tr -d ' \n')
[ "$ALIAS_FP_FIRST" != "$ALIAS_FP_SECOND" ] || fail "서로 다른 optimized IR이 같은 fingerprint를 가집니다."
cp "$TEMP/pgo-alias-first.umpgo" "$TEMP/pgo-alias-reject.umpgo"
cp "$TEMP/pgo-alias-reject.umpgo" "$TEMP/pgo-alias-before.umpgo"
if "$COMPILER" "$ROOT/tests/fixtures/profile-alias-b.umm" -o "$TEMP/pgo-alias-reject.o" 2>"$TEMP/pgo-alias-reject.err"; then
    fail "다른 프로그램의 구조적으로 같은 PGO 프로필을 허용했습니다."
fi
grep -q 'UMPGO 프로필이 올바르지 않거나 호환되지 않습니다' "$TEMP/pgo-alias-reject.err" || fail "IR fingerprint 불일치 진단이 예상과 다릅니다."
cmp "$TEMP/pgo-alias-before.umpgo" "$TEMP/pgo-alias-reject.umpgo" || fail "거부한 profile을 변경했습니다."

# The integrated driver must retain both the object and executable outputs.
"$DRIVER" examples/hello.umm -o "$TEMP/hello"
[ -f "$TEMP/hello.o" ] || fail "드라이버가 hello.o를 만들지 않았습니다."
[ -x "$TEMP/hello" ] || fail "드라이버가 실행 파일을 만들지 않았습니다."
[ "$("$TEMP/hello")" = "Hello, world!" ] || fail "Hello World 출력이 다릅니다."

# Match the reference CLI: one positional source, optional -o in either order,
# help/version switches, and no manual PGO switches.
mkdir "$TEMP/default-driver" "$TEMP/default-compiler"
(cd "$TEMP/default-driver" && "$DRIVER" "$ROOT/examples/hello.umm")
[ -x "$TEMP/default-driver/a.out" ] || fail "기본 a.out이 생성되지 않았습니다."
[ -f "$TEMP/default-driver/a.out.o" ] || fail "기본 a.out.o가 생성되지 않았습니다."
[ -f "$TEMP/default-driver/a.out.umpgo" ] || fail "기본 PGO 사이드카가 생성되지 않았습니다."
[ "$("$TEMP/default-driver/a.out")" = "Hello, world!" ] || fail "기본 출력 실행 파일의 결과가 다릅니다."
(cd "$TEMP/default-compiler" && "$COMPILER" "$ROOT/examples/hello.umm")
[ -f "$TEMP/default-compiler/a.out.o" ] || fail "컴파일러 기본 오브젝트가 생성되지 않았습니다."
[ -f "$TEMP/default-compiler/a.out.umpgo" ] || fail "컴파일러 기본 PGO 사이드카가 생성되지 않았습니다."
"$DRIVER" -o "$TEMP/option-order" examples/hello.umm
[ "$("$TEMP/option-order")" = "Hello, world!" ] || fail "-o 선행 형식을 처리하지 못했습니다."
"$DRIVER" --help >"$TEMP/help.out" 2>"$TEMP/help.err"
grep -q '^사용법: umjunsik' "$TEMP/help.out" || fail "도움말 출력이 올바르지 않습니다."
[ ! -s "$TEMP/help.err" ] || fail "도움말이 표준 오류로 출력되었습니다."
[ "$("$DRIVER" --version)" = "umjunsik-asm 2.0" ] || fail "버전 출력이 올바르지 않습니다."
if "$DRIVER" examples/hello.umm --pgo "$TEMP/obsolete.umpgo" \
    >"$TEMP/obsolete.out" 2>"$TEMP/obsolete.err"; then
    fail "수동 PGO 옵션을 허용했습니다."
fi
grep -q '^사용법:' "$TEMP/obsolete.err" || fail "폐기된 PGO 옵션 진단이 올바르지 않습니다."

# Input, variables, multiplication, conditionals, and physical-line jumps.
"$DRIVER" examples/addition.umm -o "$TEMP/addition"
[ "$(printf '25\n17\n' | "$TEMP/addition")" = "42" ] || fail "덧셈 프로그램의 결과가 올바르지 않습니다."
[ "$(printf '0\n5\n' | "$TEMP/addition")" = "5" ] || fail "회전된 루프 배치가 0 입력 경로를 손상했습니다."
otool -tvV "$TEMP/addition.o" >"$TEMP/addition.dis"
grep -q '^.*b[[:space:]].*0x' "$TEMP/addition.dis" || fail "late 배치가 루프 진입 분기를 보존하지 않았습니다."
grep -Eq 'cbz.*x(9|10|11|12)' "$TEMP/addition.dis" || fail "late 배치가 레지스터 할당된 루프 조건을 보존하지 않았습니다."

# The hottest seven globals live in call-preserved registers. The eighth
# variable proves that bounded allocation falls back to the data tape.
"$DRIVER" tests/programs/regalloc.umm -o "$TEMP/regalloc"
REGALLOC_OUTPUT=$(printf '1\n2\n3\n4\n5\n6\n7\n8\n' | "$TEMP/regalloc")
[ "$REGALLOC_OUTPUT" = "12345678" ] || fail "전역 레지스터 승격이 호출 경계에서 값을 보존하지 못했습니다."
otool -tvV "$TEMP/regalloc.o" >"$TEMP/regalloc.dis"
grep -Eq 'mov[[:space:]]+x20, xzr' "$TEMP/regalloc.dis" || fail "x20 전역 승격 초기화가 없습니다."
grep -Eq 'mov[[:space:]]+x26, xzr' "$TEMP/regalloc.dis" || fail "x26 전역 승격 초기화가 없습니다."
grep -Eq 'str[[:space:]]+x9, \[x19, #0x38\]' "$TEMP/regalloc.dis" || fail "Top-7 초과 변수의 메모리 폴백이 없습니다."
grep -Eq 'ldr[[:space:]]+x9, \[x19, #0x38\]' "$TEMP/regalloc.dis" || fail "Top-7 초과 변수의 메모리 복원이 없습니다."

# Signed integer output and explicit process exit status.
"$DRIVER" tests/programs/math.umm -o "$TEMP/math"
set +e
"$TEMP/math" >"$TEMP/math.out"
STATUS=$?
set -e
[ "$STATUS" -eq 3 ] || fail "화이팅!이 종료 상태 3을 설정하지 않았습니다."
[ "$(cat "$TEMP/math.out")" = "-18" ] || fail "부호 있는 곱셈 출력이 다릅니다."

# Tilde-separated source and a zero-valued exit expression.
"$DRIVER" tests/programs/oneline.umm -o "$TEMP/oneline"
[ "$("$TEMP/oneline")" = "10" ] || fail "한 줄 소스 출력이 다릅니다."

# UTF-8 encoding covers three-byte Hangul and four-byte supplementary scalars.
"$DRIVER" tests/programs/unicode.umm -o "$TEMP/unicode"
[ "$("$TEMP/unicode")" = "엄🙂€" ] || fail "유니코드 출력이 다릅니다."

# The optimizer must fold constants, remove dead stores/branches, and DCE the
# unreachable integer print. The text-size ceiling also catches pass bypasses.
"$DRIVER" tests/programs/optimizer.umm -o "$TEMP/optimizer"
[ "$("$TEMP/optimizer")" = "6" ] || fail "최적화한 제어 흐름 프로그램의 결과가 다릅니다."
OPT_SIZE_HEX=$(otool -l "$TEMP/optimizer.o" | awk '/sectname __text/{found=1} found&&/size/{print $2; exit}')
[ "$((OPT_SIZE_HEX))" -le 1152 ] || fail "상수 폴딩 또는 DCE가 네이티브 text를 줄이지 못했습니다."

# Unknown input values exercise strength reduction and fused constant
# arithmetic instead of whole-expression constant folding.
"$DRIVER" tests/programs/optimizer-strength.umm -o "$TEMP/optimizer-strength"
OPT_OUTPUT=$(printf '7\n' | "$TEMP/optimizer-strength")
OPT_EXPECTED=$(printf '56\n12\n-7\n0')
[ "$OPT_OUTPUT" = "$OPT_EXPECTED" ] || fail "강도 감소 산술 결과가 다릅니다."
otool -tvV "$TEMP/optimizer-strength.o" >"$TEMP/optimizer-strength.dis"
grep -Eq 'lsl.*x(9|10|11|12), x(9|10|11|12), x16' "$TEMP/optimizer-strength.dis" || fail "2의 거듭제곱 곱셈이 레지스터에서 강도 감소되지 않았습니다."
grep -Eq 'add.*x(9|10|11|12), x(9|10|11|12), #0x5' "$TEMP/optimizer-strength.dis" || fail "상수 덧셈이 레지스터에서 융합되지 않았습니다."
grep -Eq 'neg.*x(9|10|11|12), x(9|10|11|12)' "$TEMP/optimizer-strength.dis" || fail "-1 곱셈이 레지스터 연산으로 단순화되지 않았습니다."

# The front end must reject non-language operations with a precise line number.
if "$COMPILER" tests/programs/invalid.umm -o "$TEMP/invalid.o" 2>"$TEMP/invalid.err"; then
    fail "올바르지 않은 소스가 컴파일되었습니다."
fi
grep -q 'invalid.umm:2: 오류:' "$TEMP/invalid.err" || fail "소스 오류 진단에 줄 번호가 없습니다."

# All command-line and object-validation diagnostics must be Korean.
if "$DRIVER" >"$TEMP/usage.out" 2>"$TEMP/usage.err"; then
    fail "인자 없는 드라이버 실행이 성공했습니다."
fi
grep -q '^사용법:' "$TEMP/usage.err" || fail "드라이버 사용법이 한국어가 아닙니다."
if "$COMPILER" >"$TEMP/compiler-usage.out" 2>"$TEMP/compiler-usage.err"; then
    fail "인자 없는 컴파일러 실행이 성공했습니다."
fi
grep -q '^사용법:' "$TEMP/compiler-usage.err" || fail "컴파일러 사용법이 한국어가 아닙니다."
if "$LINKER" >"$TEMP/linker-usage.out" 2>"$TEMP/linker-usage.err"; then
    fail "인자 없는 링커 실행이 성공했습니다."
fi
grep -q '^사용법:' "$TEMP/linker-usage.err" || fail "링커 사용법이 한국어가 아닙니다."
printf X >"$TEMP/corrupt.o"
if "$LINKER" "$TEMP/corrupt.o" -o "$TEMP/corrupt" \
    >"$TEMP/corrupt.out" 2>"$TEMP/corrupt.err"; then
    fail "손상된 오브젝트를 링커가 허용했습니다."
fi
grep -q 'ARM64 오브젝트가 올바르지 않거나' "$TEMP/corrupt.err" || \
    fail "오브젝트 오류 진단이 한국어가 아닙니다."

# Standalone compiler and linker entry points must implement the same pipeline.
"$COMPILER" examples/hello.umm -o "$TEMP/separate.o"
"$LINKER" "$TEMP/separate.o" -o "$TEMP/separate"
[ "$("$TEMP/separate")" = "Hello, world!" ] || fail "독립 링커의 출력이 다릅니다."

# Inspect the object contract and the executable's embedded signature.
file "$TEMP/separate.o" | grep -q 'Mach-O 64-bit object arm64' || fail "오브젝트가 Mach-O ARM64 형식이 아닙니다."
file "$TEMP/separate" | grep -q 'Mach-O 64-bit executable arm64' || fail "출력이 Mach-O ARM64 실행 파일이 아닙니다."
otool -rv "$TEMP/separate.o" | grep -q 'PAGE21' || fail "오브젝트에 PAGE21 relocation이 없습니다."
otool -rv "$TEMP/separate.o" | grep -q 'PAGOF12' || fail "오브젝트에 PAGEOFF12 relocation이 없습니다."
codesign --verify --strict "$TEMP/separate" || fail "내장 ad-hoc 서명이 올바르지 않습니다."
otool -L "$TEMP/separate" | grep -q '/usr/lib/libSystem.B.dylib' || fail "필수 macOS 시스템 load command가 없습니다."
xcrun dyld_info -validate_only "$TEMP/separate" >/dev/null || fail "dyld가 Mach-O 구조를 거부했습니다."
xcrun dyld_info -fixups "$TEMP/separate" >/dev/null || fail "chained-fixup metadata가 올바르지 않습니다."
[ -z "$(nm -u "$TEMP/separate")" ] || fail "실행 파일에 정의되지 않은 import가 있습니다."

# Repeated builds with the same output path are byte-for-byte deterministic.
"$DRIVER" examples/hello.umm -o "$TEMP/app"
cp "$TEMP/app.o" "$TEMP/app-first.o"
cp "$TEMP/app" "$TEMP/app-first"
"$DRIVER" examples/hello.umm -o "$TEMP/app"
cmp "$TEMP/app-first.o" "$TEMP/app.o" || fail "오브젝트 생성 결과가 결정적이지 않습니다."
cmp "$TEMP/app-first" "$TEMP/app" || fail "실행 파일 생성 결과가 결정적이지 않습니다."

echo "macos/arm64: all tests passed"
