$import mem
$import mem.leak
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.token
$import w.types

c_leak_test_code :: '// leading comment
struct Point {
	x int // trailing comment
	y int
}

/* block comment */
fn (p Point) str() string {
	return \'(\${p.x}, \${p.y})\'
}

fn main() {
	points := [Point{x: 1, y: 2}, Point{x: 3}]
	for i, p in points {
		if i > 0 && p.x == 3 {
			println(p.str())
		}
	}
	kind := match points.len {
		0 { \'none\' }
		else { \'some\' }
	}
	println(kind)
}
'

fn format_and_free(code string, al mem.Allocator) {
	buf := code.bytes(al)
	l := lexer.make(buffer: buf, input_id: 0, keep_ignored: true, allocator: al)
	tokens := l.lex_all()
	assert l.errors.len == 0
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	p := parser.make(
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      .fmt
		allocator: al
	)
	p.parse()
	assert p.errors.len == 0

	formatted := ast.format(code_ast, ts, buf, al)
	assert formatted == code.trim_right('\n', context.temp_allocator)
	al.free(formatted.str)
	stmt := ast.format_stmt(code_ast, ts, buf, code_ast.body[0], al)
	assert stmt.starts_with('// leading comment') || stmt.starts_with('struct Point')
	al.free(stmt.str)

	p.free()
	token.free_lexemes(tokens, buf, al)
	tokens.free()
	l.free()
	f.free()
	ts.free()
	code_ast.free()
	buf.free()
}

fn test_format_frees_everything() {
	la := leak.make_allocator()
	format_and_free(c_leak_test_code, la.allocator())
	assert la.ok(), la.summary(context.temp_allocator)
}
