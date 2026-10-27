// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types
import w.facts as _ { Facts }
import w.target
import w.infer as _ { Infer }

// CResult is the output of transpiling a W program to C99.
// c_print_backtrace_c is the C of the builtin `w_print_backtrace` (`-backtrace`), tcc's `-bt` or glibc's `backtrace`.
const c_print_backtrace_c = '#if defined(__TINYC__)
int tcc_backtrace(const char *fmt, ...);
static void w_print_backtrace(void) { tcc_backtrace("backtrace"); }
#elif defined(__GLIBC__)
#include <execinfo.h>
static void w_print_backtrace(void) { void *b[64]; backtrace_symbols_fd(b, backtrace(b, 64), 2); }
#else
static void w_print_backtrace(void) {}
#endif'

pub struct CResult {
pub:
	source    string // the full C source // TODO: not viable longterm...
	cflags    []string
	ldflags   []string
	backtrace bool // `-backtrace`, `build` adds the C compiler flags `w_print_backtrace` needs
}

// ComptimeResult represents results from the C comptime backend.
pub struct ComptimeResult {
pub:
	type types.Type
}

@[params]
pub struct TranspileConfig {
pub:
	comptime_result ?ComptimeResult
}

pub struct Gen {
mut:
	loop_labels map[string]string
	a           &ast.AST          = unsafe { nil }
	facts       &Facts            = unsafe { nil }
	layout      target.DataLayout = target.host_64 // filled from `facts` in `transpile`
	infer       Infer

	defines_b   strings.Builder = strings.new_builder(256) // `$c` `#define` lines, written before the includes
	prologue    strings.Builder = strings.new_builder(1024) // includes and other `$c` lines
	types_b     strings.Builder = strings.new_builder(1024) // typedefs + struct/union/enum bodies
	protos      strings.Builder = strings.new_builder(1024) // function prototypes
	globals     strings.Builder = strings.new_builder(1024) // global variable declarations
	fns         strings.Builder = strings.new_builder(4096) // function bodies
	init_b      strings.Builder = strings.new_builder(1024) // program body (runs in main)
	code_init_b strings.Builder = strings.new_builder(1024) // module global initializers (`x :: f()`)
	pending     strings.Builder = strings.new_builder(256) // C statements to emit before the statement currently being built (e.g. an `or { }` / `!` unwrap)

	indent       int
	tmp          int
	fn_keys      map[string]bool   // set of all function scope_id() keys
	suffix_keys  map[string]string // `.<Type>.<method>` suffix -> first `fn_keys`
	suffix_ready bool              // `suffix_keys` is complete (see `index_suffix_keys`)
	type_scopes  map[string]string // struct/union/enum ident -> the scope id it is declared in
	enum_c_names map[string]string // scope_id.ident -> enum C name
	emitted      map[string]bool   // structs/enums already emitted
	struct_depth int
	elem_types   []types.Type
	cur_ret      ?types.Type // return type of the function currently being emitted
	cur_scope    string      // current scope id

	module_store []ast.AST  // owns the module ASTs copied out of facts.modules
	all_asts     []&ast.AST // main AST + every module AST
	main_ast     &ast.AST = unsafe { nil }

	comptime_result ?ComptimeResult // set for CAT comptime (`$run`, `$if`, ...) compile results

	fn_defs             map[string]FnDef      // fn key -> definition (which AST + the FnExpr)
	nested_fns          []FnDef               // named fns nested in bodies ($load/$code/local fns), in file scope
	deferred_fns        []FnDef               // module fns available to comptime programs
	foreign_vars        map[string]ForeignVar // W ident -> extern C symbol info
	foreign_types       map[string]bool       // type idents marked `@[foreign: <lib>]` (use the real C name, no typedef)
	foreign_type_libs   map[string]string     // `@[foreign: <lib>]` type ident -> library ident
	typedef_types       map[string]bool       // type idents marked `@[typedef]` (emit a C typedef from W fields, keep the C name)
	foreign_c_names     map[string]string     // `@[foreign]` type ident -> `struct X`, or `X` with `@[typedef]`
	clashing_type_names map[string]bool       // struct/union/enum/alias type names declared in more than one scope (same name, different module)
	clash_c_names       map[string]string     // "<name>|<scope_id>" -> scope C name (e.g. w_g_mem_Allocator)
	fn_c_names          map[string]string     // fn scope id -> unique C name
	fn_c_keys           map[string]string     // C fn name -> fn scope id
	local_types         map[string]types.Type // ident -> type for locals/params in the current function (CAT does not always type desugared temps)
	global_types        map[string]types.Type // C name -> type for top-level globals (persists across functions)
	global_c_names      map[string]string     // "<scope_id>.<ident>" of a global -> unique C name
	global_c_keys       map[string]string     // C global name -> "<scope_id>.<ident>"
	ref_params          map[string]bool       // params declared as value map/array but passed as a C pointer (W reference types)
	used_foreign_libs   map[string]bool       // FFI libraries whose `$foreign` symbols are actually emitted
	declared_scopes     []map[string]bool     // C var names declared per open C scope
	uses_runtime_args   bool                  // `wlang -o ...` binary uses `argc`/`argv` for `arguments()`
	owns_ctx            bool                  // function modify `context`
}

// push_scope opens a new C variable scope (entering a `{ }` block).
// bounds_checking returns `true` unless the build has `-no-bounds-checking`.
fn (g &Gen) bounds_checking() bool {
	return !g.facts.env.has_define(w.c_no_bounds_checking_define)
}

fn (mut g Gen) push_scope() {
	g.declared_scopes << map[string]bool{}
}

// pop_scope closes the innermost C variable scope.
fn (mut g Gen) pop_scope() {
	if g.declared_scopes.len > 0 {
		g.declared_scopes.delete_last()
	}
}

// is_declared returns whether `name` is already declared in any open C scope.
fn (g &Gen) is_declared(name string) bool {
	for sc in g.declared_scopes {
		if name in sc {
			return true
		}
	}
	return false
}

fn (mut g Gen) mark_declared(name string) {
	if g.declared_scopes.len == 0 {
		g.declared_scopes << map[string]bool{}
	}
	g.declared_scopes[g.declared_scopes.len - 1][name] = true
}

// ForeignVar is an `x :T: $foreign <lib> [fn] '<sym>'` extern binding.
struct ForeignVar {
	symbol    string
	is_getter bool
	ctype     string
	lib       string
}

// FnDef records where a function is defined.
struct FnDef {
	ai int // index into `all_asts`
	fe ast.FnExpr
}

// transpile returns the C source (and build flags) for the AST `code_ast`.
pub fn transpile(mut code_ast ast.AST, facts &Facts, config TranspileConfig) CResult {
	mut g := Gen{
		a:               code_ast
		comptime_result: config.comptime_result
	}
	unsafe {
		g.facts = facts
		g.infer.facts = facts
	}
	g.layout = facts.data_layout()
	return g.run()
}

fn (mut g Gen) run() CResult {
	// headers for C code `cgen` itself emits
	g.prologue.writeln('#include <stdint.h>')
	g.prologue.writeln('#include <stdbool.h>')
	g.prologue.writeln('#include <stddef.h>')
	g.prologue.writeln('#include <stdio.h>')
	g.prologue.writeln('#include <stdlib.h>')
	g.prologue.writeln('#include <string.h>')
	g.prologue.writeln('#define W_STR(s, n) ((w_string){ .str = (uint8_t*)(s), .len = (n) })') // W string literal
	if g.facts.env.has_define(w.c_backtrace_define) {
		g.prologue.writeln(c_print_backtrace_c)
	}
	main_ast := g.a
	g.main_ast = main_ast
	for _, mod in g.facts.modules {
		if mod.body.len > 0 {
			g.module_store << mod
		}
	}
	for i in 0 .. g.module_store.len {
		g.all_asts << &g.module_store[i]
	}
	g.all_asts << main_ast

	for idx, ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.DeclStmt {
				val := ai.expr(stmt.value)
				if val !is ast.FnExpr && !stmt.foreign.present {
					g.add_global_c_name('${stmt.scope_id}.${stmt.ident}')
				}
				if val is ast.FnExpr {
					key := val.scope_id()
					g.fn_keys[key] = true
					g.fn_defs[key] = FnDef{
						ai: idx
						fe: val
					}
				}
			} else if stmt is ast.EnumDeclStmt {
				if stmt.ident !in g.type_scopes {
					g.type_scopes[stmt.ident] = stmt.scope_id
				}
				if stmt.attributes.has(w.c_attr_foreign) {
					g.foreign_types[stmt.ident] = true
					for attribute in stmt.attributes {
						if attribute.ident == w.c_attr_foreign && attribute.value != ast.c_nothing {
							av := ai.expr(attribute.value)
							if av is ast.IdentExpr {
								g.foreign_type_libs[stmt.ident] = av.value
							} else if lib := ast.expr_literal_string(av) {
								g.foreign_type_libs[stmt.ident] = lib
							}
							break
						}
					}
				}
			} else if stmt is ast.UnionOrStructDeclStmt {
				if stmt.ident !in g.type_scopes {
					g.type_scopes[stmt.ident] = stmt.scope_id
				}
				if stmt.attributes.has('foreign') {
					g.foreign_types[stmt.ident] = true
					g.foreign_c_names[stmt.ident] = if stmt.attributes.has(w.c_attr_typedef) {
						stmt.ident
					} else {
						keyword := if stmt.is_union { c_kw_union } else { c_kw_struct }
						'${keyword} ${stmt.ident}'
					}
					for attribute in stmt.attributes {
						if attribute.ident == w.c_attr_foreign && attribute.value != ast.c_nothing {
							av := ai.expr(attribute.value)
							if av is ast.IdentExpr {
								g.foreign_type_libs[stmt.ident] = av.value
							} else if lib := ast.expr_literal_string(av) {
								g.foreign_type_libs[stmt.ident] = lib
							}
							break
						}
					}
				} else if stmt.attributes.has('typedef') {
					g.typedef_types[stmt.ident] = true
				}
			}
		}
	}

	for idx in 0 .. g.all_asts.len {
		mut m := g.all_asts[idx]
		for eid in 1 .. m.exprs.len {
			e := m.expr(ast.ExprId(u32(eid)))
			if e !is ast.FnExpr {
				continue
			}
			mut fe := e as ast.FnExpr
			if fe.is_method {
				continue
			}
			if fe.is_anonymous && fe.ident == '' {
				fe = ast.FnExpr{
					...fe
					ident: '_anon_${eid}'
				}
				m.set_expr(ast.ExprId(u32(eid)), fe)
			}
			key := fe.scope_id()
			if key in g.fn_keys {
				continue
			}
			g.fn_keys[key] = true
			g.fn_defs[key] = FnDef{
				ai: idx
				fe: fe
			}
			g.nested_fns << FnDef{
				ai: idx
				fe: fe
			}
		}
	}
	g.index_suffix_keys()

	g.collect_clashing_type_names()

	mut fwd := map[string]bool{}
	for ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.UnionOrStructDeclStmt {
				if g.foreign_types[stmt.ident] {
					continue
				}
				keyword := if stmt.is_union { c_kw_union } else { c_kw_struct }
				if g.typedef_types[stmt.ident] {
					alias := stmt.ident
					if fwd[alias] {
						continue
					}
					fwd[alias] = true
					g.types_b.writeln('typedef ${keyword} ${g.typedef_tag(stmt.ident)} ${alias};')
					continue
				}
				name := g.clash_safe_c_name(stmt.ident, stmt.type())
				if fwd[name] {
					continue
				}
				fwd[name] = true
				g.types_b.writeln('typedef ${keyword} ${name} ${name};')
			}
		}
	}

	for ai in g.all_asts {
		unsafe {
			g.a = ai
		}
		for sid in ai.body {
			stmt := ai.stmt(sid)
			match stmt {
				ast.UnionOrStructDeclStmt { g.emit_struct_or_union_type(stmt) }
				ast.EnumDeclStmt { g.emit_enum(stmt) }
				ast.AliasDeclStmt { g.emit_alias(stmt) }
				else {}
			}
		}
	}

	// Modules first so their globals init before main, then:
	// Functions, globals and program body etc.
	g.declared_scopes = [map[string]bool{}] // script/main top-level scope (`emit_fn` saves/restores its own)

	hold_back_module_fns := g.comptime_result != none
	for idx, ai in g.all_asts {
		unsafe {
			g.a = ai
		}
		is_main := ai == main_ast
		if is_main {
			g.init_b.write_string(g.code_init_b.str())
		}
		for sid in ai.body {
			stmt := ai.stmt(sid)
			match stmt {
				ast.UnionOrStructDeclStmt, ast.EnumDeclStmt, ast.AliasDeclStmt, ast.MarkStmt,
				ast.SemicolonStmt {}
				ast.DeclStmt {
					val := ai.expr(stmt.value)
					if val is ast.FnExpr {
						if hold_back_module_fns && !is_main {
							g.deferred_fns << FnDef{
								ai: idx
								fe: val
							}
						} else {
							g.emit_fn(val)
						}
					} else {
						g.emit_global_decl(stmt)
					}
				}
				else {
					if is_main {
						g.local_types = map[string]types.Type{}
						g.ref_params = map[string]bool{}
						g.cur_scope = ai.scope_id
						g.indent = 1
						if g.comptime_result != none && sid == ai.body.last()
							&& stmt is ast.ExprStmt {
							g.gen_comptime_result(mut g.init_b, stmt.expr)
						} else {
							g.gen_stmt(mut g.init_b, sid)
						}
						g.indent = 0
					} else if ast.is_module_init_stmt(ai, sid) {
						// desugared module global initializer (`tab :: [1, 2]` -> `__new_array` + `__push` calls)
						g.local_types = map[string]types.Type{}
						g.ref_params = map[string]bool{}
						g.cur_scope = ai.scope_id
						g.indent = 1
						g.gen_stmt(mut g.code_init_b, sid)
						g.indent = 0
					}
				}
			}
		}
	}

	if g.comptime_result == none {
		for nf in g.nested_fns {
			unsafe {
				g.a = g.all_asts[nf.ai]
			}
			g.emit_fn(nf.fe)
		}
	}
	g.a = main_ast

	globals_text := g.globals.str()
	fns_text := g.fns.str()
	g.init_b.write_string(g.code_init_b.str())
	init_text := g.init_b.str()
	included_protos, included_fns := g.emit_referenced_nested_fns(globals_text + fns_text +
		init_text)

	cflags, ldflags := g.collect_flags()

	mut out := strings.new_builder(16384)
	out.writeln('// Generated by the W C transpiler. Do not edit.')
	out.write_string(g.defines_b.str())
	out.write_string(g.prologue.str())
	out.writeln('')
	out.write_string(g.types_b.str())
	out.writeln('')
	// Small C runtime helpers (emitted after the `w_string` type is defined) TODO: CAT generated??
	out.writeln('static inline bool w_str_eq(w_string a, w_string b) { return a.len == b.len && (a.len == 0 || memcmp(a.str, b.str, a.len) == 0); }')
	out.writeln('static inline int w_str_cmp(w_string a, w_string b) { uint32_t n = a.len < b.len ? a.len : b.len; int r = n ? memcmp(a.str, b.str, n) : 0; return r ? r : (a.len < b.len ? -1 : a.len > b.len); }')
	out.writeln('static inline w_string w_str_cat(w_string a, w_string b) { uint32_t n = a.len + b.len; uint8_t* p = (uint8_t*)malloc(n + 1); if (a.len) memcpy(p, a.str, a.len); if (b.len) memcpy(p + a.len, b.str, b.len); p[n] = 0; return (w_string){ .str = p, .len = n }; }')

	out.writeln('static inline bool w_cmp_lt_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a <  b; }')
	out.writeln('static inline bool w_cmp_le_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a <= b; }')
	out.writeln('static inline bool w_cmp_gt_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a >  b; }')
	out.writeln('static inline bool w_cmp_ge_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a >= b; }')
	out.writeln('static inline bool w_cmp_eq_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a == b; }')
	out.writeln('static inline bool w_cmp_ne_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a != b; }')
	if g.bounds_checking() {
		out.writeln('static inline void* w_array_at(w_array a, int64_t i) { if (i < 0 || i >= a.len) { fprintf(stderr, "--- W panic ---\\narray index %lld out of range 0..%lld\\n", (long long)i, (long long)a.len); exit(1); } return (uint8_t*)a.data + i * a.elem_size; }')
	} else {
		out.writeln('static inline void* w_array_at(w_array a, int64_t i) { return (uint8_t*)a.data + i * a.elem_size; }')
	}
	out.writeln('')
	out.write_string(globals_text)
	out.writeln('')
	out.write_string(g.protos.str())
	out.write_string(included_protos)
	out.writeln('')
	out.write_string(fns_text)
	out.write_string(included_fns)
	out.writeln('')
	out.writeln('int main(int argc, char** argv) {')
	out.writeln('\t(void)argc; (void)argv;')
	if g.uses_runtime_args {
		// for runtime `arguments()` (see emit_runtime_arguments)
		out.writeln('\t__w_prog_argc = argc;')
		out.writeln('\t__w_prog_argv = (${c_ty_u8}**)argv;')
	}
	// implicit `context` on stack from `main` passed by reference
	out.writeln('\t${c_ty_context} ${c_ctx_own_var} = {0};')
	out.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	out.writeln('\t(void)${c_ctx_var};')
	out.write_string(init_text)
	out.writeln('\treturn 0;')
	out.writeln('}')

	return CResult{
		source:    out.str()
		cflags:    cflags
		ldflags:   ldflags
		backtrace: g.facts.env.has_define(w.c_backtrace_define)
	}
}

fn (mut g Gen) emit_referenced_nested_fns(code string) (string, string) {
	if g.comptime_result == none {
		return '', ''
	}
	mut pending := g.nested_fns.clone()
	pending << g.deferred_fns
	if pending.len == 0 {
		return '', ''
	}
	mut by_c_name := map[string][]int{}
	for i, fd in pending {
		by_c_name[g.unique_fn_c_name(fd.fe.scope_id())] << i
	}
	mut emitted := []bool{len: pending.len}
	mut protos := strings.new_builder(4096)
	mut bodies := strings.new_builder(16384)
	mut scan := code
	for scan != '' {
		mut round := strings.new_builder(4096)
		for name in c_idents(scan) {
			for i in by_c_name[name] {
				if emitted[i] {
					continue
				}
				emitted[i] = true
				unsafe {
					g.a = g.all_asts[pending[i].ai]
				}
				saved_fns := g.fns
				saved_protos := g.protos
				g.fns = strings.new_builder(1024)
				g.protos = strings.new_builder(256)
				g.emit_fn(pending[i].fe)
				protos.write_string(g.protos.str())
				round.write_string(g.fns.str())
				g.fns = saved_fns
				g.protos = saved_protos
			}
		}
		scan = round.str()
		bodies.write_string(scan)
	}
	return protos.str(), bodies.str()
}

fn c_idents(code string) []string {
	mut names := map[string]bool{}
	mut i := 0
	for i < code.len {
		if !is_c_ident_char(code[i]) {
			i++
			continue
		}
		start := i
		for i < code.len && is_c_ident_char(code[i]) {
			i++
		}
		names[code[start..i]] = true
	}
	return names.keys()
}

fn is_c_ident_char(c u8) bool {
	return c.is_alnum() || c == `_`
}

fn c_directive(text string) string {
	if !text.starts_with('#') {
		return ''
	}
	rest := text[1..].trim_space()
	mut end := 0
	for end < rest.len && rest[end] >= `a` && rest[end] <= `z` {
		end++
	}
	return rest[..end]
}

fn (mut g Gen) collect_flags() ([]string, []string) {
	mut cflags := []string{}
	mut ldflags := []string{}
	mut cond_depth := 0 // nesting of `#if`/`#ifdef`/`#ifndef` in the `$c` lines
	for f in g.facts.c_flags {
		if f.lib !in g.used_foreign_libs {
			continue
		}
		text := f.text.trim_space()
		match f.kind {
			.cflag {
				cflags << text.split(' ').filter(it.trim_space() != '')
			}
			.ldflag {
				ldflags << text.split(' ').filter(it.trim_space() != '')
			}
			.line {
				directive := c_directive(text)
				if directive in ['if', 'ifdef', 'ifndef'] {
					cond_depth++
				} else if directive == 'endif' {
					cond_depth--
				}
				if directive == 'define' && cond_depth == 0 {
					g.defines_b.writeln(text)
				} else {
					g.prologue.writeln(text) // #include / raw C line
				}
			}
		}
	}
	return cflags, ldflags
}
