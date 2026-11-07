// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.ast
$import w.types
$import w.target
$import w.token

pub enum ComptimeKind {
	none
	bool
	int
	float
	string
}

pub struct ComptimeValue {
	kind         ComptimeKind
	bool_value   bool
	int_value    i64
	float_value  f64
	string_value string
}

pub struct ComptimeRunResult {
	key   string
	value string
}

// ComptimeExecResults contains `$run` results
pub struct ComptimeExecResults {
	values    []ComptimeRunResult
	is_reuse  bool
	allocator mem.Allocator
}

pub fn new_comptime_exec_results(allocator mem.Allocator) &ComptimeExecResults {
	results :: &ComptimeExecResults{
		@allocator: allocator
		values:     []ComptimeRunResult{@allocator: allocator}
		allocator:  allocator
	}
	return results
}

// start_reuse switches from saving to reusing
pub fn (r &ComptimeExecResults) start_reuse() {
	r.is_reuse = true
}

pub fn (r &ComptimeExecResults) free() {
	r.values.free()
}

fn (v ComptimeValue) is_true() bool {
	return match v.kind {
		.bool { v.bool_value }
		.int { v.int_value != 0 }
		.float { v.float_value != 0.0 }
		.string { v.string_value != '' && v.string_value != 'false' }
		else { false }
	}
}

@[inline]
fn make_comptime_value_bool(value bool) ComptimeValue {
	return ComptimeValue{
		kind:       .bool
		bool_value: value
	}
}

fn (c &Cat) target_os() string {
	os_name :: c.build_env.target_os()
	if os_name != '' {
		return os_name
	}
	$if @os.windows {
		return w.c_os_windows
	} $else $if @os.macos {
		return w.c_os_macos
	} $else $if @os.freebsd {
		return w.c_os_freebsd
	} $else $if @os.openbsd {
		return w.c_os_openbsd
	} $else $if @os.android {
		return w.c_os_android
	}
	return w.c_os_linux
}

fn (c &Cat) target_arch() string {
	if c.build_env.target_os() == w.c_os_wasm32_emcc {
		return 'wasm32'
	}
	arch :: c.build_env.target_arch()
	if arch != '' {
		return arch
	}
	return target.host_arch()
}

// make_comptime_value_const returns value of `@<namespace>.<value>` at `pos`.
fn (c &Cat) make_comptime_value_const(unit &Unit, scope_id string, const_data ast.ComptimeConstData, pos w.Pos, in_if bool) !ComptimeValue {
	match const_data.namespace {
		'os' {
			return make_comptime_value_bool(const_data.value == c.target_os())
		}
		'arch' {
			return make_comptime_value_bool(const_data.value == c.target_arch())
		}
		'backend' {
			return make_comptime_value_bool((const_data.value == 'c' && c.build_env.backend == .c) || (const_data.value == 'vm' && c.build_env.backend == .vm))
		}
		'build' {
			if const_data.value != 'prod' {
				return error('unknown `@build` constant "${const_data.value}"'@error)
			}
			return make_comptime_value_bool(c.build_env.prod)
		}
		'd' {
			if define := c.build_env.define(const_data.value) {
				return c.make_comptime_value_define(define)
			}
			if in_if {
				return make_comptime_value_bool(false)
			}
			return error('undefined compile-time define `@d.${const_data.value}` (pass `-d ${const_data.value}` or `-d ${const_data.value}=value`)'@error)
		}
		'code' {
			return c.make_comptime_value_code_const(scope_id, const_data.value, pos)
		}
		'w' {
			if const_data.value == 'modules' {
				return ComptimeValue{
					kind:         .string
					string_value: os.join_path(c.w_root, 'modules', c.allocator)
				}
			}
		}
		else {}
	}
	return error('unknown compile time constant `@${const_data.namespace}.${const_data.value}`'@error)
}

// make_comptime_value_define returns `value` of a `-d name=value` define as a number, bool or string.
fn (c &Cat) make_comptime_value_define(value string) ComptimeValue {
	if value == '' || value == 'true' {
		return make_comptime_value_bool(true)
	}
	if value == 'false' {
		return make_comptime_value_bool(false)
	}
	negative :: value.starts_with('-')
	digits := if negative { value.substr(1, int(value.len), c.allocator) } else { value }
	if parsed := w.parse_integer_literal(digits, c.allocator) {
		return ComptimeValue{
			kind:      .int
			int_value: if negative { -parsed.signed } else { parsed.signed }
		}
	}
	if digits.len > 0 && digits[0] >= `0` && digits[0] <= `9` && digits.contains('.') {
		float_value :: digits.f64()
		return ComptimeValue{
			kind:        .float
			float_value: if negative { -float_value } else { float_value }
		}
	}
	return ComptimeValue{
		kind:         .string
		string_value: value
	}
}

// make_comptime_value_code_const returns value of `@code.<value>` at `pos` in `scope_id`.
fn (c &Cat) make_comptime_value_code_const(scope_id string, value string, pos w.Pos) !ComptimeValue {
	allocator := c.allocator
	input :: c.facts.get_input(pos.input_id) or { w.Input{} }
	match value {
		'line' {
			return ComptimeValue{
				kind:      .int
				int_value: pos.line
			}
		}
		'column' {
			return ComptimeValue{
				kind:      .int
				int_value: pos.col + 1
			}
		}
		'file' {
			path := if input.type == .file { os.file_name(input.source, allocator) } else { '' }
			return ComptimeValue{
				kind:         .string
				string_value: path
			}
		}
		'file_abs' {
			path :: if input.type == .file { os.real_path(input.source, allocator) } else { '' }
			return ComptimeValue{
				kind:         .string
				string_value: path
			}
		}
		'dir' {
			return ComptimeValue{
				kind:         .string
				string_value: c.facts.code_dir(pos.input_id)
			}
		}
		'root' {
			return ComptimeValue{
				kind:         .string
				string_value: c.facts.code_root()
			}
		}
		'fn' {
			return ComptimeValue{
				kind:         .string
				string_value: c.fn_ctx.fn_name
			}
		}
		else {}
	}
	return error('unknown compile time constant `@code.${value}`'@error)
}

// make_comptime_value_eval evaluates `id` at compile time and returns its value.
// `in_if` is `true` for `$if` conditions, where undefined `@d.*` defines are `false`.
fn (c &Cat) make_comptime_value_eval(unit &Unit, scope_id string, id ast.ExprId, in_if bool) !ComptimeValue {
	a := unit.code_ast
	e := a.expr(id)
	match e.kind {
		.basic_lit {
			lit := e.data.lit
			match lit.lit_kind {
				.bool {
					return make_comptime_value_bool(lit.value == 'true')
				}
				.integer {
					parsed :: w.parse_integer_literal(lit.value, c.allocator) or {
						return error('invalid integer literal'@error)
					}
					return ComptimeValue{
						kind:      .int
						int_value: parsed.signed
					}
				}
				.float {
					return ComptimeValue{
						kind:        .float
						float_value: lit.value.f64()
					}
				}
				.string, .cstring {
					return ComptimeValue{
						kind:         .string
						string_value: lit.value
					}
				}
				.rune {
					return ComptimeValue{
						kind:      .int
						int_value: i64(utf8_first_rune(lit.value))
					}
				}
			}
		}
		.comptime_const {
			return c.make_comptime_value_const(unit, scope_id, e.data.ct_const, e.pos, in_if)
		}
		.group {
			return c.make_comptime_value_eval(unit, scope_id, e.data.group.left, in_if)
		}
		.cast_expr {
			value := c.make_comptime_value_eval(unit, scope_id, e.data.group.left, in_if)!
			return c.make_comptime_value_cast(value, c.type_resolve(e.data.group.tid, scope_id, e.pos))
		}
		.enum_value {
			for field in c.cur_enum_fields {
				if field.ident == e.data.ident.value {
					return ComptimeValue{
						kind:      .int
						int_value: field.value
					}
				}
			}
			// value compared to a `TypeInfo` kind
			kind_tid := c.type_of_builtin('TypeInfoKind')
			if kind_tid > 0 && c.ts.has_field(kind_tid, e.data.ident.value) {
				return ComptimeValue{
					kind:      .int
					int_value: c.ts.enum_field_value(kind_tid, e.data.ident.value)
				}
			}
		}
		.member {
			if a.expr_kind(e.data.ident.left) == .struct_init {
				// `Wrap{n: 2}.n`
				for key_value in a.expr(e.data.ident.left).data.struct_ini.kvs {
					if a.expr(key_value.key).data.ident.value == e.data.ident.value {
						return c.make_comptime_value_eval(unit, scope_id, key_value.value, in_if)
					}
				}
			}
			return c.make_comptime_value_member(unit, scope_id, e)
		}
		.comptime_expr {
			if e.data.ct.ct_ident == .sizeof && c.fn_ctx.unit == unit {
				tid := c.type_of_operand(id) or { return error(c_sizeof_value_msg) }
				return ComptimeValue{
					kind:      .int
					int_value: c.type_layout_size(tid)
				}
			}
			if e.data.ct.ct_ident == .if {
				body := c.comptime_if_branch(unit, scope_id, e.data.ct.left) or {
					return error('no `\$if` branch is taken'@error)
				}
				body_stmt := a.stmt(body)
				if body_stmt.kind == .block && body_stmt.data.block.body.len > 0 {
					last := body_stmt.data.block.body[int(body_stmt.data.block.body.len) - 1]
					if a.stmt_kind(last) == .expr_stmt {
						return c.make_comptime_value_eval(unit, scope_id, a.stmt(last).data.es.expr, in_if)
					}
				}
			}
		}
		.ident {
			for field in c.cur_enum_fields {
				if field.ident == e.data.ident.value {
					return ComptimeValue{
						kind:      .int
						int_value: field.value
					}
				}
			}
			if poly_value := c.poly_value_binding(e.data.ident.value) {
				return ComptimeValue{
					kind:      .int
					int_value: poly_value
				}
			}
			if e.data.ident.value in c.comptime_block_locals {
				return c.make_comptime_value_eval(unit, scope_id, c.comptime_block_locals[e.data.ident.value], in_if)
			}
			if c.fn_ctx.unit == unit {
				local_index :: c.find_local(e.data.ident.value)
				if local_index >= 0 && c.fn_ctx.locals[local_index].comptime_value != ast.c_nothing {
					return c.make_comptime_value_eval(unit, scope_id, c.fn_ctx.locals[local_index].comptime_value, in_if)
				}
			}
			if const_id := c.comptime_const_value(unit, e.data.ident.value) {
				c.run_comptime_const(unit, e.data.ident.value, const_id)!
				return c.make_comptime_value_eval(unit, scope_id, const_id, in_if)
			}
			if in_if && e.data.ident.value in unit.comptime_vars {
				return c.make_comptime_value_eval(unit, scope_id, unit.comptime_vars[e.data.ident.value], in_if)
			}
			if in_if && c.build_env.has_define(e.data.ident.value) {
				return error('`\$if ${e.data.ident.value} { ... }` is not allowed for `-d ${e.data.ident.value}` defines. Use `\$if @d.${e.data.ident.value} { ... }` instead'@error)
			}
			if in_if {
				return error('"${e.data.ident.value}" in `\$if ${e.data.ident.value} { ... }` is unknown. Declare it as a `::` constant or use `\$if @d.${e.data.ident.value} { ... }` for a `-d` define'@error)
			}
			return error('`${e.data.ident.value}` is not a compile time constant'@error)
		}
		.string_inter {
			sinter :: a.sinter_data(e)
			out := ''
			for i, part in sinter.strs {
				out = '${out}${part}'@(c.allocator)
				if i < sinter.exprs.len {
					value := c.make_comptime_value_eval(unit, scope_id, sinter.exprs[i], in_if)!
					out = '${out}${c.comptime_value_string(value)}'@(c.allocator)
				}
			}
			return ComptimeValue{
				kind:         .string
				string_value: out
			}
		}
		.call {
			if a.expr_kind(e.data.call.left) == .ident {
				return c.make_comptime_value_run_call(unit, id)
			}
			return c.make_comptime_value_call(unit, scope_id, e, in_if)
		}
		.prefix {
			value := c.make_comptime_value_eval(unit, scope_id, e.data.prefix.right, in_if)!
			match e.data.prefix.operator.kind {
				.not {
					return make_comptime_value_bool(!value.is_true())
				}
				.bit_not {
					return ComptimeValue{
						kind:      .int
						int_value: ~value.int_value
					}
				}
				.dash {
					if value.kind == .float {
						return ComptimeValue{
							kind:        .float
							float_value: -value.float_value
						}
					}
					return ComptimeValue{
						kind:      .int
						int_value: -value.int_value
					}
				}
				else {}
			}
		}
		.infix {
			op := e.data.infix.operator.kind
			if (op == .key_in || op == .not_in) && a.expr_kind(e.data.infix.right) == .array_init {
				// `'x' in ['x', 'y']`
				left := c.make_comptime_value_eval(unit, scope_id, e.data.infix.left, in_if)!
				found := false
				for elem_id in a.expr(e.data.infix.right).data.array_ini.exprs {
					value := c.make_comptime_value_eval(unit, scope_id, elem_id, in_if)!
					if left.is_same_value(value) {
						found = true
					}
				}
				return make_comptime_value_bool(if op == .key_in { found } else { !found })
			}
			if op == .key_in || op == .not_in {
				// `'x' in item.attributes`
				right_expr := a.expr(e.data.infix.right)
				if right_expr.kind == .member && right_expr.data.ident.value == 'attributes'
					&& a.expr_kind(right_expr.data.ident.left) == .ident {
					if item := c.comptime_for_item(a.expr(right_expr.data.ident.left).data.ident.value) {
						left := c.make_comptime_value_eval(unit, scope_id, e.data.infix.left, in_if)!
						found := false
						for attr in item.attrs {
							if attr == left.string_value || attr.all_before(':', c.allocator) == left.string_value {
								found = true
							}
						}
						return make_comptime_value_bool(if op == .key_in { found } else { !found })
					}
				}
			}
			left := c.make_comptime_value_eval(unit, scope_id, e.data.infix.left, in_if)!
			if op == .and {
				if !left.is_true() {
					return make_comptime_value_bool(false)
				}
				return make_comptime_value_bool(c.make_comptime_value_eval(unit, scope_id, e.data.infix.right, in_if)!.is_true())
			}
			if op == .or {
				if left.is_true() {
					return make_comptime_value_bool(true)
				}
				return make_comptime_value_bool(c.make_comptime_value_eval(unit, scope_id, e.data.infix.right, in_if)!.is_true())
			}
			right := c.make_comptime_value_eval(unit, scope_id, e.data.infix.right, in_if)!
			return left.make_comptime_value_binary_op(op, right, e.pos)
		}
		else {}
	}
	return error('expression is not known at compile time'@error)
}

// make_comptime_value_cast returns `value` converted to primitive type `tid` like C converts it, or `value` for other types.
fn (c &Cat) make_comptime_value_cast(value ComptimeValue, tid types.TypeId) !ComptimeValue {
	prim := c.type_prim(tid)
	if prim == .unknown || prim.is_untyped() {
		return value
	}
	if value.kind != .bool && value.kind != .int && value.kind != .float {
		return error('(${@code.file}:${@code.line}) compile time cast to `${prim.name()}` requires a number or bool'@error)
	}
	if prim == .bool {
		return make_comptime_value_bool(value.is_true())
	}
	if prim.is_float() {
		float_value := if value.kind == .float { value.float_value } else { f64(value.as_int()) }
		return ComptimeValue{
			kind:        .float
			float_value: if prim == .f32 { f64(f32(float_value)) } else { float_value }
		}
	}
	int_value := if value.kind == .float { i64(value.float_value) } else { value.as_int() }
	bits := c.type_layout_size(tid) * 8
	if bits > 0 && bits < 64 {
		mask := (i64(1) << bits) - 1
		int_value = int_value & mask
		if prim.is_signed_integer() && int_value & (i64(1) << (bits - 1)) != 0 {
			int_value = int_value | ~mask
		}
	}
	return ComptimeValue{
		kind:      .int
		int_value: int_value
	}
}

// as_int returns int or bool `v` as an integer.
fn (v &ComptimeValue) as_int() i64 {
	if v.kind == .bool {
		return if v.bool_value { i64(1) } else { i64(0) }
	}
	return v.int_value
}

// is_same_value returns `true` if `v` and `other` are of same kind and equal.
fn (v &ComptimeValue) is_same_value(other ComptimeValue) bool {
	if v.kind != other.kind {
		return false
	}
	return match v.kind {
		.bool { v.bool_value == other.bool_value }
		.int { v.int_value == other.int_value }
		.float { v.float_value == other.float_value }
		.string { v.string_value == other.string_value }
		else { true }
	}
}

// make_comptime_value_binary_op returns result of binary operator `op` applied to `v` and `right`.
fn (v &ComptimeValue) make_comptime_value_binary_op(op token.Kind, right ComptimeValue, pos w.Pos) !ComptimeValue {
	left := *v
	if left.kind == .string || right.kind == .string {
		if left.kind != right.kind && (left.kind == .bool || right.kind == .bool) && (op == .eq || op == .ne) {
			bool_value :: if left.kind == .bool { left } else { right }
			string_value :: if left.kind == .string { left } else { right }
			return error('(${@code.file}:${@code.line}) a `\$if` condition can not compare a bool (`${bool_value.bool_value}`) to a string (`${string_value.string_value}`). NOTE: a missing `-d` define evaluates to `false`. A define may be unset. Check `\$if @d.<define> { ... }`'@error)
		}
		order :: compare_strings(left.string_value, right.string_value)
		match op {
			.eq { return make_comptime_value_bool(left.string_value == right.string_value) }
			.ne { return make_comptime_value_bool(left.string_value != right.string_value) }
			.lt { return make_comptime_value_bool(order < 0) }
			.le { return make_comptime_value_bool(order <= 0) }
			.gt { return make_comptime_value_bool(order > 0) }
			.ge { return make_comptime_value_bool(order >= 0) }
			else {}
		}
		return error('unsupported compile time string operator'@error)
	}
	if left.kind == .bool && right.kind == .bool {
		match op {
			.eq { return make_comptime_value_bool(left.bool_value == right.bool_value) }
			.ne { return make_comptime_value_bool(left.bool_value != right.bool_value) }
			else {}
		}
		return error('unsupported compile time bool operator'@error)
	}
	if left.kind == .bool || right.kind == .bool {
		return error('(${@code.file}:${@code.line}) compile time operator can not mix a bool with a number'@error)
	}
	if left.kind == .float || right.kind == .float {
		left_float :: if left.kind == .float { left.float_value } else { f64(left.int_value) }
		right_float := if right.kind == .float { right.float_value } else { f64(right.int_value) }
		match op {
			.plus { return ComptimeValue{kind: .float, float_value: left_float + right_float} }
			.dash { return ComptimeValue{kind: .float, float_value: left_float - right_float} }
			.star { return ComptimeValue{kind: .float, float_value: left_float * right_float} }
			.slash { return ComptimeValue{kind: .float, float_value: left_float / right_float} }
			.eq { return make_comptime_value_bool(left_float == right_float) }
			.ne { return make_comptime_value_bool(left_float != right_float) }
			.lt { return make_comptime_value_bool(left_float < right_float) }
			.le { return make_comptime_value_bool(left_float <= right_float) }
			.gt { return make_comptime_value_bool(left_float > right_float) }
			.ge { return make_comptime_value_bool(left_float >= right_float) }
			else {}
		}
		return error('unsupported compile time float operator'@error)
	}
	if (op == .slash || op == .mod) && right.int_value == 0 {
		return error('(${@code.file}:${@code.line}) compile time division by zero'@error)
	}
	match op {
		.plus { return ComptimeValue{kind: .int, int_value: left.int_value + right.int_value} }
		.dash { return ComptimeValue{kind: .int, int_value: left.int_value - right.int_value} }
		.star { return ComptimeValue{kind: .int, int_value: left.int_value * right.int_value} }
		.slash { return ComptimeValue{kind: .int, int_value: left.int_value / right.int_value} }
		.mod { return ComptimeValue{kind: .int, int_value: left.int_value % right.int_value} }
		.left_shift { return ComptimeValue{kind: .int, int_value: left.int_value << right.int_value} }
		.right_shift { return ComptimeValue{kind: .int, int_value: left.int_value >> right.int_value} }
		.amp { return ComptimeValue{kind: .int, int_value: left.int_value & right.int_value} }
		.pipe { return ComptimeValue{kind: .int, int_value: left.int_value | right.int_value} }
		.eq { return make_comptime_value_bool(left.int_value == right.int_value) }
		.ne { return make_comptime_value_bool(left.int_value != right.int_value) }
		.lt { return make_comptime_value_bool(left.int_value < right.int_value) }
		.le { return make_comptime_value_bool(left.int_value <= right.int_value) }
		.gt { return make_comptime_value_bool(left.int_value > right.int_value) }
		.ge { return make_comptime_value_bool(left.int_value >= right.int_value) }
		else {}
	}
	return error('unsupported compile time operator'@error)
}

// compare_strings returns -1, 0 or 1 from comparing `left` and `right` bytewise.
fn compare_strings(left string, right string) int {
	min_len :: if left.len < right.len { left.len } else { right.len }
	for i := u32(0); i < min_len; i++ {
		if left[i] != right[i] {
			return if left[i] < right[i] { -1 } else { 1 }
		}
	}
	if left.len == right.len {
		return 0
	}
	return if left.len < right.len { -1 } else { 1 }
}

// utf8_first_rune returns first rune of UTF-8 encoded `text`.
fn utf8_first_rune(text string) u32 {
	if text.len == 0 {
		return 0
	}
	first_byte :: u32(text[0])
	if first_byte < 0x80 || text.len < 2 {
		return first_byte
	}
	if first_byte < 0xe0 {
		return ((first_byte & 0x1f) << 6) | (u32(text[1]) & 0x3f)
	}
	if first_byte < 0xf0 || text.len < 4 {
		return ((first_byte & 0x0f) << 12) | ((u32(text[1]) & 0x3f) << 6) | (u32(text[2]) & 0x3f)
	}
	return ((first_byte & 0x07) << 18) | ((u32(text[1]) & 0x3f) << 12) | ((u32(text[2]) & 0x3f) << 6) | (u32(text[3]) & 0x3f)
}

// make_comptime_value_call evaluates calls of `TypeInfo` and string methods.
fn (c &Cat) make_comptime_value_call(unit &Unit, scope_id string, e ast.Expr, in_if bool) !ComptimeValue {
	a := unit.code_ast
	call :: e.data.call
	callee :: a.expr(call.left)
	if callee.kind != .member {
		return error('unsupported compile time call'@error)
	}
	method :: callee.data.ident.value
	recv := callee.data.ident.left
	if tid := c.typeinfo_operand_type(unit, recv) {
		return c.make_comptime_value_typeinfo_call(unit, scope_id, tid, method, call.exprs, e.pos, in_if)
	}
	if call.exprs.len != 1 {
		return error('unsupported compile time call'@error)
	}
	arg :: c.make_comptime_value_eval(unit, scope_id, call.exprs[0], in_if)!
	recv_value := c.make_comptime_value_eval(unit, scope_id, recv, in_if)!
	if recv_value.kind != .string || arg.kind != .string {
		return error('unsupported compile time call'@error)
	}
	// TODO: support the other `string` methods
	match method {
		'starts_with' { return make_comptime_value_bool(recv_value.string_value.starts_with(arg.string_value)) }
		'ends_with' { return make_comptime_value_bool(recv_value.string_value.ends_with(arg.string_value)) }
		'contains' { return make_comptime_value_bool(recv_value.string_value.contains(arg.string_value)) }
		else { return error('unsupported compile time call'@error) }
	}
}

// typeinfo_operand_type returns type of `TypeInfo` expression `id`, a `$typeof(...)`, or `none`.
fn (c &Cat) typeinfo_operand_type(unit &Unit, id ast.ExprId) ?types.TypeId {
	e :: unit.code_ast.expr(id)
	if e.kind == .ident {
		return c.local_typeof(unit, e.data.ident.value)
	}
	if e.kind == .comptime_expr && e.data.ct.ct_ident == .typeof {
		return c.type_of_typeof_operand(id)
	}
	return none
}

// make_comptime_value_typeinfo_call runs W method `method` of `TypeInfo` of `tid` with `args` at compile time.
// make_comptime_value_typeinfo_call returns the method's result.
fn (c &Cat) make_comptime_value_typeinfo_call(unit &Unit, scope_id string, tid types.TypeId, method string, args []ast.ExprId, pos w.Pos, in_if bool) !ComptimeValue {
	if 'global.TypeInfo.${method}' !in c.methods {
		return error('`TypeInfo` has no method `${method}`'@error)
	}
	arg_sources := []string{cap: args.len, @allocator: c.allocator}
	for arg_id in args {
		arg :: c.make_comptime_value_eval(unit, scope_id, arg_id, in_if)!
		arg_sources << match arg.kind {
			.string { "'${escape_raw(arg.string_value, c.allocator)}'"@(c.allocator) }
			.int { '${arg.int_value}'@(c.allocator) }
			.bool { '${arg.bool_value}'@(c.allocator) }
			else { return error('`TypeInfo.${method}` takes only string, int and bool values at compile time'@error) }
		}
	}
	// new expression for all calls since `$modify` blocks has to run again for other types
	source :: '${c.typeinfo_source(tid, false)}.${method}(${arg_sources.join(', ', c.allocator)})'@(c.allocator)
	// the call runs in program scope - currently `$run` in modules can not have temporaries. Methods visible to `unit` should be in `source`.
	saved_ctx :: c.fn_ctx
	c.fn_ctx = c.make_fn_ctx(c.program, '', saved_ctx.key, 0)
	defer {
		c.fn_ctx = saved_ctx
	}
	call_id :: c.parse_expr_source(source, pos) or { return error('unsupported compile time call'@error) }
	return c.make_comptime_value_run_call(c.program, call_id)
}

// sizeof_unsized_error reports `$sizeof` of a `@[foreign]` struct without `@[size]`.
fn (c &Cat) sizeof_unsized_error(tid types.TypeId, pos w.Pos) {
	c.error('(${@code.file}:${@code.line}) `\$sizeof`: `${c.type_source_name(tid)}` is a `@[foreign]` C struct without `@[size: <bytes>]`, so its C size is unknown'@error, pos)
}

// comptime_const_value returns value expression of top-level `::` constant `ident` in `unit` or program, or `none`.
fn (c &Cat) comptime_const_value(unit &Unit, ident string) ?ast.ExprId {
	if ident in unit.comptime_consts {
		return unit.comptime_consts[ident]
	}
	if ident in c.program.comptime_consts && unit != c.program {
		return c.program.comptime_consts[ident]
	}
	return none
}

// make_comptime_value_if_cond evaluates `$if` condition `id` and returns its value, a bool unless it is a `@d.*` define.
fn (c &Cat) make_comptime_value_if_cond(unit &Unit, scope_id string, id ast.ExprId) !ComptimeValue {
	value :: c.make_comptime_value_eval(unit, scope_id, id, true)!
	if value.kind == .bool || unit.code_ast.expr(id).kind == .comptime_const {
		return value
	}
	got :: match value.kind {
		.int { 'int: ${value.int_value}'@(c.allocator) }
		.float { 'float: ${value.float_value}'@(c.allocator) }
		.string { 'string: ${value.string_value}'@(c.allocator) }
		else { 'none' }
	}
	return error('(${@code.file}:${@code.line}) resulting value of comptime `\$if` condition is not a bool, got ${got}'@error)
}

// comptime_if_branch returns body block of taken branch of `$if` expression `id`, or `none`.
fn (c &Cat) comptime_if_branch(unit &Unit, scope_id string, id ast.ExprId) ?ast.StmtId {
	a := unit.code_ast
	e :: a.expr(id)
	if_data :: e.data.if
	cond := c.make_comptime_value_if_cond(unit, scope_id, if_data.cond) or {
		c.error(err.msg(), a.expr(if_data.cond).pos)
		return none
	}
	if cond.is_true() {
		return if_data.body
	}
	for elseif in if_data.elseif {
		elseif_value := c.make_comptime_value_if_cond(unit, scope_id, elseif.cond) or {
			c.error(err.msg(), a.expr(elseif.cond).pos)
			return none
		}
		if elseif_value.is_true() {
			return elseif.body
		}
	}
	if if_data.else_id != ast.c_nothing {
		return if_data.else_id
	}
	return none
}

// comptime_string returns constant string value of `id`, or `none`.
fn (c &Cat) comptime_string(unit &Unit, scope_id string, id ast.ExprId) ?string {
	value :: c.make_comptime_value_eval(unit, scope_id, id, false) or { return none }
	if value.kind != .string {
		return none
	}
	return value.string_value
}

// comptime_value_string returns `value` formatted for `$println`.
fn (c &Cat) comptime_value_string(value ComptimeValue) string {
	return match value.kind {
		.bool {
			if value.bool_value {
				'true'
			} else {
				'false'
			}
		}
		.int { '${value.int_value}'@(c.allocator) }
		.float { '${value.float_value}'@(c.allocator) }
		.string { value.string_value }
		else { '' }
	}
}

// comptime_print runs `$println`, `$print`, `$eprintln`, `$eprint` or `$error` of `expr`.
fn (c &Cat) comptime_print(unit &Unit, scope_id string, kind ast.CompileTimeIdent, expr ast.ExprId, pos w.Pos) {
	if c.has_errors {
		// a `$error` ends the compile time output
		return
	}
	value := c.make_comptime_value_eval(unit, scope_id, expr, false) or {
		c.error(err.msg(), pos)
		return
	}
	text := c.comptime_value_string(value)
	match kind {
		.println { println(text) }
		.print { print(text) }
		.eprintln { eprintln(text) }
		.eprint { eprint(text) }
		else { c.error(text, pos) }
	}
}
