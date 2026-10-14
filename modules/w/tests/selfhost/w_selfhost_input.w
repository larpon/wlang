$import mem
$import w

fn main() {
	arena := mem.make_arena(cap: 1048576)
	al := arena.allocator()

	id := w.InputId(7)
	assert int(id) == 7

	// code -> buffer_u8
	ci := w.Input{
		source: 'x := 1'
		type:   .code
	}
	cb := ci.to(.buffer_u8, al) or { panic('code to buffer_u8 failed: ${err.msg()}') }
	ci.dump(al) // print input to stderr
	assert cb.type == .buffer_u8
	assert cb.source == 'x := 1'
	assert cb.buffer_u8.len == 6
	assert cb.buffer_u8[0] == `x`
	assert cb.buffer_u8[5] == `1`

	// buffer_u8 -> buffer_u8 shares the same buffer
	bb := cb.to(.buffer_u8, al) or { panic('buffer_u8 to buffer_u8 failed: ${err.msg()}') }
	assert bb.buffer_u8.len == cb.buffer_u8.len
	assert bb.buffer_u8[0] == `x`

	fi := w.Input{
		source: '${@code.root}/w_selfhost_input.w'
		type:   .file
	}
	fb := fi.to(.buffer_u8, al) or { panic('file to buffer_u8 failed: ${err.msg()}') }
	assert fb.buffer_u8.len > 100
	assert fb.buffer_u8[0] == `$`

	mi := w.Input{
		source: '/nonexistent/definitely_not_here.w'
		type:   .file
	}
	missing_failed := false
	mr := mi.to(.buffer_u8, al) or {
		missing_failed = true
		w.Input{}
	}
	assert missing_failed
	assert mr.buffer_u8.len == 0

	unsupported_failed := false
	ur := cb.to(.code, al) or {
		unsupported_failed = true
		w.Input{}
	}
	assert unsupported_failed
	assert ur.buffer_u8.len == 0

	di := w.Input{
		source: 'abc'
		type:   .code
	}
	db := di.to(.buffer_u8) or { panic('default alloc to buffer_u8 failed: ${err.msg()}') }
	assert db.buffer_u8.len == 3
	db.free()
	assert db.buffer_u8.len == 0

	arena.free()
	println('input ok')
}
