$import mem
$import w
$import w.ast
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn main() {
	arena := mem.make_arena(cap: 2097152)
	al := arena.allocator()
	src := 'struct Pt { x int }
r := Pt{x: 1} == Pt{x: 2}
n := Pt{x: 1} != Pt{x: 2}
q := 1 == 2
struct Uo { x int }
fn (a &Uo) == (b &Uo) bool { return a.x == b.x }
u := Uo{x: 1} == Uo{x: 2}
for Uo{x: 3} == Uo{x: 4} { break }
if q { } else if Uo{x: 5} == Uo{x: 6} { }'
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	env := w.BuildEnv{}
	fs.env = &env
	ct := cat.make(types_reg: ts, facts: fs, allocator: al)

	ct.resolve_types(code_ast)
	ct.generate_auto_methods(code_ast)

	found := 0
	for _, sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st.kind != .decl {
			continue
		}
		ve := code_ast.expr(st.data.decl.value)
		if st.data.decl.ident == 'r' {
			found++
			assert ve.kind == .call
			callee := code_ast.expr(ve.data.call.left)
			assert callee.kind == .member
			assert callee.data.ident.value == 'eq'
			assert code_ast.expr(callee.data.ident.left).data.ident.value == 'cmp'
		}
		if st.data.decl.ident == 'n' {
			found++

			assert ve.kind == .prefix
			inner := code_ast.expr(ve.data.prefix.right)
			assert inner.kind == .call
		}
		if st.data.decl.ident == 'q' {
			found++
			assert ve.kind == .infix
		}
		if st.data.decl.ident == 'u' {
			found++

			assert ve.kind == .call
			callee := code_ast.expr(ve.data.call.left)
			assert callee.kind == .member
			assert callee.data.ident.value == '=='
		}
		if st.data.decl.ident.starts_with('__cmp_opnd_') {
			found++
		}
	}
	assert found == 6

	for_preludes := 0
	elseif_preludes := 0
	for _, sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st.kind == .for_stmt && st.data.for_.prelude.len > 0 {
			for_preludes++
		}
		if st.kind == .expr_stmt {
			e := code_ast.expr(st.data.es.expr)
			if e.kind == .if_expr {
				for _, ei in e.data.if_.elseif {
					if ei.prelude.len > 0 {
						elseif_preludes++
					}
				}
			}
		}
	}
	assert for_preludes == 1
	assert elseif_preludes == 1
	assert ct.rewrite_state.cmp_rewritten
	println('rewrite_cmp OK')
	arena.free()
}
