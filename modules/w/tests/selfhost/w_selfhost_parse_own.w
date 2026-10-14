$import mem
$import os
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn parse_file(name string, al mem.Allocator) int {
	// eprintln('yyy: ${@code.root}')
	path := if name in ['w', 'pos', 'error'] {
		'${@code.root}/../../${name}.w'
	} else {
		'${@code.root}/../../${name}/${name}.w'
	}
	return parse_path(name, path, al)
}

fn parse_module_file(module_name string, name string, al mem.Allocator) int {
	return parse_path('${module_name}/${name}', '${@code.root}/../../${module_name}/${name}.w', al)
}

fn parse_path(name string, path string, al mem.Allocator) int {
	src := os.read_file(path, al) or {
		eprintln('could not read ${name}: ${err.msg()}')
		return 1
	}
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	if lx.errors.len > 0 {
		for _, e in lx.errors {
			eprintln('${name} lex error line ${e.pos.line}: ${e.text}')
		}
		return lx.errors.len
	}
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	for _, e in pr.errors {
		eprintln('${name} parse error line ${e.pos.line}: ${e.text}')
	}
	if pr.errors.len == 0 {
		println('parsed ${name}: ${code_ast.body.len} top-level stmts')
	}
	return pr.errors.len
}

fn main() {
	arena := mem.make_arena(cap: 268435456)
	al := arena.allocator()
	total := 0
	total = total + parse_file('w', al)
	total = total + parse_file('pos', al)
	total = total + parse_file('error', al)
	total = total + parse_file('token', al)
	total = total + parse_file('lexer', al)
	total = total + parse_file('types', al)
	total = total + parse_file('ast', al)
	total = total + parse_file('facts', al)
	total = total + parse_file('parser', al)
	total = total + parse_module_file('parser', 'utils', al)
	total = total + parse_module_file('parser', 'types', al)
	total = total + parse_module_file('parser', 'expr', al)
	total = total + parse_module_file('parser', 'stmt', al)
	total = total + parse_module_file('parser', 'lookup', al)
	total = total + parse_file('bytecode', al)
	assert total == 0
	println('self-parse ok')
	arena.free()
}
