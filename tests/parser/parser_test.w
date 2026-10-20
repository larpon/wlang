$import mem
$import os
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

c_testdata_dir :: $run testdata_dir() // TODO: find a (leak free!) comptime solution for these types of anchoring

fn testdata_dir() string {
	return os.dir(@code.file, mem.default_allocator())
}

fn test_parser() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	files := os.walk_ext(c_testdata_dir, '.w', allocator: a)
	assert files.len > 0
	for _, file in files {
		if file.ends_with('_test.w') {
			continue
		}
		// if os.file_name(file, a).starts_with('error_') {
		// 	// println('[SKIP] "${file}"...'@(a))
		// 	continue
		// }
		println('[INFO] parsing ${file}'@(a))
		source := os.read_file(file, a) or { panic(err.msg()) }
		l := lexer.make(buffer: source.bytes(a), input_id: 0, allocator: a)
		toks := l.lex_all()
		assert l.errors.len == 0, '${file}: ${l.errors[0].text}'@(a)
		ts := types.new_types(a)
		p := parser.make(
			tokens:    toks
			code_ast:  ast.new_ast(a)
			types_reg: ts
			facts:     facts.new_facts(ts, a)
			allocator: a
		)
		p.parse()
		assert p.errors.len == 0, '${file}: ${p.errors[0].text}'@(a)
	}
}
