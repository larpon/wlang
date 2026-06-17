V ?= v

.PHONY: all prod fmt clean

all:
	$(V) cmd/w.v -o cmd/w

prod:
	$(V) -prod cmd/w.v -o cmd/w

# fmt:
# 	$(V) cmd/fmt.v -o cmd/fmt

clean:
	rm -f cmd/w cmd/fmt
