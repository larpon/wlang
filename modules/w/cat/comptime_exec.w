// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import hash.fnv1a
$import w
$import w.ast
$import w.vm
$import w.types
$import w.bytecode
$import w.cgen

pub struct ComptimeValue {
	text  string // literal value of a primitive or `string`
	elems []ComptimeValue // fixed-size array elements or struct fields (declaration order)
}

pub struct ComptimeExecResults {
	reuse     bool
	values    #[string]ComptimeValue // key: `comptime_exec_key`
	seen      #[string]int
	allocator mem.Allocator
}

pub fn new_comptime_exec_results(al mem.Allocator) &ComptimeExecResults {
	return &ComptimeExecResults{
		values:     #[string]ComptimeValue{@allocator: al}
		seen:       #[string]int{@allocator: al}
		allocator:  al
		@allocator: al
	}
}

pub fn (r &ComptimeExecResults) start_reuse() {
	r.reuse = true
	for k, _ in r.seen {
		r.allocator.free(k.str)
	}
	r.seen.clear()
}

// is_collecting returns `true` if `r` is collecting results.
@[inline]
fn (r &ComptimeExecResults) is_collecting() bool {
	return r != nil && !r.reuse
}

// free frees `r`.
pub fn (r &ComptimeExecResults) free() {
	for k, v in r.values {
		r.allocator.free(k.str)
		free_comptime_value(v, r.allocator)
	}
	r.values.free()
	for k, _ in r.seen {
		r.allocator.free(k.str)
	}
	r.seen.free()
	r.allocator.free(r)
}

// clone_comptime_value returns a copy of `v` allocated via `al`.
fn clone_comptime_value(v ComptimeValue, al mem.Allocator) ComptimeValue {
	elems := []ComptimeValue{cap: v.elems.len, @allocator: al}
	for _, e in v.elems {
		elems << clone_comptime_value(e, al)
	}
	return ComptimeValue{
		text:  v.text.clone(al)
		elems: elems
	}
}

// free_comptime_value frees the strings of `v`, allocated via `al`.
fn free_comptime_value(v ComptimeValue, al mem.Allocator) {
	if v.text.len > 0 {
		// an array or struct value has no text (a static empty string)
		al.free(v.text.str)
	}
	for _, e in v.elems {
		free_comptime_value(e, al)
	}
	v.elems.free()
}

// TODO: make it a method
@[params]
struct ComptimeExecConfig {
	label        string
	name         string // name of the temporary function/closure
	result_type  types.TypeId
	compile_hint string // appended to compilation failure errors
	pos          w.Pos
}

c_comptime_c_unsupported :: 420

// comptime_exec compile and executes `code_ast` with the comptime backend, and return the result.
// NOTE: Currently the C comptime backend *compile* failures will silently fall back to the VM comptime backend.
fn (c &Cat) comptime_exec(code_ast &ast.Ast, config ComptimeExecConfig) !ComptimeValue {
	hr := c.comptime_exec_results
	if hr == nil {
		return c.comptime_exec_backend(code_ast, config)!
	}
	key := c.comptime_exec_key(config)
	if hr.reuse {
		if key in hr.values {
			value := clone_comptime_value(hr.values[key], c.allocator)
			hr.allocator.free(key.str)
			return value
		}
		hr.allocator.free(key.str)
		return c.comptime_exec_backend(code_ast, config)!
	}
	value := c.comptime_exec_backend(code_ast, config) or {
		hr.allocator.free(key.str)
		return err
	}
	if key in hr.values {
		hr.allocator.free(key.str)
	} else {
		hr.values[key] = clone_comptime_value(value, hr.allocator)
	}
	return value
}

// comptime_exec_key returns the `ComptimeExecResults` key of `config`.
fn (c &Cat) comptime_exec_key(config ComptimeExecConfig) string {
	hr := c.comptime_exec_results
	file := if input := c.facts.get_input(config.pos.input_id) {
		if input.type == .file {
			input.source
		} else {
			'<memory>'
		}
	} else {
		''
	}
	at := '${config.label} ${config.name} ${file}:${config.pos.line}:${config.pos.col}'@(hr.allocator)
	n := if at in hr.seen { hr.seen[at] } else { 0 }
	key := '${at}#${n}'@(hr.allocator)
	if at in hr.seen {
		hr.seen[at] = n + 1
		hr.allocator.free(at.str)
	} else {
		hr.seen[at] = n + 1
	}
	return key
}

// comptime_exec_backend compiles and executes `code_ast` with the comptime backend, and returns the result.
fn (c &Cat) comptime_exec_backend(code_ast &ast.Ast, config ComptimeExecConfig) !ComptimeValue {
	if c.comptime_backend == .c {
		if c.comptime_needs_cmp(code_ast) {
			$if @d.trace_comptime {
				eprintln('${c.wtrace.indent('>')} cat comptime_exec (${config.label}) compares values only `${w.c_cmp_module}` can compare - running it on the VM')
			}
			eprintln('NOTE: C comptime backend compare not currently possible, falling back to VM comptime backend...')
			return c.comptime_exec_vm(code_ast, config)!
		}
		value := c.comptime_exec_c(code_ast, config) or {
			if err.code != c_comptime_c_unsupported {
				return err
			}
			$if @d.trace_comptime {
				eprintln('${c.wtrace.indent('>')} cat comptime_exec C backend fallback to VM: ${err.msg()}')
			}
			eprintln('NOTE: C comptime backend compile failed, falling back to VM comptime backend:\n${err.msg()}')
			return c.comptime_exec_vm(code_ast, config)!
		}
		return value
	}
	return c.comptime_exec_vm(code_ast, config)!
}

// comptime_needs_cmp returns `true` if `src` compares values only the `cmp` module can compare.
//
// TODO: fix so VM also uses `cmp` module so comparisons in C and VM works the same...
fn (c &Cat) comptime_needs_cmp(src &ast.Ast) bool {
	probe := src.clone_deep()
	defer {
		probe.free()
	}
	saved_rewrite := c.rewrite_state
	saved_stats := c.facts.stats
	c.rewrite_state.is_comptime_compile = false
	c.rewrite_state.cmp_rewritten = false
	// NOTE: `rewrite_cmp_stmts` and not `rewrite_cmp_exprs`, it imports `cmp` when rewriting - and this is not a rewrite...
	body := probe.body.clone(c.allocator)
	c.rewrite_cmp_stmts(probe, body, probe.scope_id)
	body.free()
	needs_cmp := c.rewrite_state.cmp_rewritten
	c.rewrite_state = saved_rewrite
	// NOTE: port: the probe's desugar nodes count in the shared stats, the host's probe AST counts its own
	c.facts.stats = saved_stats
	return needs_cmp
}

// comptime_exec_vm compiles `code_ast` to bytecode and runs it in a temporary comptime VM.
fn (c &Cat) comptime_exec_vm(code_ast &ast.Ast, config ComptimeExecConfig) !ComptimeValue {
	wtrace := c.wtrace.bump_level()
	filter :&vm.CompileFilter= nil
	$if !@d.comptime_run_compile_all {
		filter = &vm.CompileFilter{
			decls:      c.comptime_reachable_module_fns(code_ast)
			skipped:    #[int]bool{@allocator: c.allocator}
			@allocator: c.allocator
		}
	}

	defer {
		comptime_compile_filter_free(filter, c.allocator)
	}
	memory := vm.new_memory(c.types_reg, c.allocator)
	nc := c.comptime_vm_compiler(wtrace, memory, filter)
	nc.compile(code_ast)!
	if filter != nil && filter.missed {
		nc.fun.chunk.free()
		nc.shutdown()
		comptime_exec_free_memory(memory)
		memory = vm.new_memory(c.types_reg, c.allocator)
		nc = c.comptime_vm_compiler(wtrace, memory, nil)
		nc.compile(code_ast)!
	}
	if nc.errors.len > 0 {
		first := nc.errors[0]
		msg := '(${@code.file}:${@code.line}) comptime (${config.label}) compilation failed: ${first.text}${config.compile_hint}'@error
		nc.fun.chunk.free()
		nc.shutdown()
		comptime_exec_free_memory(memory)
		return error(msg)
	}
	closure := bytecode.Closure{
		fun: bytecode.Fn{
			arity:          0
			chunk:          nc.chunk()
			name:           config.name
			num_locals:     nc.get_peak_symbol_definitions()
			uses_context:   nc.uses_context()
			data_size:      nc.frame_data_size()
			context_offset: nc.frame_context_offset()
		}
	}
	nc.shutdown()
	v := vm.make(wtrace: wtrace, facts: c.facts, memory: memory, types_reg: c.types_reg, allocator: c.allocator)
	defer {
		v.shutdown()
		closure.fun.chunk.free()
	}
	result := v.run(closure) or {
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) execution of "${closure.fun.name}" failed: ${err.msg()}'@error)
	}

	// A runtime error is a result, not a V error, so it has to be checked
	if result == .runtime_error || v.errors.len > 0 {
		reason := if v.errors.len > 0 { v.errors[0].text } else { 'runtime error' }
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) execution of "${closure.fun.name}" failed: ${reason}'@error)
	}
	return c.comptime_value_from(v.memory(), v.stack_last_popped(), config)
}

// comptime_vm_compiler returns a comptime VM compiler over `memory` that compiles the module fns `filter` keeps.
fn (c &Cat) comptime_vm_compiler(wtrace w.Trace, memory &vm.Memory, filter &vm.CompileFilter) vm.Compiler {
	nc := vm.make_compiler(vm.CompilerConfig{
		wtrace:         wtrace
		facts:          c.facts
		memory:         memory
		mode:           .comptime
		compile_filter: filter
		types_reg:      c.types_reg
		allocator:      c.allocator
	})
	nc.init(.script)
	return nc
}

// comptime_exec_free_memory frees `memory`.
fn comptime_exec_free_memory(memory &vm.Memory) {
	memory.shutdown()
	memory.allocator.free(memory)
}

// comptime_compile_filter_free frees `filter` if it is set.
fn comptime_compile_filter_free(filter &vm.CompileFilter, al mem.Allocator) {
	if filter == nil {
		return
	}
	for _, kept in filter.decls {
		kept.free()
	}
	filter.decls.free()
	filter.skipped.free()
	al.free(filter)
}

// comptime_exec_c transpiles `code_ast` to C, builds a binary, run it and reads the result value.
fn (c &Cat) comptime_exec_c(code_ast &ast.Ast, config ComptimeExecConfig) !ComptimeValue {
	// the transpile, build and run allocate in an arena, the value is allocated via `c.allocator`
	ar := mem.make_arena(grow: true, allocator: c.allocator)
	defer {
		ar.free()
	}
	al := ar.allocator()
	res := cgen.transpile(code_ast, c.facts,
		comptime_result: cgen.ComptimeResult{
			type: config.result_type
		}
		allocator:       al
	)

	// Reuse binary if C source is the same...
	base := 'w_comptime_${fnv1a.sum64_string(res.source).hex(al)}'@(al)
	bin_path := cgen.build(res, base: base, reuse: true, cc: c.comptime_cc, allocator: al) or {
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) compilation failed: ${err.msg()}${config.compile_hint}'@error,
			code: c_comptime_c_unsupported
		)
	}
	result_path := os.join_path(os.w_tmp_dir(al), 'w-cgen', '${base}_${os.getpid()}.result'@(al), al)
	defer {
		os.rm(result_path, al) or {}
	}
	ret := os.system('${os.quoted_path(bin_path, al)} ${os.quoted_path(result_path, al)}'@(al), al)
	if ret != 0 {
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) execution of "${config.name}" failed with exit code ${ret}'@error)
	}
	bytes := os.read_bytes(result_path, al) or {
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) execution of "${config.name}" left no result'@error)
	}
	text := bytes.bytestr(al)
	r := ComptimeResultReader{
		data:      text
		allocator: c.allocator
	}
	value := r.value() or {
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) result of "${config.name}" is malformed: ${err.msg()}'@error)
	}
	if r.pos != text.len {
		free_comptime_value(value, c.allocator)
		return error('(${@code.file}:${@code.line}) comptime (${config.label}) result of "${config.name}" has ${text.len - r.pos} trailing bytes'@error)
	}
	return value
}

// NOTE: port: text is allocated via `allocator`
struct ComptimeResultReader {
	data      string
	pos       int
	allocator mem.Allocator
}

fn (r &ComptimeResultReader) value() !ComptimeValue {
	if r.pos >= r.data.len {
		return error('(${@code.file}:${@code.line}) unexpected end of result at ${r.pos}'@error)
	}
	tag := r.data[r.pos]
	r.pos++
	if tag == `p` {
		end := r.find(`\n`)!
		text := r.data.substr(r.pos, end, r.allocator)
		r.pos = end + 1
		return ComptimeValue{
			text: text
		}
	}
	if tag == `s` {
		colon := r.find(`:`)!
		n_text := w.str_view(r.data, r.pos, colon)
		n := n_text.int()
		start := colon + 1
		if n < 0 || start + n >= r.data.len || r.data[start + n] != `\n` {
			return error('(${@code.file}:${@code.line}) invalid string of length ${n} at ${r.pos}'@error)
		}
		text := r.data.substr(start, start + n, r.allocator)
		r.pos = start + n + 1
		return ComptimeValue{
			text: text
		}
	}
	if tag == `n` {
		end := r.find(`\n`)!
		n_text := w.str_view(r.data, r.pos, end)
		n := n_text.int()
		r.pos = end + 1
		elems := []ComptimeValue{cap: n, @allocator: r.allocator}
		for i := 0; i < n; i++ {
			elem := r.value() or {
				for _, e in elems {
					free_comptime_value(e, r.allocator)
				}
				elems.free()
				return err
			}
			elems << elem
		}
		return ComptimeValue{
			elems: elems
		}
	}
	return error('(${@code.file}:${@code.line}) unknown value tag `${tag}` at ${r.pos - 1}'@error)
}

fn (r &ComptimeResultReader) find(c u8) !int {
	for i := r.pos; i < r.data.len; i++ {
		if r.data[i] == c {
			return i
		}
	}
	return error('(${@code.file}:${@code.line}) missing `${c}` after ${r.pos}'@error)
}

fn (c &Cat) comptime_value_from(memory &vm.Memory, value bytecode.Value, config ComptimeExecConfig) !ComptimeValue {
	ts := c.types_reg
	result_type := config.result_type
	rec := ts.get(result_type)
	if rec.kind == .string_type {
		return ComptimeValue{
			text: memory.read_string(value.addr()).clone(c.allocator)
		}
	}
	if rec.kind == .fixed_array || rec.kind == .struct_type {
		if value.type != .agg {
			return error('(${@code.file}:${@code.line}) expected a `${ts.ident(result_type)}` value, got "${value.type_name()}"'@error)
		}
		return c.comptime_value_at(memory, value.type_id, value.addr(), config.label)
	}
	if rec.kind == .primitive {
		return ComptimeValue{
			text: c.comptime_prim_text(rec.data.prim.prim, value, config.label)!
		}
	}
	return error('(${@code.file}:${@code.line}) unsupported comptime result type "${ts.ident(result_type)}"'@error)
}

fn (c &Cat) comptime_value_at(memory &vm.Memory, type_id u16, addr u64, label string) !ComptimeValue {
	rt := memory.rt_types.get(type_id)
	if rt.kind == .prim {
		return ComptimeValue{
			text: c.comptime_prim_text(rt.prim, bytecode.read_native_primitive(&void(addr), rt.prim), label)!
		}
	}
	if rt.kind == .string {
		return ComptimeValue{
			text: memory.read_string(addr).clone(c.allocator)
		}
	}
	if rt.kind == .fixed_array {
		elem_rt := memory.rt_types.get(rt.elem)
		stride := if elem_rt.align > u32(0) {
			((elem_rt.size + elem_rt.align - 1) / elem_rt.align) * elem_rt.align
		} else {
			elem_rt.size
		}
		elems := []ComptimeValue{cap: int(rt.len), @allocator: c.allocator}
		for i := 0; i < int(rt.len); i++ {
			elems << c.comptime_value_at(memory, rt.elem, addr + u64(i) * u64(stride), label)!
		}
		return ComptimeValue{
			elems: elems
		}
	}
	if rt.kind == .struct {
		elems := []ComptimeValue{cap: rt.fields.len, @allocator: c.allocator}
		for _, f in rt.fields {
			elems << c.comptime_value_at(memory, f.type_id, addr + u64(f.offset), label)!
		}
		return ComptimeValue{
			elems: elems
		}
	}
	return error('(${@code.file}:${@code.line}) unsupported comptime result value "${rt.ident}"'@error)
}

fn (c &Cat) comptime_prim_text(prim types.Prim, value bytecode.Value, label string) !string {
	if prim == .bool || prim == .untyped_bool {
		if value.type != .bool {
			return error('(${@code.file}:${@code.line}) resulting value of comptime ${label} is not a bool, got ${value.type_name()}: ${value.literal()}'@error)
		}
		return value.as_bool().str(c.allocator)
	}
	if types.prim_is_float_kind(prim) || types.prim_is_integer_kind(prim) {
		return value.literal().clone(c.allocator)
	}
	return error('(${@code.file}:${@code.line}) unsupported comptime result type "${types.prim_name(prim)}"'@error)
}

fn comptime_literal_to_basic_lit(code_ast &ast.Ast, prim types.Prim, text string, pos w.Pos) !ast.ExprId {
	kind := if types.prim_is_float_kind(prim) {
		ast.BasicLitKind.float
	} else if types.prim_is_integer_kind(prim) {
		ast.BasicLitKind.integer
	} else if prim == .bool || prim == .untyped_bool {
		ast.BasicLitKind.bool
	} else {
		return error('(${@code.file}:${@code.line}) unsupported comptime result type "${types.prim_name(prim)}"'@error)
	}
	return code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: kind
				value:    text.clone(code_ast.allocator)
			}
		}
	})
}

@[inline]
fn (c &Cat) comptime_result_resolve(t types.TypeId, scope_id string) types.TypeId {
	return c.facts.resolve_type(c.infer.resolve_type(t, scope_id), scope_id, ptr: false, alias: true)
}

fn (c &Cat) comptime_result_type(t types.TypeId, scope_id string) !types.TypeId {
	ts := c.types_reg
	rt := c.comptime_result_resolve(t, scope_id)
	rec := ts.get(rt)
	if rec.kind == .primitive {
		if rec.refs > 0 {
			return error('(${@code.file}:${@code.line}) a reference to "${ts.bare_ident(rt)}"'@error)
		}
		prim := rec.data.prim.prim
		if prim != .bool && prim != .untyped_bool && !types.prim_is_float_kind(prim) && !types.prim_is_integer_kind(prim) {
			return error('(${@code.file}:${@code.line}) "${ts.ident(rt)}" is not a number or `bool`'@error)
		}
	} else if rec.kind == .string_type {
		if rec.refs > 0 {
			return error('(${@code.file}:${@code.line}) a reference to "${ts.bare_ident(rt)}"'@error)
		}
	} else if rec.kind == .fixed_array {
		if rec.refs > 0 {
			return error('(${@code.file}:${@code.line}) a reference to "${ts.bare_ident(rt)}"'@error)
		}
		c.comptime_result_type(rec.data.fa.value_type, scope_id) or {
			return error('(${@code.file}:${@code.line}) element type of "${ts.ident(rt)}": ${err.msg()}'@error)
		}
	} else if rec.kind == .struct_type {
		if rec.refs > 0 {
			return error('(${@code.file}:${@code.line}) a reference to "${ts.bare_ident(rt)}"'@error)
		}
		if rec.data.st.is_foreign {
			return error('(${@code.file}:${@code.line}) "${ts.ident(rt)}" is a `@[foreign]` C type'@error)
		}
		for _, f in rec.data.st.fields {
			c.comptime_result_type(f.tid, scope_id) or {
				return error('(${@code.file}:${@code.line}) field "${ts.ident(rt)}.${f.ident}": ${err.msg()}'@error)
			}
		}
	} else {
		return error('(${@code.file}:${@code.line}) "${ts.ident(rt)}" is not a primitive, `string`, struct or fixed-size array'@error)
	}
	return rt
}

struct ComptimeValueLitRetRes {
	expr ast.ExprId
	type types.TypeId
}

// NOTE: port: W has no tuples
fn (c &Cat) comptime_value_lit(code_ast &ast.Ast, t types.TypeId, value ComptimeValue, scope_id string, pos w.Pos) !ComptimeValueLitRetRes {
	ts := c.types_reg
	rt := c.comptime_result_resolve(t, scope_id)
	rec := ts.get(rt)
	if rec.kind == .string_type {
		return ComptimeValueLitRetRes{
			expr: code_ast.make_expr(ct_string_lit(pos, value.text.clone(code_ast.allocator)))
			type: rt
		}
	}
	if rec.kind == .primitive {
		return ComptimeValueLitRetRes{
			expr: comptime_literal_to_basic_lit(code_ast, rec.data.prim.prim, value.text, pos)!
			type: rt
		}
	}
	if rec.kind == .fixed_array {
		if rec.data.fa.len >= 0 && value.elems.len != rec.data.fa.len {
			return error('(${@code.file}:${@code.line}) "${ts.ident(rt)}" got ${value.elems.len} elements'@error)
		}
		exprs := []ast.ExprId{cap: value.elems.len, @allocator: code_ast.allocator}
		elem_type := rec.data.fa.value_type
		for _, elem in value.elems {
			lit := c.comptime_value_lit(code_ast, rec.data.fa.value_type, elem, scope_id, pos)!
			exprs << lit.expr
			elem_type = lit.type
		}
		// `len` is known
		out := ts.add_fixed_array(elem_type, value.elems.len, ast.c_nothing)
		return ComptimeValueLitRetRes{
			expr: code_ast.make_expr(ast.Expr{
				kind: .array_init
				pos:  pos
				data: ast.ExprData{
					array_ini: ast.ArrayInitData{
						tid:      out
						exprs:    exprs
						len_id:   code_ast.make_expr(ct_int_lit(pos, '${value.elems.len}'@(code_ast.allocator)))
						is_fixed: true
					}
				}
			})
			type: out
		}
	}
	if rec.kind == .struct_type {
		st := rec.data.st
		if value.elems.len != st.fields.len {
			return error('(${@code.file}:${@code.line}) "${ts.ident(rt)}" has ${st.fields.len} fields, got ${value.elems.len} values'@error)
		}
		kvs := []ast.KeyValue{cap: st.fields.len, @allocator: code_ast.allocator}
		for i, f in st.fields {
			lit := c.comptime_value_lit(code_ast, f.tid, value.elems[i], scope_id, pos)!
			kvs << ast.KeyValue{
				key:   ast_ident(code_ast, f.ident, st.scope_id, pos)
				value: lit.expr
			}
		}
		return ComptimeValueLitRetRes{
			expr: code_ast.make_expr(ast.Expr{
				kind: .struct_init
				pos:  pos
				data: ast.ExprData{
					struct_ini: ast.StructInitData{
						value:           st.ident
						origin_scope_id: st.scope_id
						kvs:             kvs
					}
				}
			})
			type: rt
		}
	}
	return error('(${@code.file}:${@code.line}) unsupported comptime result type "${ts.ident(rt)}"'@error)
}
