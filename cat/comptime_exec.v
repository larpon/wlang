// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import os
import hash.fnv1a
import w
import w.ast
import w.vm
import w.types
import w.bytecode as bc
import w.cgen
import w.facts as _ { ScopeKey }

pub struct ComptimeValue {
	text  string          // literal value of a primitive or `string`
	elems []ComptimeValue // fixed-size array elements or struct fields (declaration order)
}

@[heap]
pub struct ComptimeExecResults {
mut:
	reuse  bool
	values map[string]ComptimeValue // key: `comptime_exec_key`
	seen   map[string]int
}

pub fn (mut r ComptimeExecResults) start_reuse() {
	r.reuse = true
	r.seen.clear()
}

fn (r &ComptimeExecResults) is_collecting() bool {
	return r != unsafe { nil } && !r.reuse
}

@[params]
struct ComptimeExecConfig {
	label        string
	name         string // name of the temporary function/closure
	result_type  types.Type
	compile_hint string // appended to compilation failure errors
	pos          w.Pos
}

const c_comptime_c_unsupported = 420

// comptime_exec compile and executes `code_ast` with the comptime backend, and return the result.
// NOTE: Currently the C comptime backend *compile* failures will silently fall back to the VM comptime backend.
fn (mut c Cat) comptime_exec(mut code_ast ast.AST, config ComptimeExecConfig) !ComptimeValue {
	if c.comptime_exec_results == unsafe { nil } {
		return c.comptime_exec_backend(mut code_ast, config)!
	}
	key := c.comptime_exec_key(config)
	if c.comptime_exec_results.reuse {
		if value := c.comptime_exec_results.values[key] {
			return value
		}
		return c.comptime_exec_backend(mut code_ast, config)!
	}
	value := c.comptime_exec_backend(mut code_ast, config)!
	c.comptime_exec_results.values[key] = value
	return value
}

// comptime_exec_key returns the `ComptimeExecResults` key of `config`.
fn (mut c Cat) comptime_exec_key(config ComptimeExecConfig) string {
	file := if input := c.facts.get_input(config.pos.input_id) {
		if input.type == .file { input.source } else { '<memory>' }
	} else {
		''
	}
	at := '${config.label} ${config.name} ${file}:${config.pos.line}:${config.pos.col}'
	n := c.comptime_exec_results.seen[at]
	c.comptime_exec_results.seen[at] = n + 1
	return '${at}#${n}'
}

// comptime_exec_backend compiles and executes `code_ast` with the comptime backend, and returns the result.
fn (mut c Cat) comptime_exec_backend(mut code_ast ast.AST, config ComptimeExecConfig) !ComptimeValue {
	if c.comptime_backend == .c {
		if c.comptime_needs_cmp(code_ast) {
			$if trace_comptime ? {
				eprintln('${c.wtrace.indent('>')} cat ${@FN} (${config.label}) compares values only `${w.c_cmp_module}` can compare - running it on the VM')
			}
			eprintln('NOTE: C comptime backend compare not currently possible, falling back to VM comptime backend...')
			return c.comptime_exec_vm(mut code_ast, config)!
		}
		return c.comptime_exec_c(mut code_ast, config) or {
			if err.code() != c_comptime_c_unsupported {
				return err
			}
			$if trace_comptime ? {
				eprintln('${c.wtrace.indent('>')} cat ${@FN} C backend fallback to VM: ${err.msg()}')
			}
			eprintln('NOTE: C comptime backend compile failed, falling back to VM comptime backend:\n${err.msg()}')
			c.comptime_exec_vm(mut code_ast, config)!
		}
	}
	return c.comptime_exec_vm(mut code_ast, config)!
}

// comptime_needs_cmp returns `true` if `src` compares values only the `cmp` module can compare.
//
// TODO: fix so VM also uses `cmp` module so comparisons in C and VM works the same...
fn (mut c Cat) comptime_needs_cmp(src &ast.AST) bool {
	mut probe := src.clone_deep()
	defer {
		probe.free_deep()
	}
	saved_rewrite := c.rewrite
	c.rewrite.is_comptime_compile = false
	c.rewrite.cmp_rewritten = false
	mut body := probe.body.clone()
	// NOTE: `rewrite_cmp_stmts` and not `rewrite_cmp_exprs`, it imports `cmp` when rewriting - and this is not a rewrite...
	c.rewrite_cmp_stmts(mut probe, mut body, probe.scope_id)
	unsafe { body.free() }
	needs_cmp := c.rewrite.cmp_rewritten
	c.rewrite = saved_rewrite
	return needs_cmp
}

// comptime_exec_vm compiles `code_ast` to bytecode and runs it in a temporary comptime VM.
fn (mut c Cat) comptime_exec_vm(mut code_ast ast.AST, config ComptimeExecConfig) !ComptimeValue {
	wtrace := c.wtrace.bump_level()
	mut filter := unsafe { &vm.CompileFilter(nil) }
	$if !comptime_run_compile_all ? {
		filter = &vm.CompileFilter{
			decls: c.comptime_reachable_module_fns(code_ast)
		}
	}
	mut memory := &vm.Memory{}
	mut nc := c.comptime_vm_compiler(wtrace, memory, filter)
	nc.compile(code_ast)!
	if !isnil(filter) && filter.missed {
		nc.shutdown()
		memory.shutdown()
		memory = &vm.Memory{}
		nc = c.comptime_vm_compiler(wtrace, memory, unsafe { nil })
		nc.compile(code_ast)!
	}
	if nc.errors.len > 0 {
		first := nc.errors[0]
		nc.shutdown()
		return error('(${@FILE_LINE}) comptime (${config.label}) compilation failed: ${first.text}${config.compile_hint}')
	}
	closure := bc.Closure{
		fun: bc.Fn{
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
	mut v := vm.make(wtrace: wtrace, facts: c.facts, memory: memory)
	defer {
		v.shutdown()
	}
	result := v.run(closure) or {
		return error('(${@FILE_LINE}) comptime (${config.label}) execution of "${closure.fun.name}" failed: ${err.msg()}')
	}
	// A runtime error is a result, not a V error, so it has to be checked
	if result == .runtime_error || v.errors.len > 0 {
		reason := if v.errors.len > 0 { v.errors[0].text } else { 'runtime error' }
		return error('(${@FILE_LINE}) comptime (${config.label}) execution of "${closure.fun.name}" failed: ${reason}')
	}
	return comptime_value_from(v.memory(), v.stack_last_popped(), config)
}

// comptime_vm_compiler returns a comptime VM compiler that compile using `memory` and `filter`.
fn (c &Cat) comptime_vm_compiler(wtrace w.Trace, memory &vm.Memory, filter &vm.CompileFilter) vm.Compiler {
	mut nc := vm.make_compiler(vm.CompilerConfig{
		wtrace:         wtrace
		facts:          c.facts
		memory:         memory
		mode:           .comptime
		compile_filter: filter
	})
	nc.init(.script)
	return nc
}

// comptime_exec_c transpiles `code_ast` to C, builds a binary, run it and reads the result value.
fn (mut c Cat) comptime_exec_c(mut code_ast ast.AST, config ComptimeExecConfig) !ComptimeValue {
	res := cgen.transpile(mut code_ast, c.facts,
		comptime_result: cgen.ComptimeResult{
			type: config.result_type
		}
	)
	// Reuse binary if C source is the same...
	base := 'w_comptime_${fnv1a.sum64_string(res.source).hex()}'
	bin_path := cgen.build(res, base: base, reuse: true, cc: c.comptime_cc) or {
		return error_with_code('(${@FILE_LINE}) comptime (${config.label}) compilation failed: ${err.msg()}${config.compile_hint}',
			c_comptime_c_unsupported)
	}
	result_path := os.join_path(os.temp_dir(), 'w-cgen', '${base}_${os.getpid()}.result')
	defer {
		os.rm(result_path) or {}
	}
	ret := os.system('${os.quoted_path(bin_path)} ${os.quoted_path(result_path)}')
	if ret != 0 {
		return error('(${@FILE_LINE}) comptime (${config.label}) execution of "${config.name}" failed with exit code ${ret}')
	}
	bytes := os.read_bytes(result_path) or {
		return error('(${@FILE_LINE}) comptime (${config.label}) execution of "${config.name}" left no result')
	}
	text := bytes.bytestr()
	mut r := ComptimeResultReader{
		data: text
	}
	value := r.value() or {
		return error('(${@FILE_LINE}) comptime (${config.label}) result of "${config.name}" is malformed: ${err.msg()}')
	}
	if r.pos != text.len {
		return error('(${@FILE_LINE}) comptime (${config.label}) result of "${config.name}" has ${text.len - r.pos} trailing bytes')
	}
	return value
}

struct ComptimeResultReader {
	data string
mut:
	pos int
}

fn (mut r ComptimeResultReader) value() !ComptimeValue {
	if r.pos >= r.data.len {
		return error('(${@FILE_LINE}) unexpected end of result at ${r.pos}')
	}
	tag := r.data[r.pos]
	r.pos++
	match tag {
		`p` {
			end := r.find(`\n`)!
			text := r.data[r.pos..end].clone()
			r.pos = end + 1
			return ComptimeValue{
				text: text
			}
		}
		`s` {
			colon := r.find(`:`)!
			n := r.data[r.pos..colon].int()
			start := colon + 1
			if n < 0 || start + n >= r.data.len || r.data[start + n] != `\n` {
				return error('(${@FILE_LINE}) invalid string of length ${n} at ${r.pos}')
			}
			text := r.data[start..start + n].clone()
			r.pos = start + n + 1
			return ComptimeValue{
				text: text
			}
		}
		`n` {
			end := r.find(`\n`)!
			n := r.data[r.pos..end].int()
			r.pos = end + 1
			mut elems := []ComptimeValue{cap: n}
			for _ in 0 .. n {
				elems << r.value()!
			}
			return ComptimeValue{
				elems: elems
			}
		}
		else {
			return error('(${@FILE_LINE}) unknown value tag `${tag.ascii_str()}` at ${r.pos - 1}')
		}
	}
}

fn (r &ComptimeResultReader) find(c u8) !int {
	for i in r.pos .. r.data.len {
		if r.data[i] == c {
			return i
		}
	}
	return error('(${@FILE_LINE}) missing `${c.ascii_str()}` after ${r.pos}')
}

fn comptime_value_from(memory &vm.Memory, value bc.Value, config ComptimeExecConfig) !ComptimeValue {
	result_type := config.result_type
	match result_type {
		types.String {
			return ComptimeValue{
				// `read_string` borrow the bytes from the VM, the VM is likely shutdown right after this, we copy the text...
				text: memory.read_string(value.addr()).clone()
			}
		}
		types.FixedArray, types.Struct {
			if value.type != .agg {
				return error('(${@FILE_LINE}) expected a `${result_type.ident()}` value, got "${value.type_name()}"')
			}
			return comptime_value_at(memory, value.type_id, value.addr(), config.label)
		}
		types.Primitive {
			return ComptimeValue{
				text: comptime_prim_text(result_type.type, value, config.label)!
			}
		}
		else {
			return error('(${@FILE_LINE}) unsupported comptime result type "${result_type.ident()}"')
		}
	}
}

fn comptime_value_at(memory &vm.Memory, type_id u16, addr u64, label string) !ComptimeValue {
	rt := memory.rt_types.get(type_id)
	match rt.kind {
		.prim {
			return ComptimeValue{
				text: comptime_prim_text(rt.prim, bc.read_native_primitive(voidptr(addr),
					rt.prim), label)!
			}
		}
		.string {
			return ComptimeValue{
				text: memory.read_string(addr).clone()
			}
		}
		.fixed_array {
			elem_rt := memory.rt_types.get(rt.elem)
			stride := if elem_rt.align > 0 {
				((elem_rt.size + elem_rt.align - 1) / elem_rt.align) * elem_rt.align
			} else {
				elem_rt.size
			}
			mut elems := []ComptimeValue{cap: int(rt.len)}
			for i in 0 .. int(rt.len) {
				elems << comptime_value_at(memory, rt.elem, addr + u64(i) * u64(stride),
					label)!
			}
			return ComptimeValue{
				elems: elems
			}
		}
		.struct {
			mut elems := []ComptimeValue{cap: rt.fields.len}
			for f in rt.fields {
				elems << comptime_value_at(memory, f.type_id, addr + u64(f.offset), label)!
			}
			return ComptimeValue{
				elems: elems
			}
		}
		else {
			return error('(${@FILE_LINE}) unsupported comptime result value "${rt.ident}"')
		}
	}
}

fn comptime_prim_text(t w.Type, value bc.Value, label string) !string {
	if w.is_bool_kind(t) {
		if value.type != .bool {
			return error('(${@FILE_LINE}) resulting value of comptime ${label} is not a bool, got ${value.type_name()}: ${value.literal()}')
		}
		return value.as_bool().str()
	}
	if w.is_float_kind(t) || w.is_integer_kind(t) {
		return value.literal()
	}
	return error('(${@FILE_LINE}) unsupported comptime result type "${t}"')
}

fn comptime_literal_to_basic_lit(mut code_ast ast.AST, prim types.Primitive, text string, pos w.Pos) !ast.ExprId {
	rt := prim.type
	kind := if w.is_float_kind(rt) {
		ast.BasicLitKind.float
	} else if w.is_integer_kind(rt) {
		ast.BasicLitKind.integer
	} else if w.is_bool_kind(rt) {
		ast.BasicLitKind.bool
	} else {
		return error('(${@FILE_LINE}) unsupported comptime result type "${prim.ident()}"')
	}
	return code_ast.make_expr(ast.BasicLitExpr{
		pos:   pos
		kind:  kind
		value: text
	})
}

fn (mut c Cat) comptime_result_resolve(t types.Type, key ScopeKey) types.Type {
	return c.facts.resolve_type(c.resolve_type(t, key), key, ptr: false, alias: true)
}

fn (mut c Cat) comptime_result_type(t types.Type, key ScopeKey) !types.Type {
	rt := c.comptime_result_resolve(t, key)
	match rt {
		types.Primitive {
			if rt.refs > 0 {
				return error('(${@FILE_LINE}) a reference to "${rt.ident()}"')
			}
			if !w.is_bool_kind(rt.type) && !w.is_float_kind(rt.type) && !w.is_integer_kind(rt.type) {
				return error('(${@FILE_LINE}) "${rt.ident()}" is not a number or `bool`')
			}
		}
		types.String {
			if rt.refs > 0 {
				return error('(${@FILE_LINE}) a reference to "${rt.ident()}"')
			}
		}
		types.FixedArray {
			if rt.refs > 0 {
				return error('(${@FILE_LINE}) a reference to "${rt.ident()}"')
			}
			c.comptime_result_type(rt.value_type, key) or {
				return error('(${@FILE_LINE}) element type of "${rt.ident()}": ${err.msg()}')
			}
		}
		types.Struct {
			if rt.refs > 0 {
				return error('(${@FILE_LINE}) a reference to "${rt.ident()}"')
			}
			if rt.is_foreign {
				return error('(${@FILE_LINE}) "${rt.ident()}" is a `@[foreign]` C type')
			}
			for f in rt.fields {
				c.comptime_result_type(f.type, key) or {
					return error('(${@FILE_LINE}) field "${rt.ident()}.${f.ident}": ${err.msg()}')
				}
			}
		}
		else {
			return error('(${@FILE_LINE}) "${rt.ident()}" is not a primitive, `string`, struct or fixed-size array')
		}
	}
	return rt
}

fn (mut c Cat) comptime_value_lit(mut code_ast ast.AST, t types.Type, value ComptimeValue, key ScopeKey, pos w.Pos) !(ast.ExprId, types.Type) {
	rt := c.comptime_result_resolve(t, key)
	match rt {
		types.String {
			return code_ast.make_expr(ast.BasicLitExpr{
				pos:   pos
				kind:  .string
				value: value.text
			}), rt
		}
		types.Primitive {
			return comptime_literal_to_basic_lit(mut code_ast, rt, value.text, pos)!, rt
		}
		types.FixedArray {
			if rt.len >= 0 && value.elems.len != rt.len {
				return error('(${@FILE_LINE}) "${rt.ident()}" got ${value.elems.len} elements')
			}
			mut exprs := []ast.ExprId{cap: value.elems.len}
			mut elem_type := rt.value_type
			for elem in value.elems {
				expr, et := c.comptime_value_lit(mut code_ast, rt.value_type, elem, key,
					pos)!
				exprs << expr
				elem_type = et
			}
			// `len` is known
			out := types.FixedArray{
				value_type: elem_type
				len:        value.elems.len
			}
			return code_ast.make_expr(ast.ArrayInitExpr{
				pos:      pos
				type:     types.Type(out)
				exprs:    exprs
				len:      code_ast.make_expr(ast.BasicLitExpr{
					pos:   pos
					kind:  .integer
					value: '${value.elems.len}'
				})
				is_fixed: true
			}), types.Type(out)
		}
		types.Struct {
			if value.elems.len != rt.fields.len {
				return error('(${@FILE_LINE}) "${rt.ident()}" has ${rt.fields.len} fields, got ${value.elems.len} values')
			}
			mut fields := []ast.KeyValueExpr{cap: rt.fields.len}
			for i, f in rt.fields {
				expr, _ := c.comptime_value_lit(mut code_ast, f.type, value.elems[i],
					key, pos)!
				fields << ast.KeyValueExpr{
					key:   code_ast.make_expr(ast.IdentExpr{
						pos:      pos
						value:    f.ident
						scope_id: rt.scope_id
					})
					value: expr
				}
			}
			return code_ast.make_expr(ast.UnionOrStructInitExpr{
				pos:             pos
				type_ident:      rt.ident
				fields:          fields
				origin_scope_id: rt.scope_id
			}), rt
		}
		else {
			return error('(${@FILE_LINE}) unsupported comptime result type "${rt.ident()}"')
		}
	}
}
