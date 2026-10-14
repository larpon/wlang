$import mem
$import strings

alias Buf = []u8

struct BufAndBuilder {
	buf    Buf
	lexeme strings.Builder
}

fn test_alias_array_method_on_struct_field() {
	arena := mem.make_arena(cap: 65536)
	al := arena.allocator()
	h := BufAndBuilder{
		buf:    []u8{cap: 8, @allocator: al}
		lexeme: strings.new_builder(8, al)
	}
	h.lexeme.write_u8(`b`)
	s := h.lexeme.clone(al)
	assert s.len == 1
	// builtin `array` method must resolve through the alias
	h.buf.free()
	h.lexeme.free()
	println('ok')
	arena.free()
}
