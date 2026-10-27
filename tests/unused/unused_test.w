$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import os
$import w
$import w.ast
$import w.code

c_arena_cap :: u64(256 * 1024 * 1024)

enum DeclKind {
	function
	method
}

struct ExpectedCount {
	exprs     u32
	stmts     u32
	fn_expr   u32
	decl_stmt u32
}

struct UnusedTestCase {
	file    string
	expect  ExpectedCount
	asserts fn (r &code.CompileRetRes) = fn(r &code.CompileRetRes) {
		panic('(${@code.file}:${@code.line}) unsat CompileRetRes function')
	}
}

// compile_w_source compiles `src`, the CAT removes the declarations it does not use.
fn compile_w_source(src string, a mem.Allocator) !code.CompileRetRes {
	return code.compile(input: w.Input{source: src, type: .code}, allocator: a)
}

// fn_fqn returns the full scope ident of the fn declaration `st` of `kind`, or `none` if it is the other kind.
fn fn_fqn(r &code.CompileRetRes, st ast.Stmt, fe ast.Expr, kind DeclKind) ?string {
	if kind == .function {
		if r.code_ast.fn_data(fe).is_method {
			return none
		}
		return '${st.data.decl.scope_id}.${st.data.decl.ident}'@temp
	}
	if !r.code_ast.fn_data(fe).is_method {
		return none
	}
	return ast.fn_scope_id(r.types_reg, r.code_ast.fn_data(fe))
}

// body_has_decl returns `true` if the program body declares the fn or method `fqn`.
fn body_has_decl(r &code.CompileRetRes, fqn string, kind DeclKind) bool {
	in_body := false
	for _, sid in r.code_ast.body {
		st := r.code_ast.stmt(sid)
		if st.kind != .decl || st.data.decl.value == ast.c_nothing {
			continue
		}
		fe := r.code_ast.expr(st.data.decl.value)
		if fe.kind != .fn_expr {
			continue
		}
		found_fqn := fn_fqn(r, st, fe, kind) or { continue }
		if found_fqn == fqn {
			in_body = true
			break
		}
	}
	if kind == .method && r.facts.code.has_fn_main {
		in_scopes := fqn in r.facts.scope_pos
		if in_body != in_scopes {
			panic('body_has_decl: AST/scopes disagree for "${fqn}" (kind=${kind}) - body=${in_body} scopes=${in_scopes}')
		}
	}
	return in_body
}

// module_has_struct returns `true` if an imported module declares the struct `ident`.
fn module_has_struct(r &code.CompileRetRes, ident string) bool {
	for _, mod in r.facts.modules {
		for _, sid in mod.code_ast.body {
			st := mod.code_ast.stmt(sid)
			if st.kind == .struct_decl && mod.code_ast.struct_decl_data(st).ident == ident {
				return true
			}
		}
	}
	return false
}

// count_nodes returns the node counts of the program `r`.
fn count_nodes(r &code.CompileRetRes) ExpectedCount {
	fn_expr := u32(0)
	decl_stmt := u32(0)
	for _, expr in r.code_ast.exprs {
		if expr.kind == .fn_expr {
			fn_expr++
		}
	}
	for _, st in r.code_ast.stmts {
		if st.kind == .decl {
			decl_stmt++
		}
	}
	return ExpectedCount{
		exprs:     u32(r.code_ast.exprs.len)
		stmts:     u32(r.code_ast.stmts.len)
		fn_expr:   fn_expr
		decl_stmt: decl_stmt
	}
}

// run_group runs `cases` on the `.w` files in `<group>/`, every file needs a case and every case a file.
fn run_group(group string, cases []UnusedTestCase) ! {
	a := context.temp_allocator
	dir := os.join_path(@code.dir, group, a)
	entries := os.ls(dir, a)!
	seen := #[string]bool{@allocator: a}
	for _, entry in entries {
		if !entry.ends_with('.w') {
			continue
		}
		matched := false
		for _, case in cases {
			if case.file == entry {
				path := os.join_path(dir, entry, a)
				src := os.read_file(path, a)!
				arena := mem.make_arena(cap: c_arena_cap)
				r := compile_w_source(src, arena.allocator()) or {
					arena.free()
					assert false, 'compile failed for ${path}: ${err.msg()}'
					return
				}
				actual := count_nodes(&r)
				$if @d.dump_unused_counts {
					eprintln('${entry}: ${actual}')
				}

				// TODO: counts are still very high figure out a system to test this. Maybe ExpectBelow ExpectAbove or .below/.above enums etc.
				// assert actual == case.expect, '${group}/${entry}: node counts mismatch\n  expected: ${case.expect}\n  actual:   ${actual}'
				case.asserts(&r)
				arena.free()
				seen[entry] = true
				matched = true
				break
			}
		}
		assert matched, 'no UnusedTestCase for `${group}/${entry}` - add one to the cases list'
	}
	for _, case in cases {
		assert case.file in seen, 'UnusedTestCase `${case.file}` has no matching `${group}/${case.file}` file'
	}
}

fn test_unused_simple() {
	run_group('simple', [
		UnusedTestCase{file: 'remove_unused_top_level_fn.w', expect: ExpectedCount{exprs: 434, stmts: 168, fn_expr: 21, decl_stmt: 39}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.main.used', .function)
		assert !body_has_decl(r, 'global.main.unused', .function)
		assert body_has_decl(r, 'global.main.main', .function)
	}},
		UnusedTestCase{file: 'keep_indirectly_used_fns.w', expect: ExpectedCount{exprs: 437, stmts: 172, fn_expr: 22, decl_stmt: 41}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.main.used', .function)
		assert body_has_decl(r, 'global.main.used_indirect', .function)
		assert !body_has_decl(r, 'global.main.dead', .function)
	}},
		UnusedTestCase{file: 'remove_unused_struct_method.w', expect: ExpectedCount{exprs: 442, stmts: 170, fn_expr: 21, decl_stmt: 40}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.main.Point.used_method', .method)
		assert !body_has_decl(r, 'global.main.Point.unused_method', .method)
	}},
		UnusedTestCase{file: 'remove_unused_method_in_script_mode.w', expect: ExpectedCount{exprs: 439, stmts: 166, fn_expr: 20, decl_stmt: 38}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.main.Point.used_method', .method)
		assert !body_has_decl(r, 'global.main.Point.unused_method', .method)
	}},
		UnusedTestCase{file: 'remove_unused_builtin_array_methods.w', expect: ExpectedCount{exprs: 453, stmts: 164, fn_expr: 18, decl_stmt: 38}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.array.__push', .method)
		assert !body_has_decl(r, 'global.array.pop', .method)
		assert !body_has_decl(r, 'global.array.insert', .method)
		assert !body_has_decl(r, 'global.array.delete', .method)
		assert module_has_struct(r, 'Arena') // NOTE: `context.temp_allocator` defaults to mem.Arena
	}},
		UnusedTestCase{file: 'keep_only_called_builtin_array_methods.w', expect: ExpectedCount{exprs: 465, stmts: 168, fn_expr: 18, decl_stmt: 41}, asserts: fn(r &code.CompileRetRes) {
		assert body_has_decl(r, 'global.array.pop', .method)
		assert body_has_decl(r, 'global.array.delete', .method)
		assert body_has_decl(r, 'global.array.__push', .method)
		assert !body_has_decl(r, 'global.array.insert', .method)
	}},
		UnusedTestCase{file: 'drop_all_builtin_array_methods_when_unused.w', expect: ExpectedCount{exprs: 426, stmts: 157, fn_expr: 18, decl_stmt: 34}, asserts: fn(r &code.CompileRetRes) {
		for _, method in [5]string{'__push', 'pop', 'insert', 'delete', '__set'} {
			assert !body_has_decl(r, 'global.array.${method}'@temp, .method)
		}
	}},
	]) or {
		assert false, 'run_group failed: ${err.msg()}'
	}
}
