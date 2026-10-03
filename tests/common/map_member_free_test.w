$import mem

struct SeenTags {
	seen #[string]bool
	tags []string
}

fn (h &SeenTags) free() {
	h.tags.free()
	h.seen.free()
}

fn test_map_member_free() {
	al := mem.default_allocator()
	h := SeenTags{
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
