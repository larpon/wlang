$import mem
$import os
$import w.lexer

c_testdata_dir :: @code.dir

fn test_lexer() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	files :: os.walk_ext(c_testdata_dir, '.w', allocator: a)
	assert files.len > 0
	for _, file in files {
		if file.ends_with('_test.w') {
			continue
		}
		// if os.file_name(file, a).starts_with('error_') {
		// 	// println('[SKIP] "${file}"...'@(a))
		// 	continue
		// }
		println('[INFO] lexing ${file}'@(a))
		source := os.read_file(file, a) or { panic(err.msg()) }
		l := lexer.make(buffer: source.bytes(a), input_id: 0, allocator: a)
		l.lex_all()
		assert l.errors.len == 0, '${file}: ${l.errors[0].text}'@(a)
	}
}
