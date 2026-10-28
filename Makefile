CC ?= cc
W_SEED_REPO ?= https://github.com/larpon/wlang-seed.git

.PHONY: all seed wlang

all: seed wlang

seed:
	if [ -d seed/.git ] ; then git -C seed pull; else git clone $(W_SEED_REPO) seed; fi

# bootstrap `cmd/wlang` from C seed (`cmd/tools/wseed.w` generates a new seed)
wlang:
	$(CC) -std=gnu11 -w -o cmd/w0wlang seed/wlang_linux_amd64.c -lffi -ldl
	cmd/w0wlang -b c -o cmd/w1wlang cmd/wlang.w
	cmd/w1wlang -b c -o cmd/wlang cmd/wlang.w
	rm cmd/w0wlang cmd/w1wlang
