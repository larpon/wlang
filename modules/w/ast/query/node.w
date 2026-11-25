// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.types

pub enum Kind {
	null
	bool
	integer // `1`, `-1`, `0x10`, `1_000`
	float
	string // *without* interpolation
	enum // `.name`
	array // `[a, b]` or `[]T{}`
	map // `#{'a': 1}` or `#[K]V{}`. keys can be strings, numbers, bools or enum values
	struct // `Name{field: value}`, or the top-level declarations of a document
	struct_decl // `struct Name {...}`, its fields are `.field_decl`s
	union_decl // `union Name {...}`, its fields are `.field_decl`s
	enum_decl // `enum Name {...}`, its fields are `.enum_variant`s
	field_decl // `name Type = default` of a struct or union declaration
	enum_variant // `name = value` of an enum declaration
	alias_decl // `alias Name = Type`
	fn_decl // `fn name(a int) string {...}` or a method, its fields are the parameters without the receiver
	fn_param // `name Type` of a fn declaration
	code // anything else
}

// Node represents a value in a W AST.
pub struct Node {
	doc     &Doc = nil
	input   int // index in `Doc.inputs`
	id      ast.ExprId // `0` for a `.null` node
	key     string // query key. e.g. declaration, field, index or key of map
	key_id  ast.ExprId // key of a map value, `0` for others
	stmt_id ast.StmtId // top-level declaration, `0` for others
	member  int = -1 // index of a field or variant of a struct, union or enum declaration
	is_root bool // `true` if top-level declarations
}

// kind returns kind of value of `n`.
pub fn (n &Node) kind() Kind {
	if n.is_root {
		return .struct
	}
	if n.stmt_id != 0 {
		stmt := n.stmt()
		if stmt.kind == .struct_decl {
			if n.member >= 0 {
				return .field_decl
			}
			return if n.code_ast().struct_decl_data(stmt).is_union { .union_decl } else { .struct_decl }
		}
		if stmt.kind == .enum_decl {
			return if n.member >= 0 { .enum_variant } else { .enum_decl }
		}
		if stmt.kind == .alias_decl {
			return .alias_decl
		}
		if stmt.kind == .decl && n.is_fn_decl() {
			return if n.member >= 0 { .fn_param } else { .fn_decl }
		}
	}
	if n.id == 0 {
		return .null
	}
	e := n.expr()
	match e.kind {
		.basic_lit {
			return match e.data.lit.lit_kind {
				.bool { .bool }
				.integer { .integer }
				.float { .float }
				.string { .string }
				else { .code }
			}
		}
		.prefix {
			if e.data.prefix.operator.lexeme == '-' {
				right := n.with_id(e.data.prefix.right).kind()
				if right == .integer || right == .float {
					return right
				}
			}
		}
		.enum_value {
			return .enum
		}
		.array_init {
			data := e.data.array_ini
			if data.is_fixed || data.init_id != 0 || data.cap_id != 0 || data.alloc_id != 0 {
				return .code
			}
			// `[a, b]`, or `[]T{}` without `len:`
			if n.doc.types_reg.is_unknown(data.tid) || (data.exprs.len == 0 && data.len_id == 0) {
				return .array
			}
		}
		.map_init {
			data := e.data.map_ini
			if data.alloc_id != 0 {
				return .code
			}
			for kv in data.kvs {
				key := n.with_id(kv.key).kind()
				if key !in [.string, .integer, .float, .bool, .enum] {
					return .code
				}
			}
			return .map
		}
		.struct_init {
			data := e.data.struct_ini
			if data.poly_args.len > 0 {
				return .code
			}
			for kv in data.kvs {
				key := n.code_ast().expr(kv.key)
				if key.kind != .ident || key.data.ident.value == w.c_spread_init_key || key.data.ident.value.starts_with('@') {
					return .code
				}
			}
			return .struct
		}
		else {}
	}
	return .code
}

// string returns value of a string, or an empty string.
pub fn (n &Node) string() string {
	if n.kind() != .string {
		return ''
	}
	return n.expr().data.lit.value
}

// i64 returns value of an integer, or `0`.
pub fn (n &Node) i64() i64 {
	if n.kind() != .integer {
		return 0
	}
	e := n.expr()
	if e.kind == .prefix {
		return -n.with_id(e.data.prefix.right).i64()
	}
	return e.data.lit.value.i64()
}

// int returns value of an integer, or `0`.
pub fn (n &Node) int() int {
	return int(n.i64())
}

// f64 returns value of a float or integer, or `0.0`.
pub fn (n &Node) f64() f64 {
	kind := n.kind()
	if kind == .integer {
		return f64(n.i64())
	}
	if kind != .float {
		return 0.0
	}
	e := n.expr()
	if e.kind == .prefix {
		return -n.with_id(e.data.prefix.right).f64()
	}
	return e.data.lit.value.replace('_', '', context.temp_allocator).f64()
}

// bool returns value of a bool, or `false`.
pub fn (n &Node) bool() bool {
	return n.kind() == .bool && n.expr().data.lit.value == 'true'
}

// enum_name returns the name of an enum value without `.`, or an empty string.
pub fn (n &Node) enum_name() string {
	if n.kind() != .enum {
		return ''
	}
	return n.expr().data.ident.value
}

// type_name returns `Name` of `Name{...}`, or an empty string.
pub fn (n &Node) type_name() string {
	kind := n.kind()
	if kind in [.struct_decl, .union_decl, .enum_decl, .alias_decl] {
		return n.key
	}
	if kind != .struct || n.is_root {
		return ''
	}
	return n.expr().data.struct_ini.value
}

// decl_type returns the type of a field declaration or fn parameter or the target type of an alias, or an `.unknown`
// type. The type of a variadic parameter `name ...T` is `[]T`.
pub fn (n &Node) decl_type() Type {
	kind := n.kind()
	tid := if kind == .field_decl {
		n.code_ast().struct_decl_data(n.stmt()).struct_fields[n.member].tid
	} else if kind == .alias_decl {
		n.stmt().data.alias_decl.target_tid
	} else if kind == .fn_param {
		n.fn_data().params[n.member].tid
	} else {
		types.TypeId(0)
	}
	return Type{
		doc:   n.doc
		input: n.input
		tid:   tid
	}
}

// type_source returns the type of a field declaration or the target type of an alias as W code, or an empty string.
pub fn (n &Node) type_source(a mem.Allocator) string {
	return n.decl_type().source(a)
}

// decl_value returns the default value of a field declaration or the value of an enum variant, or a `.null` node.
pub fn (n &Node) decl_value() Node {
	kind := n.kind()
	if kind == .field_decl {
		return n.with_id(n.code_ast().struct_decl_data(n.stmt()).struct_fields[n.member].default_id)
	}
	if kind == .enum_variant {
		return n.with_id(n.code_ast().enum_decl_data(n.stmt()).enum_fields[n.member].value_id)
	}
	return n.null()
}

// attributes returns the attributes of a struct, union or enum declaration or of a field declaration as W code.
pub fn (n &Node) attributes(a mem.Allocator) []string {
	out := []string{@allocator: a}
	kind := n.kind()
	if kind !in [.struct_decl, .union_decl, .enum_decl, .alias_decl, .field_decl, .fn_decl] {
		return out
	}
	code_ast := n.code_ast()
	stmt := n.stmt()
	attributes := if kind == .enum_decl {
		code_ast.enum_decl_data(stmt).attributes
	} else if kind == .alias_decl {
		stmt.data.alias_decl.attributes
	} else if kind == .fn_decl {
		n.fn_data().attributes
	} else if kind == .field_decl {
		code_ast.struct_decl_data(stmt).struct_fields[n.member].attributes
	} else {
		code_ast.struct_decl_data(stmt).attributes
	}
	for attribute in attributes {
		if attribute.ident == '' {
			continue
		}
		if attribute.value == 0 {
			out << attribute.ident.clone(a)
		} else {
			out << '${attribute.ident}: ${n.with_id(attribute.value).source(a)}'@(a)
		}
	}
	return out
}

// is_pub returns `true` if `n` is a top-level declaration declared `pub`.
pub fn (n &Node) is_pub() bool {
	if n.stmt_id == 0 || n.member >= 0 {
		return false
	}
	stmt := n.stmt()
	return match stmt.kind {
		.decl { stmt.data.decl.is_pub }
		.struct_decl { n.code_ast().struct_decl_data(stmt).is_pub }
		.enum_decl { n.code_ast().enum_decl_data(stmt).is_pub }
		.alias_decl { stmt.data.alias_decl.is_pub }
		else { false }
	}
}

// items returns items of an array, or an empty array.
pub fn (n &Node) items(a mem.Allocator) []Node {
	out := []Node{@allocator: a}
	if n.kind() != .array {
		return out
	}
	for id in n.expr().data.array_ini.exprs {
		out << n.with_id(id)
	}
	return out
}

// fields returns fields of a struct or values of a map, or an empty array.
// NOTE: fields of the root are the top-level declarations
pub fn (n &Node) fields(a mem.Allocator) []Node {
	if n.is_root {
		return n.doc.decls(a)
	}
	out := []Node{@allocator: a}
	kind := n.kind()
	code_ast := n.code_ast()
	if kind == .struct {
		for kv in n.expr().data.struct_ini.kvs {
			out << Node{
				doc:   n.doc
				input: n.input
				id:    kv.value
				key:   code_ast.expr(kv.key).data.ident.value
			}
		}
	} else if kind == .map {
		for kv in n.expr().data.map_ini.kvs {
			key := n.with_id(kv.key)
			out << Node{
				doc:    n.doc
				input:  n.input
				id:     kv.value
				key:    if key.kind() == .string { key.string() } else { key.source(n.doc.allocator) }
				key_id: kv.key
			}
		}
	} else if kind == .struct_decl || kind == .union_decl {
		for i, field in code_ast.struct_decl_data(n.stmt()).struct_fields {
			out << n.member_node(i, field.ident)
		}
	} else if kind == .enum_decl {
		for i, variant in code_ast.enum_decl_data(n.stmt()).enum_fields {
			out << n.member_node(i, variant.ident)
		}
	} else if kind == .fn_decl {
		fn_data := n.fn_data()
		for i, param in fn_data.params {
			if i > 0 || !fn_data.is_method {
				out << n.member_node(i, param.ident)
			}
		}
	}
	return out
}

// receiver returns the receiver of a method declaration, or a `.null` node.
pub fn (n &Node) receiver() Node {
	if n.kind() != .fn_decl || !n.fn_data().is_method {
		return n.null()
	}
	return n.member_node(0, n.fn_data().params[0].ident)
}

// return_type returns the return type of a fn declaration, or an `.unknown` type for none.
pub fn (n &Node) return_type() Type {
	return Type{
		doc:   n.doc
		input: n.input
		tid:   if n.kind() == .fn_decl { n.fn_data().return_tid } else { types.TypeId(0) }
	}
}

// is_variadic returns `true` for a fn parameter `name ...T`.
pub fn (n &Node) is_variadic() bool {
	return n.kind() == .fn_param && n.fn_data().params[n.member].is_variadic
}

// methods returns the method declarations in the document of a struct, union, enum or alias declaration.
pub fn (n &Node) methods(a mem.Allocator) []Node {
	out := []Node{@allocator: a}
	if n.kind() !in [.struct_decl, .union_decl, .enum_decl, .alias_decl] {
		return out
	}
	for decl in n.doc.decls(context.temp_allocator) {
		receiver := decl.receiver()
		if receiver.kind() == .fn_param && receiver.decl_type().name() == n.key {
			out << decl
		}
	}
	return out
}

// signature returns the signature of a fn declaration as W code, like `fn (r &T) name(a int, b ...string) !int`, or
// an empty string.
pub fn (n &Node) signature(a mem.Allocator) string {
	if n.kind() != .fn_decl {
		return ''
	}
	params := []string{@allocator: a}
	for param in n.fields(a) {
		params << param.source(a)
	}
	receiver := n.receiver()
	recv := if receiver.kind() == .null { '' } else { '(${receiver.source(a)}) '@(a) }
	ret := n.return_type().source(a)
	pub_prefix := if n.is_pub() { 'pub ' } else { '' }
	if ret == '' {
		return '${pub_prefix}fn ${recv}${n.key}(${params.join(', ', a)})'@(a)
	}
	return '${pub_prefix}fn ${recv}${n.key}(${params.join(', ', a)}) ${ret}'@(a)
}

// get returns field `name` of a struct or the value of key `name` of a map, or a `.null` node.
pub fn (n &Node) get(name string) Node {
	for field in n.fields(context.temp_allocator) {
		if field.key == name {
			return field
		}
	}
	return Node{
		doc: n.doc
		key: name
	}
}

// key_node returns the key of a map value, or a `.null` node.
pub fn (n &Node) key_node() Node {
	return if n.key_id == 0 { n.null() } else { n.with_id(n.key_id) }
}

// value returns the value at `path` in `n`, or a `.null` node.
// `path` supports a small query syntax:
// fields and map keys can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (n &Node) value(path string) Node {
	current := *n
	len := int(path.len)
	i := 0
	for i < len {
		c := path.str[i]
		if c == `.` {
			i++
			continue
		}
		if c == `[` {
			i++
			index := 0
			digits := 0
			for i < len && path.str[i] >= `0` && path.str[i] <= `9` {
				index = index * 10 + int(path.str[i] - `0`)
				digits++
				i++
			}
			if digits == 0 || i >= len || path.str[i] != `]` || current.kind() != .array {
				return n.null()
			}
			i++
			exprs := current.expr().data.array_ini.exprs
			if index >= exprs.len {
				return n.null()
			}
			current = current.with_id(exprs[index])
			continue
		}
		start := i
		end := i
		if c == `"` || c == `'` {
			start++
			i++
			for i < len && path.str[i] != c {
				i++
			}
			if i >= len {
				return n.null()
			}
			end = i
			i++
		} else {
			for i < len && path.str[i] != `.` && path.str[i] != `[` {
				i++
			}
			end = i
		}
		current = current.get(string{
			str: path.str + start
			len: u32(end - start)
		})
		if current.kind() == .null {
			return n.null()
		}
	}
	return current
}

// value_opt returns value at `path` in `n`, or an error if there is none.
// See also: `value`
pub fn (n &Node) value_opt(path string) !Node {
	value := n.value(path)
	if value.kind() == .null {
		return error('no value at `${path}`'@error)
	}
	return value
}

// first_non_literal returns the first value in `n` or its items and fields that is code or a declaration, or `none`.
pub fn (n &Node) first_non_literal() ?Node {
	kind := n.kind()
	if !kind.is_literal() {
		return *n
	}
	if kind == .array || kind == .struct || kind == .map {
		children := if kind == .array { n.items(context.temp_allocator) } else { n.fields(context.temp_allocator) }
		for child in children {
			found := child.first_non_literal() or { continue }
			return found
		}
	}
	return none
}

// is_literal returns `true` for the kinds of literal values.
pub fn (k Kind) is_literal() bool {
	return k in [.bool, .integer, .float, .string, .enum, .array, .map, .struct]
}

// pos returns the position of `n`.
// NOTE: root and `.null` nodes does not have a valid Pos.
pub fn (n &Node) pos() w.Pos {
	kind := n.kind()
	if n.is_root || kind == .null {
		return w.Pos{
			input_id: n.doc.inputs[0].input_id
		}
	}
	return match kind {
		.struct_decl, .union_decl, .enum_decl, .alias_decl { n.stmt().pos }
		.field_decl { n.code_ast().struct_decl_data(n.stmt()).struct_fields[n.member].pos }
		.enum_variant { n.code_ast().enum_decl_data(n.stmt()).enum_fields[n.member].pos }
		.fn_decl { n.stmt().pos }
		.fn_param { n.fn_data().params[n.member].pos }
		else { n.expr().pos }
	}
}

// source returns `n` formatted as W code.
pub fn (n &Node) source(a mem.Allocator) string {
	if n.is_root {
		return n.doc.format(a)
	}
	input := n.doc.inputs[n.input]
	match n.kind() {
		.null {
			return ''
		}
		.struct_decl, .union_decl, .enum_decl, .alias_decl, .fn_decl {
			return ast.format_stmt(input.code_ast, n.doc.types_reg, input.source, n.stmt_id, a)
		}
		.field_decl {
			value := n.decl_value()
			if value.kind() == .null {
				return '${n.key} ${n.type_source(a)}'@(a)
			}
			return '${n.key} ${n.type_source(a)} = ${value.source(a)}'@(a)
		}
		.fn_param {
			param_type := n.decl_type()
			if n.is_variadic() {
				return '${n.key} ...${param_type.elem_type().source(a)}'@(a)
			}
			return '${n.key} ${param_type.source(a)}'@(a)
		}
		.enum_variant {
			value := n.decl_value()
			if value.kind() == .null {
				return n.key.clone(a)
			}
			return '${n.key} = ${value.source(a)}'@(a)
		}
		else {
			return ast.format_expr(input.code_ast, n.doc.types_reg, input.source, n.id, a)
		}
	}
	return ''
}

// decode returns `n` decoded into `defaults`. Fields missing in `n` keep their value in `defaults`.
// Structs, arrays, maps, enums, strings, numbers and `bool` can be decoded.
// Fields are skipped if they have `@[skip]`. Unknown fields, invalid code and values of a wrong type are errors.
// NOTE: strings, arrays and maps are allocated by the default context allocator
pub fn (n &Node) decode(defaults $T) !T {
	result := defaults
	n.decode_value(&result)!
	return result
}

fn (n &Node) decode_value(dst &$T) ! {
	kind := n.kind()
	if kind == .code {
		return n.error('expected a literal, not code')
	}
	if !kind.is_literal() {
		return n.error('expected a literal, not a declaration')
	}
	$if $typeof(T).kind == TypeInfoKind.string {
		if kind != .string {
			return n.error('expected a string')
		}
		*dst = n.string().clone()
	} $else $if $typeof(T).name == 'bool' {
		if kind != .bool {
			return n.error('expected `true` or `false`')
		}
		*dst = n.bool()
	} $else $if $typeof(T).name == 'f64' || $typeof(T).name == 'f32' {
		if kind != .float && kind != .integer {
			return n.error('expected a number')
		}
		*dst = T(n.f64())
	} $else $if $typeof(T).kind == TypeInfoKind.primitive {
		if kind != .integer {
			return n.error('expected an integer')
		}
		*dst = T(n.integer($typeof(T).size * 8, $typeof(T).is_signed)!)
	} $else $if $typeof(T).kind == TypeInfoKind.enum {
		if kind != .enum {
			return n.error('expected an enum value, `.name`')
		}
		name := n.enum_name()
		$for variant in $typeof(T).variants {
			if name == variant.name {
				*dst = T(variant.value)
				return
			}
		}
		return n.error('unknown enum value `.${name}`'@temp)
	} $else $if $typeof(T).kind == TypeInfoKind.array {
		if kind != .array {
			return n.error("expected an array, `['a', 'b']`")
		}
		// the array is new since `dst` can share its memory with another array
		items := T{}
		n.decode_items(&items)!
		*dst = items
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		if kind != .map {
			return n.error("expected a map, `#{'a': 1}`")
		}
		items := T{}
		n.decode_map(&items)!
		*dst = items
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
		if kind != .struct {
			return n.error('expected a `Name{...}`')
		}
		n.decode_struct(dst)!
	} $else {
		$error('query.decode: type `${$typeof(T).name}` is not supported')
	}
}

fn (n &Node) decode_items(dst &[]$E) ! {
	for item in n.items(context.temp_allocator) {
		decoded := E{}
		item.decode_value(&decoded)!
		dst << decoded
	}
}

fn (n &Node) decode_map(dst &#[$K]$V) ! {
	for value_node in n.fields(context.temp_allocator) {
		key := K{}
		value_node.key_node().decode_value(&key)!
		value := V{}
		value_node.decode_value(&value)!
		dst[key] = value
	}
}

fn (n &Node) decode_struct(dst &$T) ! {
	for field_node in n.fields(context.temp_allocator) {
		if n.is_root && field_node.kind() in [.struct_decl, .union_decl, .enum_decl, .alias_decl, .fn_decl] {
			// type declarations of a document are not values
			continue
		}
		is_field := false
		$for field in $typeof(T).fields {
			if !is_field && field_node.key == field.name && 'skip' !in field.attributes {
				is_field = true
				field_node.decode_value(&dst.$(field.name))!
			}
		}
		if !is_field {
			return field_node.error('unknown field `${field_node.key}`'@temp)
		}
	}
}

// integer returns the integer `n`, or an error if it does not fit in `bits` bits.
fn (n &Node) integer(bits int, is_signed bool) !i64 {
	value := n.i64()
	if !is_signed && value < 0 {
		return n.error('expected a positive integer')
	}
	if bits < 64 {
		max := if is_signed { (i64(1) << (bits - 1)) - 1 } else { (i64(1) << bits) - 1 }
		min := if is_signed { -(i64(1) << (bits - 1)) } else { i64(0) }
		if value < min || value > max {
			return n.error('integer `${value}` does not fit in ${bits} bits'@temp)
		}
	}
	return value
}

// error returns `msg` with the position of `n`.
fn (n &Node) error(msg string) IError {
	return IError{
		message: '${n.doc.pos_str(n.pos())}: ${msg}'@error
	}
}

fn (n &Node) expr() ast.Expr {
	return n.code_ast().expr(n.id)
}

// is_fn_decl returns `true` if `n` is `fn name() {...}` (not a fn value `x :: fn () {...}`).
fn (n &Node) is_fn_decl() bool {
	if n.id == 0 {
		return false
	}
	e := n.expr()
	return e.kind == .fn_expr && !n.code_ast().fn_data(e).is_anonymous
}

fn (n &Node) fn_data() &ast.FnExprData {
	return n.code_ast().fn_data(n.expr())
}

fn (n &Node) stmt() ast.Stmt {
	return n.code_ast().stmt(n.stmt_id)
}

fn (n &Node) member_node(index int, key string) Node {
	return Node{
		doc:     n.doc
		input:   n.input
		id:      n.id
		stmt_id: n.stmt_id
		member:  index
		key:     key
	}
}

fn (n &Node) code_ast() &ast.Ast {
	return n.doc.inputs[n.input].code_ast
}

fn (n &Node) with_id(id ast.ExprId) Node {
	return Node{
		doc:   n.doc
		input: n.input
		id:    id
	}
}

fn (n &Node) null() Node {
	return Node{
		doc: n.doc
	}
}
