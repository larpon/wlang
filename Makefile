V ?= v

.PHONY: all prod clean

all:
	$(V) -gc none cmd/wlang.v -o cmd/wlang

# NOTE: `-fno-strict-aliasing` is needed for never versions of gcc and clang for V `-prod` (implicit `-O3 -flto`)
prod:
	$(V) -gc none -prod -cflags "-fno-strict-aliasing" cmd/wlang.v -o cmd/wlang

clean:
	rm -f cmd/wlang
