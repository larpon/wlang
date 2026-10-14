// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w
import w.ast
import w.cat
import w.facts as _ { Facts }
import w.lexer
import w.parser

enum DeclKind {
	function
	method
}

struct CompileResult {
mut:
	facts &Facts
	ast   ast.AST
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
	asserts fn (CompileResult) = fn (r CompileResult) {
		panic('${@FILE_LINE} unsat CompileResult function')
	}
}

fn compile_w_source(src string) !CompileResult {
	input := w.Input{
		source: src
		type:   .code
	}
	wtrace := w.make_trace(.compile_time, 1)
	mut facts := Facts.new()
	env := w.BuildEnv{}
	facts.env = &env
	mut acat := cat.make(facts: facts, wtrace: wtrace)
	defer { unsafe { acat.free() } }
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!
	defer { unsafe { input.free() } }

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		return error('lexer errors: ${l.errors.len} error(s)')
	}
	acat.pre_parse(tokens, cat.PreParseConfig{ include_builtin: true })!
	mut p := parser.make(
		wtrace: wtrace
		tokens: tokens
		buffer: l.buffer
		facts:  facts
	)
	mut code_ast := p.parse()!
	if p.errors.len > 0 {
		return error('parser errors: ${p.errors.len} error(s)')
	}
	acat.finalize(mut code_ast)!
	if code_ast.has_errors() {
		return error('cat errors: ${code_ast.errors.len} error(s): ${code_ast.errors.map(it.text).join('; ')}')
	}
	return CompileResult{
		facts: facts
		ast:   code_ast
	}
}

fn fn_fqn(stmt ast.DeclStmt, value ast.FnExpr, kind DeclKind) ?string {
	match kind {
		.function {
			if value.is_method {
				return none
			}
			return '${stmt.scope_id}.${stmt.ident}'
		}
		.method {
			if !value.is_method {
				return none
			}
			return value.scope_id()
		}
	}
}

fn body_has_decl(r CompileResult, fqn string, kind DeclKind) bool {
	mut in_body := false
	for stmt_id in r.ast.body {
		stmt := r.ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := r.ast.expr(stmt.value)
			if value is ast.FnExpr {
				found_fqn := fn_fqn(stmt, value, kind) or { continue }
				if found_fqn == fqn {
					in_body = true
					break
				}
			}
		}
	}
	if kind == .method && r.facts.code.has_fn_main {
		in_scopes := fqn in r.facts.scopes
		if in_body != in_scopes {
			panic('body_has_decl: AST/scopes disagree for "${fqn}" (kind=${kind}) - body=${in_body} scopes=${in_scopes}')
		}
	}
	return in_body
}

fn module_has_struct(r CompileResult, ident string) bool {
	for _, mod_ast in r.facts.modules {
		for stmt_id in mod_ast.body {
			stmt := mod_ast.stmt(stmt_id)
			if stmt is ast.UnionOrStructDeclStmt {
				if stmt.ident == ident {
					return true
				}
			}
		}
	}
	return false
}

fn count_nodes(r CompileResult) ExpectedCount {
	mut fn_expr := u32(0)
	mut decl_stmt := u32(0)
	for expr in r.ast.exprs {
		if expr is ast.FnExpr {
			fn_expr++
		}
	}
	for stmt in r.ast.stmts {
		if stmt is ast.DeclStmt {
			decl_stmt++
		}
	}
	return ExpectedCount{
		exprs:     u32(r.ast.exprs.len)
		stmts:     u32(r.ast.stmts.len)
		fn_expr:   fn_expr
		decl_stmt: decl_stmt
	}
}

fn run_group(group string, cases []UnusedTestCase) ! {
	dir := os.join_path(os.real_path(@DIR), group)
	entries := os.ls(dir)!
	mut seen := map[string]bool{}
	for entry in entries {
		if !entry.ends_with('.w') {
			continue
		}
		mut matched := false
		for case in cases {
			if case.file == entry {
				path := os.join_path(dir, entry)
				src := os.read_file(path)!
				r := compile_w_source(src) or {
					assert false, 'compile failed for ${path}: ${err.msg()}'
					return
				}
				actual := count_nodes(r)
				$if dump_unused_counts ? {
					eprintln('${entry}: ${actual}')
				}
				// TODO: counts are still very high figure out a system to test this. Maybe ExpectBelow ExpectAbove or .below/.above enums etc.
				// assert actual == case.expect, '${group}/${entry}: node counts mismatch\n  expected: ${case.expect}\n  actual:   ${actual}'
				case.asserts(r)
				seen[entry] = true
				matched = true
				break
			}
		}
		assert matched, 'no UnusedTestCase for `${group}/${entry}` - add one to the cases list'
	}
	for case in cases {
		assert case.file in seen, 'UnusedTestCase `${case.file}` has no matching `${group}/${case.file}` file'
	}
}

fn test_unused_simple() {
	run_group('simple', [
		UnusedTestCase{
			file:    'remove_unused_top_level_fn.w'
			expect:  ExpectedCount{
				exprs:     434
				stmts:     168
				fn_expr:   21
				decl_stmt: 39
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.main.used', .function)
				assert !body_has_decl(r, 'global.main.unused', .function)
				assert body_has_decl(r, 'global.main.main', .function)
			}
		},
		UnusedTestCase{
			file:    'keep_indirectly_used_fns.w'
			expect:  ExpectedCount{
				exprs:     437
				stmts:     172
				fn_expr:   22
				decl_stmt: 41
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.main.used', .function)
				assert body_has_decl(r, 'global.main.used_indirect', .function)
				assert !body_has_decl(r, 'global.main.dead', .function)
			}
		},
		UnusedTestCase{
			file:    'remove_unused_struct_method.w'
			expect:  ExpectedCount{
				exprs:     442
				stmts:     170
				fn_expr:   21
				decl_stmt: 40
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.main.Point.used_method', .method)
				assert !body_has_decl(r, 'global.main.Point.unused_method', .method)
			}
		},
		UnusedTestCase{
			file:    'remove_unused_method_in_script_mode.w'
			expect:  ExpectedCount{
				exprs:     439
				stmts:     166
				fn_expr:   20
				decl_stmt: 38
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.main.Point.used_method', .method)
				assert !body_has_decl(r, 'global.main.Point.unused_method', .method)
			}
		},
		UnusedTestCase{
			file:    'remove_unused_builtin_array_methods.w'
			expect:  ExpectedCount{
				exprs:     453
				stmts:     164
				fn_expr:   18
				decl_stmt: 38
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.array.__push', .method)
				assert !body_has_decl(r, 'global.array.pop', .method)
				assert !body_has_decl(r, 'global.array.insert', .method)
				assert !body_has_decl(r, 'global.array.delete', .method)
				assert module_has_struct(r, 'Arena') // NOTE: `context.temp_allocator` defaults to mem.Arena
			}
		},
		UnusedTestCase{
			file:    'keep_only_called_builtin_array_methods.w'
			expect:  ExpectedCount{
				exprs:     465
				stmts:     168
				fn_expr:   18
				decl_stmt: 41
			}
			asserts: fn (r CompileResult) {
				assert body_has_decl(r, 'global.array.pop', .method)
				assert body_has_decl(r, 'global.array.delete', .method)
				assert body_has_decl(r, 'global.array.__push', .method)
				assert !body_has_decl(r, 'global.array.insert', .method)
			}
		},
		UnusedTestCase{
			file:    'drop_all_builtin_array_methods_when_unused.w'
			expect:  ExpectedCount{
				exprs:     426
				stmts:     157
				fn_expr:   18
				decl_stmt: 34
			}
			asserts: fn (r CompileResult) {
				for method in ['__push', 'pop', 'insert', 'delete', '__set'] {
					assert !body_has_decl(r, 'global.array.${method}', .method)
				}
			}
		},
	]) or { assert false, 'run_group failed: ${err.msg()}' }
}
