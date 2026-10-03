$import strings

alias Local = []u8

fn mark(sb &strings.Builder) int {
	return sb.len
}

fn mark_value(sb strings.Builder) int {
	return sb.len
}

fn cap_of(b &Local) int {
	return b.cap
}

fn test_ref_param_module_alias_field() {
	sb := strings.new_builder(16)
	sb.write_byte(u8(65))
	sb.write_byte(u8(66))
	assert mark(&sb) == 2
	assert mark_value(sb) == 2
	l := []u8{cap: 4}
	assert cap_of(&l) == 4
	l.free()
	sb.free()
}
