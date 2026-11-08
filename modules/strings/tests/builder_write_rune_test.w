$import strings

fn test_write_rune_utf8() {
	sb := strings.new_builder(16)
	defer {
		sb.free()
	}
	for r in [`a`, `é`, `δ`, `€`, `🚀`] {
		sb.write_rune(r)
	}
	assert sb.str_view() == 'aéδ€🚀'
	assert sb.len == 1 + 2 + 2 + 3 + 4
}
