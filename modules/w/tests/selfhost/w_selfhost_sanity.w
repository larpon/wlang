$import mem
$import w
$import w.ast
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn run_sanity(src string, al mem.Allocator) []w.WError {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	env := w.BuildEnv{
		backend: .c
	}
	fs.env = &env
	ct := cat.make(
		types_reg: ts
		facts:     fs
		allocator: al
	)

	ct.finalize(code_ast, stages: int(cat.FinalizeStage.comptime) | int(cat.FinalizeStage.sanity_checks))
	return code_ast.errors
}

fn main() {
	arena := mem.make_arena(cap: 1048576)
	al := arena.allocator()

	missing := run_sanity("libm :: \$system_library 'libm'
fn pow(x f64, y f64) f64 \$foreign libm

fn main() {
	println(pow(2.0, 2.0))
}", al)
	assert missing.len == 1
	assert missing[0].area == .cat
	assert missing[0].text.contains('libm')
	assert missing[0].text.contains('no C `\$flag` is set for it')

	flagged := run_sanity("libm :: \$system_library 'libm'
\$c libm {
	\$flag .ld -lm
}
fn pow(x f64, y f64) f64 \$foreign libm

fn main() {
	println(pow(2.0, 2.0))
}", al)
	assert flagged.len == 0

	println('sanity OK')
	arena.free()
}
