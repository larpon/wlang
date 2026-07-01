V ?= v

.PHONY: all prod clean

all:
	$(V) -gc none cmd/wlang.v -o cmd/wlang

prod:
	$(V) -gc none -prod cmd/wlang.v -o cmd/wlang

clean:
	rm -f cmd/wlang cmd/fmt
