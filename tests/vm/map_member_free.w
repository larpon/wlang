$import mem

struct Holder {
	seen #[string]bool
	tags []string
}

fn (h &Holder) free() {
	h.tags.free()
	h.seen.free()
}

fn main() {
	al := mem.default_allocator()
	h := Holder{
		seen: #[string]bool{@allocator: al}
		tags: []string{@allocator: al}
	}
	h.seen['a'] = true
	h.seen['b'] = true
	h.tags << 'x'
	println(h.seen.len)
	println(h.tags.len)
	h.free()
	println('done')
}
