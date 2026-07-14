ROOT = .
SRC = $(ROOT)/src
X86 = $(SRC)/x86-64
X86_COMMON = $(X86)/common
ARM = $(SRC)/arm
TESTS = $(ROOT)/tests

X86_CORE = compiler optimizer layout_f23 regalloc codegen driver compiler_entry linker_entry linker_elf
X86_INCLUDE = -I $(X86_COMMON) -I $(ROOT)

MAC_SRC = $(ARM)/macos
MAC_BUILD = $(ROOT)/build/macos-arm64
MAC_AS = xcrun clang
MAC_LD = xcrun ld
MAC_ASFLAGS = -arch arm64 -I $(MAC_SRC)

LINUX_TARGET = $(X86)/linux
LINUX_BUILD = $(ROOT)/build/linux-x86_64
LINUX_AS ?= as
LINUX_LD ?= ld
LINUX_ASFLAGS = --64 -I $(LINUX_TARGET) $(X86_INCLUDE)
LINUX_LDFLAGS = -m elf_x86_64 -e _start
LINUX_PROGRAM_OBJECTS = $(LINUX_BUILD)/compiler.o $(LINUX_BUILD)/optimizer.o $(LINUX_BUILD)/layout_f23.o $(LINUX_BUILD)/regalloc.o $(LINUX_BUILD)/codegen.o

FREEBSD_TARGET = $(X86)/freebsd
FREEBSD_BUILD = $(ROOT)/build/freebsd-x86_64
FREEBSD_AS ?= clang
FREEBSD_LD ?= ld
FREEBSD_ASFLAGS = -target x86_64-unknown-freebsd -c -I $(FREEBSD_TARGET) $(X86_INCLUDE)
FREEBSD_LDFLAGS = -m elf_x86_64_fbsd -e _start
FREEBSD_PROGRAM_OBJECTS = $(FREEBSD_BUILD)/compiler.o $(FREEBSD_BUILD)/optimizer.o $(FREEBSD_BUILD)/layout_f23.o $(FREEBSD_BUILD)/regalloc.o $(FREEBSD_BUILD)/codegen.o

OPENBSD_TARGET = $(X86)/openbsd
OPENBSD_BUILD = $(ROOT)/build/openbsd-x86_64
OPENBSD_AS ?= clang
OPENBSD_LD ?= ld
OPENBSD_ASFLAGS = -target x86_64-unknown-openbsd -c -I $(OPENBSD_TARGET) $(X86_INCLUDE)
OPENBSD_LDFLAGS = -e _start -T $(OPENBSD_TARGET)/linker.ld
OPENBSD_READELF ?= readelf
OPENBSD_PROGRAM_OBJECTS = $(OPENBSD_BUILD)/compiler.o $(OPENBSD_BUILD)/optimizer.o $(OPENBSD_BUILD)/layout_f23.o $(OPENBSD_BUILD)/regalloc.o $(OPENBSD_BUILD)/codegen.o

WINDOWS_TARGET = $(X86)/windows
WINDOWS_BUILD = $(ROOT)/build/windows-x86_64
WINDOWS_PREFIX ?= x86_64-w64-mingw32
WINDOWS_AS = $(WINDOWS_PREFIX)-as
WINDOWS_LD = $(WINDOWS_PREFIX)-ld
WINDOWS_CC = $(WINDOWS_PREFIX)-gcc
WINDOWS_OBJDUMP = $(WINDOWS_PREFIX)-objdump
WINDOWS_ASFLAGS = --64 -I $(WINDOWS_TARGET) $(X86_INCLUDE)
WINDOWS_LDFLAGS = -e _start --subsystem console --stack 0x800000
WINDOWS_PROGRAM_OBJECTS = $(WINDOWS_BUILD)/compiler.o $(WINDOWS_BUILD)/optimizer.o $(WINDOWS_BUILD)/layout_f23.o $(WINDOWS_BUILD)/regalloc.o $(WINDOWS_BUILD)/codegen.o

.PHONY: all test audit unsupported macos macos-test macos-audit linux \
	linux-test linux-audit freebsd freebsd-test freebsd-audit openbsd \
	openbsd-test openbsd-audit windows windows-test windows-audit clean

all:
	@os=`uname -s`; arch=`uname -m`; \
	case "$$os/$$arch/$${OS-}" in \
		Darwin/arm64/*) $(MAKE) macos ;; \
		Linux/x86_64/*) $(MAKE) linux ;; \
		FreeBSD/amd64/*|FreeBSD/x86_64/*) $(MAKE) freebsd ;; \
		OpenBSD/amd64/*|OpenBSD/x86_64/*) $(MAKE) openbsd ;; \
		*/x86_64/Windows_NT|*/amd64/Windows_NT|*/AMD64/Windows_NT) $(MAKE) windows ;; \
		*) $(MAKE) unsupported ;; \
	esac

test:
	@os=`uname -s`; arch=`uname -m`; \
	case "$$os/$$arch/$${OS-}" in \
		Darwin/arm64/*) $(MAKE) macos-test ;; \
		Linux/x86_64/*) $(MAKE) linux-test ;; \
		FreeBSD/amd64/*|FreeBSD/x86_64/*) $(MAKE) freebsd-test ;; \
		OpenBSD/amd64/*|OpenBSD/x86_64/*) $(MAKE) openbsd-test ;; \
		*/x86_64/Windows_NT|*/amd64/Windows_NT|*/AMD64/Windows_NT) $(MAKE) windows-test ;; \
		*) $(MAKE) unsupported ;; \
	esac

audit:
	@os=`uname -s`; arch=`uname -m`; \
	case "$$os/$$arch/$${OS-}" in \
		Darwin/arm64/*) $(MAKE) macos-audit ;; \
		Linux/x86_64/*) $(MAKE) linux-audit ;; \
		FreeBSD/amd64/*|FreeBSD/x86_64/*) $(MAKE) freebsd-audit ;; \
		OpenBSD/amd64/*|OpenBSD/x86_64/*) $(MAKE) openbsd-audit ;; \
		*/x86_64/Windows_NT|*/amd64/Windows_NT|*/AMD64/Windows_NT) $(MAKE) windows-audit ;; \
		*) $(MAKE) unsupported ;; \
	esac

unsupported:
	@printf '지원하지 않는 플랫폼입니다: %s/%s\n' "`uname -s`" "`uname -m`" >&2
	@exit 1

macos:
	mkdir -p $(MAC_BUILD)
	@for name in common runtime compiler optimizer layout_f23 regalloc linker driver compiler_entry linker_entry; do \
		$(MAC_AS) $(MAC_ASFLAGS) -c $(MAC_SRC)/$$name.s -o $(MAC_BUILD)/$$name.o || exit 1; \
	done
	$(MAC_AS) $(MAC_ASFLAGS) -c $(TESTS)/arm/layout_selftest.s -o $(MAC_BUILD)/layout_selftest.o
	$(MAC_AS) $(MAC_ASFLAGS) -c $(TESTS)/arm/regalloc_selftest.s -o $(MAC_BUILD)/regalloc_selftest.o
	$(MAC_LD) -arch arm64 -syslibroot "`xcrun --sdk macosx --show-sdk-path`" -e _start -o $(MAC_BUILD)/umjunsik $(MAC_BUILD)/driver.o $(MAC_BUILD)/compiler.o $(MAC_BUILD)/optimizer.o $(MAC_BUILD)/layout_f23.o $(MAC_BUILD)/regalloc.o $(MAC_BUILD)/linker.o $(MAC_BUILD)/common.o $(MAC_BUILD)/runtime.o -lSystem
	$(MAC_LD) -arch arm64 -syslibroot "`xcrun --sdk macosx --show-sdk-path`" -e _start -o $(MAC_BUILD)/umjunsik-cc $(MAC_BUILD)/compiler_entry.o $(MAC_BUILD)/compiler.o $(MAC_BUILD)/optimizer.o $(MAC_BUILD)/layout_f23.o $(MAC_BUILD)/regalloc.o $(MAC_BUILD)/common.o $(MAC_BUILD)/runtime.o -lSystem
	$(MAC_LD) -arch arm64 -syslibroot "`xcrun --sdk macosx --show-sdk-path`" -e _start -o $(MAC_BUILD)/umjunsik-ld $(MAC_BUILD)/linker_entry.o $(MAC_BUILD)/linker.o $(MAC_BUILD)/common.o -lSystem
	$(MAC_LD) -arch arm64 -syslibroot "`xcrun --sdk macosx --show-sdk-path`" -e _start -o $(MAC_BUILD)/layout-f23-selftest $(MAC_BUILD)/layout_selftest.o $(MAC_BUILD)/layout_f23.o $(MAC_BUILD)/common.o -lSystem
	$(MAC_LD) -arch arm64 -syslibroot "`xcrun --sdk macosx --show-sdk-path`" -e _start -o $(MAC_BUILD)/regalloc-selftest $(MAC_BUILD)/regalloc_selftest.o $(MAC_BUILD)/regalloc.o $(MAC_BUILD)/common.o -lSystem

macos-test: macos
	$(TESTS)/macos/run.sh $(MAC_BUILD)

macos-audit: macos
	@for tool in $(MAC_BUILD)/umjunsik $(MAC_BUILD)/umjunsik-cc $(MAC_BUILD)/umjunsik-ld; do \
		test -z "`nm -u $$tool`" || exit 1; \
	done
	@! find $(X86) $(ARM) -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' \) | grep .

linux:
	mkdir -p $(LINUX_BUILD)
	@for name in $(X86_CORE); do \
		$(LINUX_AS) $(LINUX_ASFLAGS) -o $(LINUX_BUILD)/$$name.o $(X86_COMMON)/$$name.s || exit 1; \
	done
	$(LINUX_AS) $(LINUX_ASFLAGS) -o $(LINUX_BUILD)/common.o $(LINUX_TARGET)/common.s
	$(LINUX_AS) $(LINUX_ASFLAGS) -o $(LINUX_BUILD)/runtime.o $(LINUX_TARGET)/runtime.s
	$(LINUX_AS) $(LINUX_ASFLAGS) -o $(LINUX_BUILD)/layout_selftest.o $(TESTS)/x86-64/layout_selftest.s
	$(LINUX_AS) $(LINUX_ASFLAGS) -o $(LINUX_BUILD)/regalloc_selftest.o $(TESTS)/x86-64/regalloc_selftest.s
	$(LINUX_LD) $(LINUX_LDFLAGS) -o $(LINUX_BUILD)/umjunsik $(LINUX_BUILD)/driver.o $(LINUX_PROGRAM_OBJECTS) $(LINUX_BUILD)/linker_elf.o $(LINUX_BUILD)/common.o $(LINUX_BUILD)/runtime.o
	$(LINUX_LD) $(LINUX_LDFLAGS) -o $(LINUX_BUILD)/umjunsik-cc $(LINUX_BUILD)/compiler_entry.o $(LINUX_PROGRAM_OBJECTS) $(LINUX_BUILD)/common.o $(LINUX_BUILD)/runtime.o
	$(LINUX_LD) $(LINUX_LDFLAGS) -o $(LINUX_BUILD)/umjunsik-ld $(LINUX_BUILD)/linker_entry.o $(LINUX_BUILD)/linker_elf.o $(LINUX_BUILD)/common.o
	$(LINUX_LD) $(LINUX_LDFLAGS) -o $(LINUX_BUILD)/layout-f23-selftest $(LINUX_BUILD)/layout_selftest.o $(LINUX_BUILD)/layout_f23.o $(LINUX_BUILD)/common.o
	$(LINUX_LD) $(LINUX_LDFLAGS) -o $(LINUX_BUILD)/regalloc-selftest $(LINUX_BUILD)/regalloc_selftest.o $(LINUX_BUILD)/regalloc.o $(LINUX_BUILD)/common.o

linux-test: linux
	$(TESTS)/linux/run.sh $(LINUX_BUILD)

linux-audit: linux
	@for tool in $(LINUX_BUILD)/umjunsik $(LINUX_BUILD)/umjunsik-cc $(LINUX_BUILD)/umjunsik-ld; do \
		test -z "`nm -u $$tool`" || exit 1; \
		! readelf -d $$tool 2>/dev/null | grep -q NEEDED || exit 1; \
	done
	@! find $(X86) $(ARM) -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' \) | grep .

freebsd:
	mkdir -p $(FREEBSD_BUILD)
	@for name in $(X86_CORE); do \
		$(FREEBSD_AS) $(FREEBSD_ASFLAGS) $(X86_COMMON)/$$name.s -o $(FREEBSD_BUILD)/$$name.o || exit 1; \
	done
	$(FREEBSD_AS) $(FREEBSD_ASFLAGS) $(X86_COMMON)/bsd/common.s -o $(FREEBSD_BUILD)/common.o
	$(FREEBSD_AS) $(FREEBSD_ASFLAGS) $(X86_COMMON)/bsd/runtime.s -o $(FREEBSD_BUILD)/runtime.o
	$(FREEBSD_AS) $(FREEBSD_ASFLAGS) $(TESTS)/x86-64/layout_selftest.s -o $(FREEBSD_BUILD)/layout_selftest.o
	$(FREEBSD_AS) $(FREEBSD_ASFLAGS) $(TESTS)/x86-64/regalloc_selftest.s -o $(FREEBSD_BUILD)/regalloc_selftest.o
	$(FREEBSD_LD) $(FREEBSD_LDFLAGS) -o $(FREEBSD_BUILD)/umjunsik $(FREEBSD_BUILD)/driver.o $(FREEBSD_PROGRAM_OBJECTS) $(FREEBSD_BUILD)/linker_elf.o $(FREEBSD_BUILD)/common.o $(FREEBSD_BUILD)/runtime.o
	$(FREEBSD_LD) $(FREEBSD_LDFLAGS) -o $(FREEBSD_BUILD)/umjunsik-cc $(FREEBSD_BUILD)/compiler_entry.o $(FREEBSD_PROGRAM_OBJECTS) $(FREEBSD_BUILD)/common.o $(FREEBSD_BUILD)/runtime.o
	$(FREEBSD_LD) $(FREEBSD_LDFLAGS) -o $(FREEBSD_BUILD)/umjunsik-ld $(FREEBSD_BUILD)/linker_entry.o $(FREEBSD_BUILD)/linker_elf.o $(FREEBSD_BUILD)/common.o
	$(FREEBSD_LD) $(FREEBSD_LDFLAGS) -o $(FREEBSD_BUILD)/layout-f23-selftest $(FREEBSD_BUILD)/layout_selftest.o $(FREEBSD_BUILD)/layout_f23.o $(FREEBSD_BUILD)/common.o
	$(FREEBSD_LD) $(FREEBSD_LDFLAGS) -o $(FREEBSD_BUILD)/regalloc-selftest $(FREEBSD_BUILD)/regalloc_selftest.o $(FREEBSD_BUILD)/regalloc.o $(FREEBSD_BUILD)/common.o

freebsd-test: freebsd
	$(TESTS)/freebsd/run.sh $(FREEBSD_BUILD)

freebsd-audit: freebsd
	@for tool in $(FREEBSD_BUILD)/umjunsik $(FREEBSD_BUILD)/umjunsik-cc $(FREEBSD_BUILD)/umjunsik-ld; do \
		! elfdump -s $$tool | grep -q SHN_UNDEF || exit 1; \
		! elfdump -d $$tool | grep -q NEEDED || exit 1; \
	done
	@! find $(X86) $(ARM) -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' \) | grep .

openbsd:
	mkdir -p $(OPENBSD_BUILD)
	@for name in $(X86_CORE); do \
		$(OPENBSD_AS) $(OPENBSD_ASFLAGS) $(X86_COMMON)/$$name.s -o $(OPENBSD_BUILD)/$$name.o || exit 1; \
	done
	$(OPENBSD_AS) $(OPENBSD_ASFLAGS) $(X86_COMMON)/bsd/common.s -o $(OPENBSD_BUILD)/common.o
	$(OPENBSD_AS) $(OPENBSD_ASFLAGS) $(X86_COMMON)/bsd/runtime.s -o $(OPENBSD_BUILD)/runtime.o
	$(OPENBSD_AS) $(OPENBSD_ASFLAGS) $(TESTS)/x86-64/layout_selftest.s -o $(OPENBSD_BUILD)/layout_selftest.o
	$(OPENBSD_AS) $(OPENBSD_ASFLAGS) $(TESTS)/x86-64/regalloc_selftest.s -o $(OPENBSD_BUILD)/regalloc_selftest.o
	$(OPENBSD_LD) $(OPENBSD_LDFLAGS) -o $(OPENBSD_BUILD)/umjunsik $(OPENBSD_BUILD)/driver.o $(OPENBSD_PROGRAM_OBJECTS) $(OPENBSD_BUILD)/linker_elf.o $(OPENBSD_BUILD)/common.o $(OPENBSD_BUILD)/runtime.o
	$(OPENBSD_LD) $(OPENBSD_LDFLAGS) -o $(OPENBSD_BUILD)/umjunsik-cc $(OPENBSD_BUILD)/compiler_entry.o $(OPENBSD_PROGRAM_OBJECTS) $(OPENBSD_BUILD)/common.o $(OPENBSD_BUILD)/runtime.o
	$(OPENBSD_LD) $(OPENBSD_LDFLAGS) -o $(OPENBSD_BUILD)/umjunsik-ld $(OPENBSD_BUILD)/linker_entry.o $(OPENBSD_BUILD)/linker_elf.o $(OPENBSD_BUILD)/common.o
	$(OPENBSD_LD) $(OPENBSD_LDFLAGS) -o $(OPENBSD_BUILD)/layout-f23-selftest $(OPENBSD_BUILD)/layout_selftest.o $(OPENBSD_BUILD)/layout_f23.o $(OPENBSD_BUILD)/common.o
	$(OPENBSD_LD) $(OPENBSD_LDFLAGS) -o $(OPENBSD_BUILD)/regalloc-selftest $(OPENBSD_BUILD)/regalloc_selftest.o $(OPENBSD_BUILD)/regalloc.o $(OPENBSD_BUILD)/common.o

openbsd-test: openbsd
	$(TESTS)/openbsd/run.sh $(OPENBSD_BUILD)

openbsd-audit: openbsd
	@for tool in $(OPENBSD_BUILD)/umjunsik $(OPENBSD_BUILD)/umjunsik-cc $(OPENBSD_BUILD)/umjunsik-ld; do \
		test -z "`nm -u $$tool`" || exit 1; \
		! $(OPENBSD_READELF) -d $$tool 2>/dev/null | grep -q NEEDED || exit 1; \
		$(OPENBSD_READELF) -l $$tool | grep -Eq 'OPENBSD_SYSCALLS|LOOS.*65a3dbe9' || exit 1; \
	done
	@! find $(X86) $(ARM) -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' \) | grep .

windows:
	mkdir -p $(WINDOWS_BUILD)
	@for name in compiler optimizer layout_f23 regalloc driver compiler_entry linker_entry; do \
		$(WINDOWS_AS) $(WINDOWS_ASFLAGS) -o $(WINDOWS_BUILD)/$$name.o $(X86_COMMON)/$$name.s || exit 1; \
	done
	@for name in startup_driver startup_compiler startup_linker common runtime codegen linker; do \
		$(WINDOWS_AS) $(WINDOWS_ASFLAGS) -o $(WINDOWS_BUILD)/$$name.o $(WINDOWS_TARGET)/$$name.s || exit 1; \
	done
	$(WINDOWS_AS) $(WINDOWS_ASFLAGS) -o $(WINDOWS_BUILD)/layout_selftest.o $(TESTS)/x86-64/layout_selftest.s
	$(WINDOWS_AS) $(WINDOWS_ASFLAGS) -o $(WINDOWS_BUILD)/regalloc_selftest.o $(TESTS)/x86-64/regalloc_selftest.s
	$(WINDOWS_LD) $(WINDOWS_LDFLAGS) -o $(WINDOWS_BUILD)/umjunsik.exe $(WINDOWS_BUILD)/startup_driver.o $(WINDOWS_BUILD)/driver.o $(WINDOWS_PROGRAM_OBJECTS) $(WINDOWS_BUILD)/linker.o $(WINDOWS_BUILD)/common.o $(WINDOWS_BUILD)/runtime.o "$$($(WINDOWS_CC) -print-file-name=libkernel32.a)"
	$(WINDOWS_LD) $(WINDOWS_LDFLAGS) -o $(WINDOWS_BUILD)/umjunsik-cc.exe $(WINDOWS_BUILD)/startup_compiler.o $(WINDOWS_BUILD)/compiler_entry.o $(WINDOWS_PROGRAM_OBJECTS) $(WINDOWS_BUILD)/common.o $(WINDOWS_BUILD)/runtime.o "$$($(WINDOWS_CC) -print-file-name=libkernel32.a)"
	$(WINDOWS_LD) $(WINDOWS_LDFLAGS) -o $(WINDOWS_BUILD)/umjunsik-ld.exe $(WINDOWS_BUILD)/startup_linker.o $(WINDOWS_BUILD)/linker_entry.o $(WINDOWS_BUILD)/linker.o $(WINDOWS_BUILD)/common.o $(WINDOWS_BUILD)/runtime.o "$$($(WINDOWS_CC) -print-file-name=libkernel32.a)"
	$(WINDOWS_LD) $(WINDOWS_LDFLAGS) -o $(WINDOWS_BUILD)/layout-f23-selftest.exe $(WINDOWS_BUILD)/layout_selftest.o $(WINDOWS_BUILD)/layout_f23.o $(WINDOWS_BUILD)/common.o "$$($(WINDOWS_CC) -print-file-name=libkernel32.a)"
	$(WINDOWS_LD) $(WINDOWS_LDFLAGS) -o $(WINDOWS_BUILD)/regalloc-selftest.exe $(WINDOWS_BUILD)/regalloc_selftest.o $(WINDOWS_BUILD)/regalloc.o $(WINDOWS_BUILD)/common.o "$$($(WINDOWS_CC) -print-file-name=libkernel32.a)"

windows-test: windows
	COFF_OBJDUMP=$(WINDOWS_OBJDUMP) $(TESTS)/windows/run.sh $(WINDOWS_BUILD)

windows-audit: windows
	@for tool in $(WINDOWS_BUILD)/umjunsik.exe $(WINDOWS_BUILD)/umjunsik-cc.exe $(WINDOWS_BUILD)/umjunsik-ld.exe; do \
		test "`file $$tool | grep -c 'PE32+.*x86-64'`" -eq 1 || exit 1; \
		test "`$(WINDOWS_OBJDUMP) -p $$tool | awk '/DLL Name:/ {print $$3}'`" = KERNEL32.dll || exit 1; \
	done
	@! find $(X86) $(ARM) -type f \( -name '*.c' -o -name '*.h' -o -name '*.cpp' \) | grep .

clean:
	rm -rf $(ROOT)/build
