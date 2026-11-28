CC ?= cc
CFLAGS ?=
LDFLAGS ?=
W_CC_FLAG := $(if $(filter command line environment,$(origin CC)),-cc '$(CC)')
W_SEED_REPO ?= https://github.com/larpon/wlang-seed.git
W_SEED_OS ?= $(shell uname -s | tr A-Z a-z | sed -e 's/^darwin$$/macos/')
W_SEED_ARCH ?= $(shell uname -m | sed -e 's/^x86_64$$/amd64/' -e 's/^aarch64$$/arm64/' -e 's/^armv[67].*/arm32/')

.PHONY: all seed wlang clean

all: seed wlang

seed:
	if [ -d seed/.git ] ; then git -C seed pull; else git clone $(W_SEED_REPO) seed; fi

# bootstrap `cmd/wlang` from C seed (`cmd/tools/wseed.w` generates a new seed)
wlang:
	$(CC) $(CFLAGS) -std=gnu11 -w -o cmd/w0wlang seed/wlang_$(W_SEED_OS)_$(W_SEED_ARCH).c -lffi -ldl -lpthread $(LDFLAGS)
	cmd/w0wlang $(W_CC_FLAG) -b c -o cmd/w1wlang cmd/wlang.w
	cmd/w1wlang $(W_CC_FLAG) -b c -o cmd/wlang cmd/wlang.w
	rm cmd/w0wlang cmd/w1wlang

clean:
	rm -rf platforms/web/dist platforms/web/build
