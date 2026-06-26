V ?= v

.PHONY: all prod clean

all:
	$(V) -gc none cmd/w.v -o cmd/w

prod:
	$(V) -gc none -prod cmd/w.v -o cmd/w

clean:
	rm -f cmd/w cmd/fmt
