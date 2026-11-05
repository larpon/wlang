$import mem
$import w
$import w.ast
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn main() {
	arena := mem.make_arena(cap: 268435456)
	al :: arena.allocator()
	src :: 'struct Pt { x int }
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
	env := w.BuildEnv{}
	fs.env = &env
	ct := cat.make(types_reg: ts, facts: fs, allocator: al)
	ct.pre_parse(include_builtin: true) or { panic(err.msg()) }
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	ct.finalize(code_ast)
	assert code_ast.errors.len == 0

	found := 0
	for _, sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st.kind != .decl {
			continue
		}
		ve :: code_ast.expr(st.data.decl.value)
		if st.data.decl.ident == 'r' {
			found++
			assert ve.kind == .call
			callee := code_ast.expr(ve.data.call.left)
			assert callee.kind == .member
			assert callee.data.ident.value == 'eq_Pt'
			assert code_ast.expr(callee.data.ident.left).data.ident.value == 'cmp'
		}
		if st.data.decl.ident == 'n' {
			found++

			assert ve.kind == .prefix
			inner :: code_ast.expr(ve.data.prefix.right)
			assert inner.kind == .call
		}
		if st.data.decl.ident == 'q' {
			found++
			assert ve.kind == .infix
		}
		if st.data.decl.ident == 'u' {
			found++

			assert ve.kind == .call
			callee :: code_ast.expr(ve.data.call.left)
			assert callee.kind == .member
			assert callee.data.ident.value == '=='
		}
	}
	assert found == 4

	// conditions compare through calls too
	for_calls := 0
	elseif_calls := 0
	for _, sid in code_ast.body {
		st :: code_ast.stmt(sid)
		if st.kind == .for_stmt && code_ast.expr(st.data.for.cond).kind == .call {
			for_calls++
		}
		if st.kind == .expr_stmt {
			e :: code_ast.expr(st.data.es.expr)
			if e.kind == .if_expr {
				for _, ei in e.data.if.elseif {
					if code_ast.expr(ei.cond).kind == .call {
						elseif_calls++
					}
				}
			}
		}
	}
	assert for_calls == 1
	assert elseif_calls == 1
	assert ct.rewrite_state.is_cmp_rewritten
	println('rewrite_cmp OK')
	arena.free()
}
