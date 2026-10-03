$import mem

struct Box.<$T> {
	s         string
	allocator mem.Allocator
}

fn (b &Box.<$T>) label(x string) string {
	return '${b.s}:${x}'@(b.allocator)
}

struct Cfg {
	allocator mem.Allocator
}

fn tag(v $T, cfg Cfg) string {
	return 'v=${v}'@(cfg.allocator)
}

fn test_poly_string_alloc_member() {
	b := &Box.<int>{s: 'n', allocator: mem.default_allocator()}
	assert b.label('7') == 'n:7'
	bs := &Box.<string>{s: 's', allocator: mem.default_allocator()}
	assert bs.label('x') == 's:x'
	cfg := Cfg{
		allocator: mem.default_allocator()
	}
	assert tag(42, cfg) == 'v=42'
	assert tag(true, cfg) == 'v=true'
	println('ok')
}
