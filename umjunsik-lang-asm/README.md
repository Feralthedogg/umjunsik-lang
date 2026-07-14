# umjunsik-lang-asm

엄랭 v2 소스를 네이티브 오브젝트와 실행 파일로 변환하는 AT&T 문법 어셈블리 구현입니다.

| 플랫폼 | 형식 | 빌드 경로 |
|---|---|---|
| macOS ARM64 | Mach-O | `build/macos-arm64` |
| Linux x86-64 | ELF | `build/linux-x86_64` |
| FreeBSD amd64 | ELF | `build/freebsd-x86_64` |
| OpenBSD amd64 | ELF | `build/openbsd-x86_64` |
| Windows x86-64 | COFF/PE32+ | `build/windows-x86_64` |

컴파일러, 링커, 생성된 프로그램에 C/C++ 런타임 의존성이 없습니다.

## 빌드

```sh
make
make test
make audit
```

Makefile이 운영체제와 아키텍처를 자동으로 선택합니다.

## 사용법

```sh
build/macos-arm64/umjunsik examples/hello.umm -o build/hello
./build/hello
```

현재 플랫폼에 맞는 빌드 경로를 사용하면 됩니다. 컴파일과 링크를 나눌 수도 있습니다.

```sh
build/linux-x86_64/umjunsik-cc examples/hello.umm -o build/hello.o
build/linux-x86_64/umjunsik-ld build/hello.o -o build/hello
```

지원 옵션은 `-h`, `--help`, `-v`, `--version`, `-o 파일`입니다.

## PGO

첫 컴파일에서 출력 파일 옆에 `.umpgo`가 생성됩니다. 프로그램을 실행하면 edge count가 자동으로 누적되고, 같은 출력 경로로 다시 컴파일할 때 Um IR 최적화, 레지스터 할당, 블록 배치에 자동 적용됩니다.

## 소스 구조

```text
src/
├── arm/macos
└── x86-64
    ├── common
    ├── linux
    ├── freebsd
    ├── openbsd
    └── windows
```
