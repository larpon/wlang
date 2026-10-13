V ?= v

.PHONY: all prod clean bootstrap

all:
	$(V) -gc none cmd/wlang.v -o cmd/wlang

# NOTE: `-fno-strict-aliasing` is needed for never versions of gcc and clang for V `-prod` (implicit `-O3 -flto`)
prod:
	$(V) -gc none -prod -cflags "-fno-strict-aliasing" cmd/wlang.v -o cmd/wlang

bootstrap:
	$(V) -gc none    -o cmd/v0wlang cmd/wlang.v
	cmd/v0wlang -b c -o cmd/w1wlang cmd/wlang.w
	cmd/w1wlang -b c -o cmd/w2wlang cmd/wlang.w
	cmd/w2wlang -b c -o cmd/w3wlang cmd/wlang.w
	diff cmd/w2wlang cmd/w3wlang
	rm cmd/v0wlang
	rm cmd/w1wlang
	rm cmd/w2wlang
	mv cmd/w3wlang cmd/wlang

clean:
	rm -f cmd/wlang
