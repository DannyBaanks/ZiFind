ZIG ?= zig
OUT ?= zig-out/bin/zifind
LIBS := -lc -lsqlite3 $(shell pkg-config --variable=libdir ncursesw)/libncursesw.so.6 -ltinfo
SOURCES := main.zig scan.zig database.zig tui.zig access.zig audit.zig

.PHONY: all test
all: $(OUT)

$(OUT): $(SOURCES) Makefile
	mkdir -p "$(@D)"
	$(ZIG) build-exe main.zig $(LIBS) -O ReleaseSafe -fno-llvm -femit-bin="$@"

test: $(OUT)
	$(ZIG) fmt --check $(SOURCES) test_audit.zig
	$(ZIG) test access.zig -lc -O ReleaseSafe -fno-llvm
	$(ZIG) build-exe test_audit.zig $(LIBS) -O ReleaseSafe -fno-llvm -femit-bin=zig-out/test-audit
	python3 -u test.py zig-out/test-audit
	python3 -u test_tui.py zig-out/test-audit
	python3 -u test_audit.py "$(OUT)" zig-out/test-audit
