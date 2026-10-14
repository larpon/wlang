$import mem

alias Bb = []u8

struct HasBbs {
	blobs []Bb
	total int
}

fn give(n int, al mem.Allocator) !Bb {
	if n < 0 {
		return error('neg')
	}
	out :Bb= []u8{@allocator: al}
	i := 0
	for i < n {
		out << u8(i + 1)
		i++
	}
	return out
}

fn (b &Bb) sum() int {
	s := 0
	for _, x in b {
		s += int(x)
	}
	return s
}

fn test_alias_of_array() {
	arena := mem.make_arena(cap: 65536)
	al := arena.allocator()
	xs := []Bb{@allocator: al}
	b := give(3, al) or {
		println('err')
		return
	}
	println(b.len)
	println(b.sum())
	xs << b
	h := HasBbs{
		blobs: []Bb{@allocator: al}
		total: 3
	}
	h.blobs << b
	println(h.blobs.len)
	println(h.blobs[0].len)
	for _, blob in xs {
		println(blob.sum())
	}
	arena.free()
}
