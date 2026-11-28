// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strings
$import w
$import w.ast
$import w.cc
$import w.types
$import w.facts
$import w.target
$import w.infer

// c_print_backtrace_c is the C of the builtin `w_print_backtrace` (`-backtrace`), tcc's `-bt`, glibc's `backtrace` or Android's `_Unwind_Backtrace` (logcat).
c_print_backtrace_c :: '#if defined(__TINYC__)
int tcc_backtrace(const char *fmt, ...);
static void w_print_backtrace(void) { tcc_backtrace("backtrace"); }
#elif defined(__GLIBC__)
#include <execinfo.h>
static void w_print_backtrace(void) { void *b[64]; backtrace_symbols_fd(b, backtrace(b, 64), 2); }
#elif defined(__ANDROID__)
#include <unwind.h>
#include <dlfcn.h>
#include <android/log.h>
#ifdef APPNAME
#define W_BACKTRACE_TAG APPNAME
#else
#define W_BACKTRACE_TAG "W"
#endif
static _Unwind_Reason_Code w_print_backtrace_frame(struct _Unwind_Context *ctx, void *depth) {
	void *pc = (void*)_Unwind_GetIP(ctx);
	if (pc == 0 || ++*(int*)depth > 64) { return _URC_END_OF_STACK; }
	Dl_info info;
	const char *name = dladdr(pc, &info) && info.dli_sname ? info.dli_sname : "?";
	__android_log_print(ANDROID_LOG_ERROR, W_BACKTRACE_TAG, "  %p %s", pc, name);
	return _URC_NO_REASON;
}
static void w_print_backtrace(void) { int depth = 0; _Unwind_Backtrace(w_print_backtrace_frame, &depth); }
#else
static void w_print_backtrace(void) {}
#endif'

// CResult is the output of transpiling a W program to C99.
pub struct CResult {
	source    string // the full C source // TODO: not viable longterm...
	parts     []string // the same program as C files compiled separately (in parallel) and linked, empty if it is one
	flags     cc.Flags // flags of the `$c` blocks of the used `$foreign` libraries (`$flag`)
	backtrace bool // `-backtrace`, `build` adds the C compiler flags `w_print_backtrace` needs
	meta      w.ProgramMetaData // from CAT (`collect_meta`)
}

// clone returns a copy of `r` allocated via `al`.
pub fn (r CResult) clone(al mem.Allocator) CResult {
	parts := []string{cap: r.parts.len, @allocator: al}
	for p in r.parts {
		parts << p.clone(al)
	}
	return CResult{
		source:    r.source.clone(al)
		parts:     parts
		flags:     r.flags.clone(al)
		backtrace: r.backtrace
		meta:      r.meta.clone(al)
	}
}

// free frees `r`, allocated via `al` (see `transpile`).
pub fn (r &CResult) free(al mem.Allocator) {
	alloc :: __pick_allocator(al, context.@allocator)
	free_nonempty(r.source, alloc)
	for p in r.parts {
		free_nonempty(p, alloc)
	}
	r.parts.free()
	r.flags.free(alloc)
	r.meta.free(alloc)
}

// free_nonempty frees `s` via `al` unless it is empty (an empty clone can be a static string).
fn free_nonempty(s string, al mem.Allocator) {
	if s.len > 0 {
		al.free(s.str)
	}
}

// ComptimeResult represents results from the C comptime backend.
pub struct ComptimeResult {
	type types.TypeId
}

@[params]
pub struct TranspileConfig {
	comptime_result ComptimeResult
	is_split_build  bool // see `is_split_build`
	allocator       mem.Allocator
}

@[inline]
pub fn (g &Gen) set_ai(i int) {
	g.ai = i
	g.a = g.all_asts[i]
}

pub struct Gen {
	loop_labels         #[string]string
	goto_labels         #[string]bool // C `goto` labels
	is_split_build      bool
	a                   &ast.Ast = nil
	facts               &facts.Facts = nil
	layout              target.DataLayout // filled from `facts` in `transpile`

	inferrer            infer.Infer
	types_reg           &types.Types = nil
	allocator           mem.Allocator

	defines_b           strings.Builder // `$c` `#define` lines, written before the includes
	prologue            strings.Builder // includes and other `$c` lines
	types_b             strings.Builder // typedefs + struct/union/enum bodies
	protos              strings.Builder // function prototypes
	globals             strings.Builder // global variable declarations
	fns                 strings.Builder // function bodies
	init_b              strings.Builder // program body (runs in main)
	main_b              strings.Builder // program entry statements via `MarkKind.main_start` (calls `main`)
	is_shared           bool // `-shared` library build (see `write_library_entry`)
	code_init_b         strings.Builder // module global initializers (`x :: f()`)
	main_ai             int // index of main AST in `all_asts`
	pending             strings.Builder // C statements to emit before the statement currently being built (e.g. an `or { }` / `!` unwrap)
	ref_assigns         #[string]RefAssign // `assign_to` targets of `gen_branch_body`
	ref_tmps            []string // declarations of temporaries of `gen_ref_tmp`
	ref_arg_depth       int // `gen_if_ref` calls of arguments in progress

	indent              int
	tmp                 int
	fn_keys             #[string]bool // set of all function scope_id() keys
	fn_names            #[string]bool // last segments of `fn_keys` (fast miss in `resolve_fn_key`)
	suffix_keys         #[string]string // `.<Type>.<method>` suffix -> first `fn_keys`
	suffix_ready        bool // `suffix_keys` is complete (see `index_suffix_keys`)
	type_scopes         #[string]string // struct/union/enum ident -> the scope id it is declared in
	enum_c_names        #[string]string // scope_id.ident -> enum C name
	emitted             #[string]bool // structs/enums already emitted
	struct_decls        #[string]TypeDeclAt // `ident` and `ident|scope_id` -> first struct/union declaration
	enum_decls          #[string]TypeDeclAt // `ident` and `ident|scope_id` -> first enum declaration
	alias_decls         #[string]TypeDeclAt // `ident` -> first alias declaration
	struct_depth        int
	elem_types          []types.TypeId
	cur_ret             types.TypeId // return type of the function currently being emitted
	cur_scope           string // current scope id

	all_asts            []&ast.Ast // main AST + every module AST
	ai                  int

	comptime_result     ComptimeResult // set for CAT comptime (`$run`, `$if`, ...) compile results

	fn_defs             #[string]FnDef // fn key -> definition (which AST + the FnExpr)
	nested_fns          []FnDef // named fns nested in bodies ($load/$code/local fns), in file scope
	deferred_fns        []FnDef // module fns available to comptime programs
	foreign_vars        #[string]ForeignVar // W ident -> extern C symbol info
	foreign_types       #[string]bool // type idents marked `@[foreign: <lib>]` (use the real C name, no typedef)
	foreign_type_libs   #[string]string // `@[foreign: <lib>]` type ident -> library ident
	typedef_types       #[string]bool // type idents marked `@[typedef]` (emit a C typedef from W fields, keep the C name)
	foreign_c_names     #[string]string // `@[foreign]` type ident -> `struct X`, or `X` with `@[typedef]`
	clashing_type_names #[string]bool // struct/union/enum/alias type names declared in more than one scope (same name, different module)
	clash_c_names       #[string]string // "<name>|<scope_id>" -> scope C name (e.g. w_g_mem_Allocator)
	fn_c_names          #[string]string // fn scope id -> unique C name
	fn_c_keys           #[string]string // C fn name -> fn scope id
	local_types         #[string]types.TypeId // ident -> type for locals/params in current function (CAT does not always type desugared temps)
	global_types        #[string]types.TypeId // C name -> type for top-level globals (persists across functions)
	global_c_names      #[string]string // "<scope_id>.<ident>" of a global -> unique C name
	global_idents       #[string]bool // the idents of `global_c_names` (other idents are no globals)
	var_mangles         #[string]string // `mangled_var` results
	type_mangles        #[string]string // `mangled_type` results
	global_c_keys       #[string]string // C global name -> "<scope_id>.<ident>"
	ref_params          #[string]bool // params declared as value map/array but passed as a C pointer (W reference types)
	used_foreign_libs   #[string]bool // FFI libraries whose `$foreign` symbols are actually emitted
	declared_scopes     []#[string]bool // C var names declared per open C scope
	uses_runtime_args   bool // `wlang -o ...` binary uses `argc`/`argv` for `arguments()`
	has_exports         bool // program has `@[export]`s or is a `-shared` library
	owns_ctx            bool // function modify `context`
	has_closures        bool // program has fn literals capturing variables
	closure_envs        #[string][]types.TypeId // closure C name -> captured types (see `closure_env`)
	cur_captures        #[string]bool // captured variables of the closure being emitted. `true` by-reference
}

// push_scope opens a new C variable scope (entering a `{ }` block).
// bounds_checking returns `true` unless the build has `-no-bounds-checking`.
@[inline]
fn (g &Gen) bounds_checking() bool {
	return !g.facts.env.has_define(w.c_no_bounds_checking_define)
}

fn (g &Gen) push_scope() {
	g.declared_scopes << #[string]bool{@allocator: g.allocator}
}

fn (g &Gen) pop_scope() {
	if g.declared_scopes.len > 0 {
		sc := g.declared_scopes.pop()
		sc.free()
	}
}

fn (g &Gen) is_declared(name string) bool {
	for sc in g.declared_scopes {
		if name in sc {
			return true
		}
	}
	return false
}

fn (g &Gen) mark_declared(name string) {
	if g.declared_scopes.len == 0 {
		g.push_scope()
	}
	g.declared_scopes[g.declared_scopes.len - 1][name] = true
}

// unused_var_cast returns the `(void)` cast of C var `name` written after its declaration if `is_used` is `false`.
fn unused_var_cast(name string, is_used bool, al mem.Allocator) string {
	return if is_used { '' } else { ' (void)${name};'@(al) }
}

fn (g &Gen) free_declared_scopes() {
	for sc in g.declared_scopes {
		sc.free()
	}
	g.declared_scopes.free()
}

// ForeignVar is an `x :T: $foreign <lib> [fn] '<sym>'` extern binding.
struct ForeignVar {
	symbol    string
	is_getter bool
	ctype     string
	lib       string
}

// FnDef records where a function is defined.
pub struct FnDef {
	ai int // index into `all_asts`
	fe ast.ExprId
}

struct TypeDeclAt {
	ai  int // index into `all_asts`
	sid ast.StmtId
}

// transpile returns the C source (and build flags) for the AST `code_ast`, allocated via `config.allocator`.
pub fn transpile(code_ast &ast.Ast, code_facts &facts.Facts, config TranspileConfig) CResult {
	// the generator allocates everything in an arena, only the result is copied out
	ar := mem.make_arena(grow: true, allocator: config.allocator)
	defer {
		ar.free()
	}
	al := ar.allocator()
	res := CResult{}
	push_context {
		context.@allocator = al
		res = transpile_with(code_ast, code_facts, config, al).clone(config.allocator)
	}
	return res
}

fn transpile_with(code_ast &ast.Ast, code_facts &facts.Facts, config TranspileConfig, al mem.Allocator) CResult {
	g := new_gen(code_ast, code_facts, al)
	g.comptime_result = config.comptime_result
	g.is_split_build = config.is_split_build
	g.is_shared = config.comptime_result.type == 0 && code_facts.env.has_define(w.c_shared_define)
	return g.run()
}

// new_gen returns a new heapo allocated generator for the program `code_ast`, allocated via `al`.
pub fn new_gen(code_ast &ast.Ast, code_facts &facts.Facts, al mem.Allocator) &Gen {
	alloc :: __pick_allocator(al, context.@allocator)
	g := &Gen{
		a:                   code_ast
		facts:               code_facts
		types_reg:           code_facts.types_reg
		inferrer:            infer.make_infer(code_facts, code_facts.types_reg)
		allocator:           alloc
		defines_b:           strings.new_builder(256, alloc)
		prologue:            strings.new_builder(1024, alloc)
		types_b:             strings.new_builder(1024, alloc)
		protos:              strings.new_builder(1024, alloc)
		globals:             strings.new_builder(1024, alloc)
		fns:                 strings.new_builder(4096, alloc)
		init_b:              strings.new_builder(1024, alloc)
		main_b:              strings.new_builder(256, alloc)
		code_init_b:         strings.new_builder(1024, alloc)
		pending:             strings.new_builder(256, alloc)
		ref_assigns:         #[string]RefAssign{@allocator: alloc}
		ref_tmps:            []string{@allocator: alloc}
		fn_keys:             #[string]bool{@allocator: alloc}
		fn_names:            #[string]bool{@allocator: alloc}
		loop_labels:         #[string]string{@allocator: alloc}
		suffix_keys:         #[string]string{@allocator: alloc}
		type_scopes:         #[string]string{@allocator: alloc}
		enum_c_names:        #[string]string{@allocator: alloc}
		emitted:             #[string]bool{@allocator: alloc}
		struct_decls:        #[string]TypeDeclAt{@allocator: alloc}
		enum_decls:          #[string]TypeDeclAt{@allocator: alloc}
		alias_decls:         #[string]TypeDeclAt{@allocator: alloc}
		elem_types:          []types.TypeId{@allocator: alloc}
		all_asts:            []&ast.Ast{@allocator: alloc}
		fn_defs:             #[string]FnDef{@allocator: alloc}
		nested_fns:          []FnDef{@allocator: alloc}
		deferred_fns:        []FnDef{@allocator: alloc}
		foreign_vars:        #[string]ForeignVar{@allocator: alloc}
		foreign_types:       #[string]bool{@allocator: alloc}
		foreign_type_libs:   #[string]string{@allocator: alloc}
		typedef_types:       #[string]bool{@allocator: alloc}
		foreign_c_names:     #[string]string{@allocator: alloc}
		clashing_type_names: #[string]bool{@allocator: alloc}
		clash_c_names:       #[string]string{@allocator: alloc}
		fn_c_names:          #[string]string{@allocator: alloc}
		fn_c_keys:           #[string]string{@allocator: alloc}
		local_types:         #[string]types.TypeId{@allocator: alloc}
		global_types:        #[string]types.TypeId{@allocator: alloc}
		global_c_names:      #[string]string{@allocator: alloc}
		global_idents:       #[string]bool{@allocator: alloc}
		var_mangles:         #[string]string{@allocator: alloc}
		type_mangles:        #[string]string{@allocator: alloc}
		global_c_keys:       #[string]string{@allocator: alloc}
		ref_params:          #[string]bool{@allocator: alloc}
		used_foreign_libs:   #[string]bool{@allocator: alloc}
		declared_scopes:     []#[string]bool{cap: 16, @allocator: alloc}
		goto_labels:         #[string]bool{@allocator: alloc}
		closure_envs:        #[string][]types.TypeId{@allocator: alloc}
		cur_captures:        #[string]bool{@allocator: alloc}
		@allocator:          alloc
	}
	g.layout = code_facts.data_layout()
	return g
}

fn (g &Gen) run() CResult {
	al := g.allocator
	// headers for C code `cgen` itself emits
	g.prologue.writeln('#include <stdint.h>')
	g.prologue.writeln('#include <stdbool.h>')
	g.prologue.writeln('#include <stddef.h>')
	g.prologue.writeln('#include <stdio.h>')
	g.prologue.writeln('#include <stdlib.h>')
	g.prologue.writeln('#include <string.h>')
	g.prologue.writeln('#define W_STR(s, n) ((w_string){ .str = (uint8_t*)(s), .len = (n) })') // W string literal
	g.prologue.writeln(c_noreturn_c)
	g.prologue.writeln(c_asm_sym_c)
	if g.facts.env.has_define(w.c_backtrace_define) {
		g.prologue.writeln(c_print_backtrace_c)
	}
	g.prepare()
	main_ai := g.main_ai
	if g.is_shared {
		g.emit_export_protos()
		g.protos.writeln('${c_export_attr} void ${c_init_fn}(void);')
		g.protos.writeln('${c_export_attr} int ${c_main_entry_fn}(int argc, char** argv);')
	}
	if g.has_closures {
		g.emit_closure_runtime()
	}

	fwd := #[string]bool{@allocator: al}
	saved_ai_3 := g.ai
	for ai_idx_3, ai in g.all_asts {
		g.set_ai(ai_idx_3)
		for sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .struct_decl {
				sd := g.a.struct_decl_data(stmt)
				if g.foreign_types[sd.ident] {
					continue
				}
				keyword :: if sd.is_union { c_kw_union } else { c_kw_struct }
				if g.typedef_types[sd.ident] {
					alias_name := sd.ident
					if fwd[alias_name] {
						continue
					}
					fwd[alias_name] = true
					g.types_b.writeln('typedef ${keyword} ${g.typedef_tag(sd.ident)} ${alias_name};')
					continue
				}
				name := g.clash_safe_c_name(sd.ident, ast.struct_decl_type(g.types_reg, sd))
				if fwd[name] {
					continue
				}
				fwd[name] = true
				g.types_b.writeln('typedef ${keyword} ${name} ${name};')
			}
		}
	}
	g.set_ai(saved_ai_3)

	saved_ai_4 := g.ai
	for i, ai in g.all_asts {
		g.set_ai(i)
		for sid in ai.body {
			stmt := g.a.stmt(sid)
			match stmt.kind {
				.struct_decl { g.emit_struct_or_union_type(stmt) }
				.enum_decl { g.emit_enum(stmt) }
				.alias_decl { g.emit_alias(stmt) }
				else {}
			}
		}
	}
	g.set_ai(saved_ai_4)

	// Modules first so their globals init before main, then:
	// Functions, globals and program body etc.
	g.free_declared_scopes()
	g.declared_scopes = []#[string]bool{cap: 16, @allocator: g.allocator} // script/main top-level scope (`emit_fn` saves/restores its own)
	g.push_scope()

	hold_back_module_fns :: g.comptime_result.type != 0
	is_main_part := false
	saved_ai_5 := g.ai
	for idx, ai in g.all_asts {
		g.set_ai(idx)
		is_main :: idx == main_ai
		if is_main {
			g.init_b.write_bytes(g.code_init_b)
			g.code_init_b.clear()
		}
		for sid in ai.body {
			stmt := g.a.stmt(sid)
			if is_main && stmt.kind == .mark && stmt.data.mark.mark_kind == .main_start {
				is_main_part = true
			}
			match stmt.kind {
				.struct_decl, .enum_decl, .alias_decl, .mark, .semicolon {}
				.decl {
					val := g.a.expr(stmt.data.decl.value)
					if val.kind == .fn_expr {
						if hold_back_module_fns && !is_main {
							g.deferred_fns << FnDef{
								ai: idx
								fe: stmt.data.decl.value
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
						g.local_types.clear()
						g.ref_params.clear()
						g.cur_scope = ai.scope_id
						g.indent = 1
						if g.comptime_result.type != 0 && sid == ai.body[ai.body.len - 1] && stmt.kind == .return_stmt {
							g.gen_comptime_result(g.init_b, stmt.data.es.expr)
						} else if is_main_part {
							g.gen_stmt(g.main_b, sid)
						} else {
							g.gen_stmt(g.init_b, sid)
						}
						g.indent = 0
					} else if ast.is_module_init_stmt(ai, sid) {
						// desugared module global initializer (`tab :: [1, 2]` -> `__new_array` + `__push` calls)
						g.local_types.clear()
						g.ref_params.clear()
						g.cur_scope = ai.scope_id
						g.indent = 1
						g.gen_stmt(g.code_init_b, sid)
						g.indent = 0
					}
				}
			}
		}
	}
	g.set_ai(saved_ai_5)

	if g.comptime_result.type == 0 {
		g.emit_nested_fns()
	}
	g.set_ai(main_ai)
	if g.has_exports {
		g.emit_export_context_init()
	}

	// views of the builders (they live as long as `g`): the output is copied once, into `out`
	globals_text := builder_view(g.globals)
	fns_text := builder_view(g.fns)
	g.init_b.write_bytes(g.code_init_b)
	g.code_init_b.clear()
	init_text := builder_view(g.init_b)
	main_text := builder_view(g.main_b)
	included :: if g.comptime_result.type != 0 {
		g.emit_referenced_nested_fns('${globals_text}${fns_text}${init_text}${main_text}'@(al))
	} else {
		EmitReferencedNestedFnsRetRes{}
	}
	included_protos := included.protos
	included_fns := included.bodies

	flags :: g.collect_flags()

	out := strings.new_builder(int(g.defines_b.len + g.prologue.len + g.types_b.len + g.protos.len) + int(globals_text.len + fns_text.len + init_text.len + included_protos.len + included_fns.len) + 16384, al)
	out.writeln('// Generated by the W C transpiler. Do not edit.')
	out.write_bytes(g.defines_b)
	out.write_bytes(g.prologue)
	if g.has_closures {
		out.writeln(c_closure_prologue_c)
	}
	out.writeln('')
	out.write_bytes(g.types_b)
	out.writeln('')
	out.writeln('#if defined(__GNUC__) || defined(__TINYC__)')
	out.writeln('#define W_UNUSED __attribute__((unused))')
	out.writeln('#else')
	out.writeln('#define W_UNUSED')
	out.writeln('#endif')
	// Small C runtime helpers (emitted after the `w_string` type is defined) TODO: CAT generated??
	out.writeln('W_UNUSED static inline bool w_str_eq(w_string a, w_string b) { return a.len == b.len && (a.len == 0 || memcmp(a.str, b.str, a.len) == 0); }')
	out.writeln('W_UNUSED static inline int w_str_cmp(w_string a, w_string b) { uint32_t n = a.len < b.len ? a.len : b.len; int r = n ? memcmp(a.str, b.str, n) : 0; return r ? r : (a.len < b.len ? -1 : a.len > b.len); }')
	out.writeln('W_UNUSED static inline w_string w_str_cat(w_string a, w_string b) { uint32_t n = a.len + b.len; uint8_t* p = (uint8_t*)malloc(n + 1); if (a.len) memcpy(p, a.str, a.len); if (b.len) memcpy(p + a.len, b.str, b.len); p[n] = 0; return (w_string){ .str = p, .len = n }; }')

	out.writeln('W_UNUSED static inline bool w_cmp_lt_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a <  b; }')
	out.writeln('W_UNUSED static inline bool w_cmp_le_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a <= b; }')
	out.writeln('W_UNUSED static inline bool w_cmp_gt_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a >  b; }')
	out.writeln('W_UNUSED static inline bool w_cmp_ge_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a >= b; }')
	out.writeln('W_UNUSED static inline bool w_cmp_eq_iu(int64_t a, uint64_t b) { return a < 0 ? false : (uint64_t)a == b; }')
	out.writeln('W_UNUSED static inline bool w_cmp_ne_iu(int64_t a, uint64_t b) { return a < 0 ? true  : (uint64_t)a != b; }')
	if g.bounds_checking() {
		out.writeln('W_UNUSED static inline void* w_array_at(w_array a, int64_t i) { if (i < 0 || i >= a.len) { fprintf(stderr, "--- W panic ---\\narray index %lld out of range 0..%lld\\n", (long long)i, (long long)a.len); exit(1); } return (uint8_t*)a.data + i * a.elem_size; }')
		out.writeln('W_UNUSED static void w_array_oob(int64_t i, int64_t len) { fprintf(stderr, "--- W panic ---\\narray index %lld out of range 0..%lld\\n", (long long)i, (long long)len); exit(1); }')
	} else {
		out.writeln('W_UNUSED static inline void* w_array_at(w_array a, int64_t i) { return (uint8_t*)a.data + i * a.elem_size; }')
	}
	out.writeln('')
	head_len := int(out.len)
	out.write_string(globals_text)
	out.writeln('')
	out.write_bytes(g.protos)
	out.write_string(included_protos)
	out.writeln('')
	out.write_string(fns_text)
	out.write_string(included_fns)
	out.writeln('')
	entry_start := int(out.len)
	if g.is_shared {
		g.write_library_entry(out, init_text, main_text)
	} else {
		out.writeln('int main(int argc, char** argv) {')
		g.write_entry_args(out)
		write_entry_context(out)
		out.write_string(init_text)
		out.write_string(main_text)
		out.writeln('\treturn 0;')
		out.writeln('}')
	}

	source := out.clone(al)
	parts := []string{@allocator: al}
	if g.is_split_build && c_parts > 1 && fns_text.len > c_parts_min_bytes {
		// first part contains globals, entry functions (`main`) and nested functions, others declare globals.
		// All parts contain the types and prototypes.
		// NOTE: `emit_fn` does not emit `static` or `inline` functions
		head := w.str_view(source, 0, head_len)
		protos := g.protos.clone(al)
		chunks :: c_split_fns(fns_text, c_parts, al)
		entry_text := w.str_view(source, entry_start, int(source.len))
		for i, chunk in chunks {
			p := strings.new_builder(int(head.len) + int(protos.len) + int(chunk.len) + 4096, al)
			p.write_string(head)
			p.write_string(c_globals(globals_text, i > 0, al))
			p.writeln('')
			p.write_string(protos)
			p.write_string(included_protos)
			p.writeln('')
			p.write_string(chunk)
			if i == 0 {
				p.write_string(included_fns)
				p.write_string(entry_text)
			}
			parts << p.clone(al)
			p.free()
		}
	}
	return CResult{
		source:    source
		parts:     parts
		flags:     flags
		backtrace: g.facts.env.has_define(w.c_backtrace_define)
	}
}

// write_entry_args writes statements of entry functions to `out`.
fn (g &Gen) write_entry_args(out strings.Builder) {
	out.writeln('\t(void)argc; (void)argv;')
	if g.uses_runtime_args {
		// for runtime `arguments()` (see emit_runtime_arguments)
		out.writeln('\t__w_prog_argc = argc;')
		out.writeln('\t__w_prog_argv = (${c_ty_u8}**)argv;')
	}
}

// write_entry_context writes declaration of the zeroed `context` of entry functions to `out`.
fn write_entry_context(out strings.Builder) {
	// implicit `context` on stack from `main` passed by-reference
	out.writeln('\t${c_ty_context} ${c_ctx_own_var} = {0};')
	out.writeln('\t${c_ty_context}* ${c_ctx_var} = &${c_ctx_own_var};')
	out.writeln('\t(void)${c_ctx_var};')
}

// write_library_entry writes `__w_init` for (global) initializers to `out`.
// write_library_entry also writes `init_text` once and `__w_main` that runs `main_text` (call of `main`).
fn (g &Gen) write_library_entry(out strings.Builder, init_text string, main_text string) {
	out.writeln('static void ${c_init_globals_fn}(void) {')
	write_entry_context(out)
	out.write_string(init_text)
	out.writeln('}')
	// NOTE: we use C11 atomics instead of `pthread_once`.
	// all W programs include `<stdatomic.h>` (via `mem`) and  `pthread_once` needs `-lpthread` on
	// glibc < 2.34 and `InitOnceExecuteOnce` on Windows.

	// NOTE: Atomic states:
	// 1 == "running"
	// 2 == "done"
	out.writeln('#include <stdatomic.h>')
	out.writeln('static atomic_int ${c_init_state_var} = 0;')
	out.writeln('${c_export_attr} void ${c_init_fn}(void) {')
	out.writeln('\tint expected = 0;')
	out.writeln('\tif (atomic_compare_exchange_strong(&${c_init_state_var}, &expected, 1)) {')
	out.writeln('\t\t${c_init_globals_fn}();')
	out.writeln('\t\tatomic_store(&${c_init_state_var}, 2);')
	out.writeln('\t} else {')
	out.writeln('\t\twhile (atomic_load(&${c_init_state_var}) != 2) {}')
	out.writeln('\t}')
	out.writeln('}')
	out.writeln('${c_export_attr} int ${c_main_entry_fn}(int argc, char** argv) {')
	g.write_entry_args(out)
	out.writeln('\t${c_init_fn}();')
	write_entry_context(out)
	out.writeln('\t${c_export_context_init_fn}(${c_ctx_var});')
	out.write_string(main_text)
	out.writeln('\treturn 0;')
	out.writeln('}')
}

c_parts :: 3 // how many C files program can be compiled in parallel
c_parts_min_bytes :: 262144 // limit for when a C file is attempted as a separate/parallel compile

// builder_view returns the bytes of `b` as a string, valid while `b` is not changed.
fn builder_view(b strings.Builder) string {
	return string{
		str: &u8(b.data)
		len: u32(b.len)
	}
}

fn c_globals(globals string, is_extern bool, al mem.Allocator) string {
	b := strings.new_builder(int(globals.len) * 2 + 16, al)
	start := 0
	n :: int(globals.len)
	for start < n {
		end := start
		for end < n && globals.str[end] != `\n` {
			end++
		}
		line := w.str_view(globals, start, end)
		if line.starts_with('static ') {
			line = w.str_view(line, 7, int(line.len))
		}
		if line.len > 0 {
			if is_extern {
				b.write_string('extern ')
			}
			b.write_string(line)
		}
		b.write_byte(`\n`)
		start = end + 1
	}
	s :: b.clone(al)
	b.free()
	return s
}

// c_split_fns splits the fn definitions `fns` into `n` parts of about the same size, between top-level fns.
fn c_split_fns(fns string, n int, al mem.Allocator) []string {
	out := []string{cap: n, @allocator: al}
	start := 0
	total := int(fns.len)
	for k := 1; k < n; k++ {
		cut_at := total * k / n
		if cut_at <= start {
			continue
		}
		// the end of a top-level fn: `}` at the start of a line
		rest := w.str_view(fns, cut_at, total)
		at :: rest.index('\n}\n') or { -1 }
		if at < 0 {
			break
		}
		cut :: cut_at + at
		out << w.str_view(fns, start, cut + 3)
		start = cut + 3
	}
	out << w.str_view(fns, start, total)
	return out
}

struct EmitReferencedNestedFnsRetRes {
	protos string
	bodies string
}

fn (g &Gen) emit_referenced_nested_fns(code string) EmitReferencedNestedFnsRetRes {
	al := g.allocator
	if g.comptime_result.type == 0 {
		return EmitReferencedNestedFnsRetRes{}
	}
	pending_fns := g.nested_fns.clone(al)
	for fd in g.deferred_fns {
		pending_fns << fd
	}
	if pending_fns.len == 0 {
		return EmitReferencedNestedFnsRetRes{}
	}
	by_c_name := #[string][]int{@allocator: al}
	for i, fd in pending_fns {
		name := g.unique_fn_c_name(ast.fn_scope_id(g.types_reg, g.all_asts[fd.ai].fn_data(g.all_asts[fd.ai].expr(fd.fe))))
		list := by_c_name[name] or { []int{@allocator: al} }
		list << i
		by_c_name[name] = list
	}
	emitted_fns := []bool{len: pending_fns.len, @allocator: al}
	protos := strings.new_builder(4096, al)
	bodies := strings.new_builder(16384, al)
	scan := code
	for scan != '' {
		round := strings.new_builder(4096, al)
		for name in c_idents(scan, al) {
			if name !in by_c_name {
				continue
			}
			for i in by_c_name[name] {
				if emitted_fns[i] {
					continue
				}
				emitted_fns[i] = true
				g.set_ai(pending_fns[i].ai)
				saved_fns :: g.fns
				saved_protos :: g.protos
				g.fns = strings.new_builder(1024, al)
				g.protos = strings.new_builder(256, al)
				g.emit_fn(g.a.expr(pending_fns[i].fe))
				protos.write_bytes(g.protos)
				round.write_bytes(g.fns)
				g.fns = saved_fns
				g.protos = saved_protos
			}
		}
		scan = round.clone(al)
		bodies.write_string(scan)
	}
	return EmitReferencedNestedFnsRetRes{
		protos: protos.clone(al)
		bodies: bodies.clone(al)
	}
}

fn c_idents(code string, al mem.Allocator) []string {
	names := #[string]bool{@allocator: al}
	out := []string{@allocator: al}
	i := 0
	for i < int(code.len) {
		if !is_c_ident_char(code.at(i)) {
			i++
			continue
		}
		start := i
		for i < int(code.len) && is_c_ident_char(code.at(i)) {
			i++
		}
		name :: code.substr(start, i, al)
		if name !in names {
			names[name] = true
			out << name
		}
	}
	return out
}

@[inline]
fn is_c_ident_char(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_`
}

fn c_directive(text string, al mem.Allocator) string {
	if !text.starts_with('#') {
		return ''
	}
	rest := text.substr(1, int(text.len), al).trim_space(al)
	end := 0
	for end < int(rest.len) && rest.at(end) >= `a` && rest.at(end) <= `z` {
		end++
	}
	return rest.substr(0, end, al)
}

// collect_flags returns the flags of the `$c` blocks of the used `$foreign` libraries and writes their `#` lines to
// the prologue.
fn (g &Gen) collect_flags() cc.Flags {
	al := g.allocator
	flags := cc.make_flags(al)
	cond_depth := 0 // nesting of `#if`/`#ifdef`/`#ifndef` in the `$c` lines
	group := strings.new_builder(256, al) // lines of the open top level `#if` group
	group_has_code := false
	for f in g.facts.c_flags {
		if f.lib !in g.used_foreign_libs {
			continue
		}
		text := f.text.trim_space(al)
		match f.kind {
			.cflag {
				flags.add_args(os.shell_words(text, allocator: al), .compile, al)
			}
			.ldflag {
				flags.add_args(os.shell_words(text, allocator: al), .link, al)
			}
			.line {
				directive :: c_directive(text, al)
				is_cond_open :: directive == 'if' || directive == 'ifdef' || directive == 'ifndef'
				if is_cond_open {
					cond_depth++
				} else if directive == 'endif' {
					cond_depth--
				}
				if cond_depth == 0 && !is_cond_open && directive != 'endif' {
					if directive == 'define' {
						g.defines_b.writeln(text)
					} else {
						g.prologue.writeln(text) // #include / raw C line
					}
				} else {
					// put top level `#if` group of solely conditionals + `#define`/`#undef` lines before
					// includes so feature macros like `_FILE_OFFSET_BITS` can be conditional...
					group.writeln(text)
					if !is_cond_open && directive !in ['elif', 'else', 'endif', 'define', 'undef'] {
						group_has_code = true
					}
					if cond_depth <= 0 {
						if group_has_code {
							g.prologue.write_bytes(group)
						} else {
							g.defines_b.write_bytes(group)
						}
						group.clear()
						group_has_code = false
					}
				}
			}
		}
	}
	g.prologue.write_bytes(group) // an unclosed `#if` group
	group.free()
	return flags
}

$load './consts.w'
$load './util.w'
$load './types.w'
$load './emit.w'
$load './expr.w'
$load './result.w'
$load './spawn.w'
$load './closure.w'
$load './comptime.w'
$load './cc.w'

// emit_export_context_init emits the C fn initializing the `context` of `@[export]` fns
fn (g &Gen) emit_export_context_init() {
	body := g.a.body
	end := 0
	for end < body.len {
		st :: g.a.stmt(body[end])
		if st.kind == .mark && st.data.mark.mark_kind == .context_init_end {
			break
		}
		end++
	}
	start := end
	for start > 0 && !is_declaration_or_mark(g.a.stmt(body[start - 1]).kind) {
		start--
	}
	init_b := strings.new_builder(256, g.allocator)
	g.local_types.clear()
	g.ref_params.clear()
	g.indent = 1
	for i in start..end {
		g.gen_stmt(init_b, body[i])
	}
	g.indent = 0
	g.fns.writeln('void ${c_export_context_init_fn}(${c_ty_context}* ${c_ctx_var}) {')
	g.fns.write_bytes(init_b)
	g.fns.writeln('}')
}

fn is_declaration_or_mark(kind ast.StmtKind) bool {
	return match kind {
		.decl, .struct_decl, .enum_decl, .alias_decl, .mark { true }
		else { false }
	}
}

// prepare prepares the program and its modules before generation.
pub fn (g &Gen) prepare() {
	al := g.allocator
	for _, mod in g.facts.modules {
		if mod.code_ast.body.len > 0 {
			g.all_asts << mod.code_ast
		}
	}
	g.all_asts << g.a
	g.main_ai = g.all_asts.len - 1

	saved_ai_1 := g.ai
	for idx, ai in g.all_asts {
		g.set_ai(idx)
		for sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .decl {
				val := g.a.expr(stmt.data.decl.value)
				if val.kind != .fn_expr && stmt.data.decl.foreign_lib == '' {
					g.add_global_c_name('${stmt.data.decl.scope_id}.${stmt.data.decl.ident}'@(al))
				}
				if val.kind == .fn_expr {
					key := ast.fn_scope_id(g.types_reg, g.a.fn_data(val))
					g.fn_keys[key] = true
					g.fn_names[facts.last_scope_segment(key)] = true
					g.fn_defs[key] = FnDef{
						ai: idx
						fe: stmt.data.decl.value
					}
				}
			} else if stmt.kind == .alias_decl {
				if stmt.data.alias_decl.ident !in g.alias_decls {
					g.alias_decls[stmt.data.alias_decl.ident] = TypeDeclAt{
						ai:  idx
						sid: sid
					}
				}
			} else if stmt.kind == .enum_decl {
				ed := g.a.enum_decl_data(stmt)
				g.add_type_decl(&g.enum_decls, ed.ident, ed.scope_id, TypeDeclAt{ai: idx, sid: sid})
				if ed.ident !in g.type_scopes {
					g.type_scopes[ed.ident] = ed.scope_id
				}
				if ed.attributes.has(w.c_attr_foreign) {
					g.foreign_types[ed.ident] = true
					for attribute in ed.attributes {
						if attribute.ident == w.c_attr_foreign && attribute.value != ast.c_nothing {
							av := g.a.expr(attribute.value)
							if av.kind == .ident {
								g.foreign_type_libs[ed.ident] = av.data.ident.value
							} else {
								if lib := ast.expr_literal_string(av) {
									g.foreign_type_libs[ed.ident] = lib
								}
							}
							break
						}
					}
				}
			} else if stmt.kind == .struct_decl {
				sd := g.a.struct_decl_data(stmt)
				g.add_type_decl(&g.struct_decls, sd.ident, sd.scope_id, TypeDeclAt{ai: idx, sid: sid})
				if sd.ident !in g.type_scopes {
					g.type_scopes[sd.ident] = sd.scope_id
				}
				if sd.attributes.has('foreign') {
					g.foreign_types[sd.ident] = true
					g.foreign_c_names[sd.ident] = if sd.attributes.has(w.c_attr_typedef) {
						sd.ident
					} else {
						keyword := if sd.is_union { c_kw_union } else { c_kw_struct }
						'${keyword} ${sd.ident}'@(al)
					}
					for attribute in sd.attributes {
						if attribute.ident == w.c_attr_foreign && attribute.value != ast.c_nothing {
							av := g.a.expr(attribute.value)
							if av.kind == .ident {
								g.foreign_type_libs[sd.ident] = av.data.ident.value
							} else {
								if lib := ast.expr_literal_string(av) {
									g.foreign_type_libs[sd.ident] = lib
								}
							}
							break
						}
					}
				} else if sd.attributes.has('typedef') {
					g.typedef_types[sd.ident] = true
				}
			}
		}
	}
	g.set_ai(saved_ai_1)

	saved_ai_2 := g.ai
	for idx, ai in g.all_asts {
		g.set_ai(idx)
		for eid := ast.ExprId(1); eid < ai.exprs.len; eid++ {
			if ai.expr_kind(eid) != .fn_expr {
				continue
			}
			fd := ai.fn_data(ai.expr(eid))
			if fd.is_method {
				continue
			}
			if fd.captures.len > 0 {
				g.has_closures = true
			}
			if fd.is_anonymous && fd.value == '' {
				fd.value = '_anon_${eid}'@(ai.allocator)
			}
			key := ast.fn_scope_id(g.types_reg, fd)
			if key in g.fn_keys {
				continue
			}
			g.fn_keys[key] = true
			g.fn_names[facts.last_scope_segment(key)] = true
			g.fn_defs[key] = FnDef{
				ai: idx
				fe: eid
			}
			g.nested_fns << FnDef{
				ai: idx
				fe: eid
			}
		}
	}
	g.set_ai(saved_ai_2)
	g.index_suffix_keys()

	g.collect_clashing_type_names()
}
