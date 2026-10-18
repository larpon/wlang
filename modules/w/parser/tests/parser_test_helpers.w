// NOTE: parser_test_helpers.w is meant to help test the ASTs produced by the W parser
$import mem
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

// scope_string returns the scope string of the program parsed from `source`.
fn scope_string(source string, a mem.Allocator) string {
	l := lexer.make(buffer: source.bytes(a), input_id: 0, allocator: a)
	toks := l.lex_all()
	if l.errors.len > 0 {
		panic('lexing `${source}` failed: ${l.errors[0].text}')
	}
	code_ast := ast.new_ast(a)
	ts := types.new_types(a)
	fs := facts.new_facts(ts, a)
	p := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: a)
	p.parse()
	if p.errors.len > 0 {
		panic('parsing `${source}` failed: ${p.errors[0].text}')
	}
	return code_ast.scope_string(ts, a)
}
