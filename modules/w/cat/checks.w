// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w
$import w.ast
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

// FileImport represents an `$import` of a file
struct FileImport {
	path          string
	is_referenced bool
	pos           w.Pos
}

// check_unused_imports checks that all files reference the aliases of their `$import`s.
fn (c &Cat) check_unused_imports() {
	for file_import in c.file_imports {
		input :: c.facts.get_input(file_import.pos.input_id) or { continue }
		if input.type != .file || file_import.is_referenced {
			continue
		}
		c.error('unused import "${file_import.path}"'@error, file_import.pos.with_len(7))
	}
}

// check_unused_defines checks that all `-d` defines are read by an `@d.<name>` of the program or its modules.
fn (c &Cat) check_unused_defines() {
	for name, _ in c.build_env.defines {
		if name.starts_with(w.c_internal_define_prefix) || name == w.c_no_bounds_checking_define
			|| name in c.facts.recognized_defines {
			continue
		}
		c.error('unused compile-time define `-d ${name}`, the program has no `@d.${name}`'@error, w.Pos{})
	}
}

// check_foreign_flags checks that all `$library` libraries of `live` fns on the C target have a
// `$c <lib> { ... }` block with `$flag`s to link them.
fn (c &Cat) check_foreign_flags(live #[string]bool) {
	if c.build_env.backend != .c {
		return
	}
	with_block := #[string]bool{@allocator: c.allocator}
	for c_flag in c.facts.c_flags {
		with_block[c_flag.lib] = true
	}
	reported := #[string]bool{@allocator: c.allocator}
	for sym in c.checked_list {
		if sym.kind != .function || sym.key !in live {
			continue
		}
		decl_expr := sym.unit.code_ast.expr(sym.expr)
		if decl_expr.kind != .fn_expr {
			continue
		}
		fn_data :: sym.unit.code_ast.fn_data(decl_expr)
		lib :: fn_data.foreign_lib
		if lib == '' || lib in with_block || lib in reported {
			continue
		}
		lib_unit :: if lib in sym.unit.ffi_libs { sym.unit } else { c.builtin }
		if lib !in lib_unit.ffi_libs {
			continue
		}
		reported[lib] = true
		c.error_details('C target: `\$foreign` library `${lib}` is used but no C `\$flag` is set for it'@error, sym.pos.with_len(2), 'add a `\$c ${lib} { ... }` block, e.g. `\$c ${lib} { \$flag .ld -l<name> }` (link) or `\$c ${lib} { #include <...> }`'@(c.allocator))
	}
}

// SingleLetterType is a type declaration with a single letter name.
struct SingleLetterType {
	kind  string
	ident string
	pos   w.Pos
}

// ImportPos is where a module is first imported.
struct ImportPos {
	path         string // as written after `$import`
	pos          w.Pos
	is_file_path bool // `$import './dir'`, a project module that is checked completely
}

// check_top_level_decls checks top-level declarations of all units except the prelude.
fn (c &Cat) check_top_level_decls() {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('checks', sw.elapsed().nanoseconds())
		}
	}
	saved_ctx :: c.fn_ctx
	defer {
		c.fn_ctx = saved_ctx
	}
	for unit in c.units {
		a := unit.code_ast
		// method lookups start at the unit being checked
		c.fn_ctx = c.make_fn_ctx(unit, '', '', 0)
		start := if unit.is_program { c.builtin_stmt_count } else { 0 }
		for i := start; i < a.body.len; i++ {
			sid := a.body[i]
			st := a.stmt(sid)
			match st.kind {
				.struct_decl {
					struct_data := a.struct_decl_data(st)
					kind := if struct_data.is_union { 'union' } else { 'struct' }
					is_foreign := struct_data.attributes.has(w.c_attr_foreign)
					if !is_foreign && !struct_data.attributes.has(w.c_attr_typedef) {
						c.check_pascal_case(kind, struct_data.ident, st.pos.with_len(int(kind.len)))
					} else if struct_data.is_pub && !struct_data.attributes.has(w.c_attr_typedef) {
						c.error_details('`@[foreign]` ${kind} `${struct_data.ident}` can not be `pub`'@error, st.pos.with_len(int(kind.len)), 'Expose the C type through an alias instead, for example: `pub alias <Name> = ${struct_data.ident}`'@(c.allocator))
					}
					c.check_foreign_layout(unit, struct_data, is_foreign, st.pos.with_len(int(kind.len)))
					if struct_data.poly_params.len == 0 && !is_foreign {
						c.check_recursive_struct(unit, struct_data.ident, st.pos.with_len(int(kind.len)))
						c.check_poly_enum_defaults(unit, struct_data)
					}
				}
				.enum_decl {
					enum_data := a.enum_decl_data(st)
					if enum_data.attributes.has(w.c_attr_foreign) {
						if enum_data.is_pub {
							c.error_details('`@[foreign]` enum `${enum_data.ident}` can not be `pub`'@error, st.pos, 'Expose the C type through an alias instead, for example: `pub alias <Name> = ${enum_data.ident}`'@(c.allocator))
						}
					} else {
						c.check_pascal_case('enum', enum_data.ident, st.pos.with_len(4))
					}
				}
				.alias_decl {
					alias_data :: st.data.alias_decl
					c.check_pascal_case('alias', alias_data.ident, st.pos.with_len(5))
					rec := c.ts.get(alias_data.target_tid)
					if rec.refs == 0 && rec.kind == .alias_type {
						c.error_details('alias `${alias_data.ident}` is an alias for `${rec.data.al.ident}`. Aliases of aliases is not allowed'@error, st.pos.with_len(5), 'aliases are max one level in W. Use the aliased type `${rec.data.al.ident}` directly instead'@(c.allocator))
					}
					if rec.refs > 0 && (rec.kind == .array || rec.kind == .map_type) {
						target :: if rec.kind == .array { '[]Type' } else { '#[K]V' }
						c.error('alias `${alias_data.ident}` cannot be `&${target}`, alias `${target}` and take it by `&${alias_data.ident}`'@error, st.pos.with_len(5))
					}
				}
				.decl {
					decl := st.data.decl
					value_expr := a.expr(decl.value)
					if decl.foreign_lib != '' {
						c.check_foreign_lib(unit, decl.foreign_lib, decl.ident, st.pos)
					}
					if value_expr.kind == .fn_expr {
						fn_data := a.fn_data(value_expr)
						if fn_data.foreign_lib != '' && decl.foreign_lib == '' {
							c.check_foreign_lib(unit, fn_data.foreign_lib, fn_data.value, st.pos)
						}
						c.check_fn_signature(unit, st, fn_data)
						if !fn_data.is_method && fn_data.foreign_lib == '' && fn_data.value.len > 0 && fn_data.value[0] >= `A`
							&& fn_data.value[0] <= `Z` {
							c.error('function `${fn_data.value}` must use snake_case (e.g. `${snake_case(fn_data.value, c.allocator)}`)'@error, st.pos.with_len(2))
						}
					} else if decl.ident.len > 0 && decl.ident[0] >= `A` && decl.ident[0] <= `Z` && decl.foreign_lib == '' {
						c.error('declaration `${decl.ident}` must use snake_case (e.g. `${snake_case(decl.ident, c.allocator)}`)'@error, st.pos.with_len(int(decl.ident.len)))
					}
				}
				.error_stmt, .assert_stmt, .print_stmt, .block, .expr_stmt, .for_stmt, .break_stmt, .continue_stmt {}
				.return_stmt, .semicolon, .comptime_stmt, .c_block, .import_stmt, .context_push, .defer_stmt, .mark {}
			}
		}
		c.check_pub_aliases(unit, start)
	}
	if !c.has_errors {
		for single_letter in c.single_letter_types {
			c.error('${single_letter.kind} `${single_letter.ident}` must be at least two characters (single letters are not allowed)'@error, single_letter.pos)
		}
	}
}

// check_poly_enum_defaults checks that fields of struct `struct_data` with a polymorphic enum type have a
// default value.
fn (c &Cat) check_poly_enum_defaults(unit &Unit, struct_data &ast.StructDeclData) {
	for field in struct_data.struct_fields {
		if field.default_id != ast.c_nothing || field.tid <= 0 || c.type_kind(field.tid) != .enum_type
			|| c.type_ref_count(field.tid) > 0 {
			continue
		}
		enum_data :: c.ts.get(c.type_of_unaliased(field.tid)).data.en
		enum_unit :: c.unit_of_scope(enum_data.scope_id)
		if enum_data.ident !in enum_unit.syms {
			continue
		}
		sym := enum_unit.syms[enum_data.ident]
		enum_stmt := sym.unit.code_ast.stmt(sym.stmt)
		if enum_stmt.kind == .enum_decl && sym.unit.code_ast.enum_decl_data(enum_stmt).poly_params.len > 0 {
			c.error('cannot build a default value for the polymorphic enum instance `${enum_data.ident}`, give the field an explicit default value (`= .<variant>`)'@error, enum_stmt.pos)
		}
	}
}

// is_foreign_unsized returns `true` for a `@[foreign]` struct value type without `@[size]`.
fn (c &Cat) is_foreign_unsized(tid types.TypeId) bool {
	if tid <= 0 || c.type_ref_count(tid) > 0 {
		return false
	}
	rec := c.ts.get(c.type_of_unaliased(tid))
	return (rec.kind == .struct_type || rec.kind == .union_type) && rec.data.st.is_foreign && !c.has_struct_attr(tid, w.c_attr_size)
}

// foreign_size_error adds an error for `usage` of `@[foreign]` type `tid`, which needs its C size.
fn (c &Cat) foreign_size_error(usage string, tid types.TypeId, pos w.Pos) {
	type_name :: c.type_source_name(tid)
	c.error_details('${usage} needs the C size of `${type_name}`. `@[foreign]` has no `size` defined'@error, pos, 'declare with `@[foreign: <lib>; size: <bytes>]`, or use a reference `&${type_name}` instead'@(c.allocator))
}

// check_pascal_case checks that type name `ident` starts with an upper case letter and is not a single letter.
fn (c &Cat) check_pascal_case(kind string, ident string, pos w.Pos) {
	if ident.len == 1 {
		// an error only if the declarations have no other errors
		c.single_letter_types << SingleLetterType{
			kind:  kind
			ident: ident
			pos:   pos
		}
		return
	}
	if ident.len == 0 || (ident[0] >= `A` && ident[0] <= `Z`) {
		return
	}
	fixed :: ident.capitalize(c.allocator)
	c.error('${kind} `${ident}` must use PascalCase (e.g. `${fixed}`)'@error, pos)
}

// check_foreign_layout checks `@[size]` and `@[align]` attributes of struct or union `struct_data`.
fn (c &Cat) check_foreign_layout(unit &Unit, struct_data &ast.StructDeclData, is_foreign bool, pos w.Pos) {
	a := unit.code_ast
	size_attr :: struct_data.attributes.get(w.c_attr_size) or {
		if struct_data.attributes.has(w.c_attr_align) {
			c.error('`@[align]` needs `@[size]`, a C size can not be derived from alignment alone'@error, pos)
		}
		return
	}
	if !is_foreign {
		c.error('`@[size]` is only valid on a `@[foreign]` struct or union'@error, pos)
		return
	}
	size :: c.attr_int(a, size_attr.value)
	if size <= 0 {
		c.error('`@[size]` takes a positive integer byte count, e.g. `@[size: 24]`'@error, pos)
		return
	}
	if align_attr := struct_data.attributes.get(w.c_attr_align) {
		align :: c.attr_int(a, align_attr.value)
		if align <= 0 || align & (align - 1) != 0 {
			c.error('`@[align: ${c.expr_source_snippet_in(a, align_attr.value)}]` is not a power of two'@error, pos)
			return
		}
		if size % align != 0 {
			c.error('`@[size: ${size}]` is not a multiple of `@[align: ${align}]`'@error, pos)
			return
		}
	}
	if struct_data.ident !in unit.syms {
		return
	}
	sym :: unit.syms[struct_data.ident]
	if sym.tid > 0 {
		need :: c.type_fields_size(sym.tid)
		if need > size {
			c.error('the declared fields of `${struct_data.ident}` need ${need} bytes, more than the `@[size: ${size}]` of the C struct'@error, pos)
		}
	}
}

// type_fields_size returns the C size of the declared fields of struct `tid`.
fn (c &Cat) type_fields_size(tid types.TypeId) int {
	rec := c.ts.get(tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return 0
	}
	fields := rec.data.st.fields
	if fields.len == 0 {
		return 0
	}
	if rec.kind == .union_type {
		max_size := 0
		for field in fields {
			size :: c.type_layout_size(field.tid)
			if size > max_size {
				max_size = size
			}
		}
		return max_size
	}
	offsets :: c.layout.field_offsets(c.ts, fields, c.allocator)
	last :: fields.len - 1
	return offsets[last] + c.type_layout_size(fields[last].tid)
}

// attr_int returns the integer of attribute literal `value`, or 0 if it is no integer literal.
fn (c &Cat) attr_int(a &ast.Ast, value ast.ExprId) int {
	if value == ast.c_nothing {
		return 0
	}
	e := a.expr(value)
	if e.kind != .basic_lit || e.data.lit.lit_kind != .integer {
		return 0
	}
	return e.data.lit.value.int()
}

// expr_source_snippet_in returns the literal value of `id` in tree `a`, or `''` if it is no literal.
fn (c &Cat) expr_source_snippet_in(a &ast.Ast, id ast.ExprId) string {
	e :: a.expr(id)
	if e.kind == .basic_lit {
		return e.data.lit.value
	}
	return ''
}

// check_recursive_struct checks that struct `ident` does not contain itself by value.
fn (c &Cat) check_recursive_struct(unit &Unit, ident string, pos w.Pos) {
	if ident !in unit.syms {
		return
	}
	sym :: unit.syms[ident]
	if sym.tid == 0 || sym.tid in c.recursive_structs {
		return
	}
	path := []types.TypeId{@allocator: c.allocator}
	if c.has_field_by_value(sym.tid, sym.tid, &path) {
		for tid in path {
			c.recursive_structs[tid] = true
		}
		c.error_details('invalid recursive struct `${ident}`'@error, pos, 'Use `&${ident}` as an alternative'@(c.allocator))
	}
}

// has_field_by_value returns `true` if struct `tid` contains `target` by value. `path` gets the structs on the way.
fn (c &Cat) has_field_by_value(tid types.TypeId, target types.TypeId, path &[]types.TypeId) bool {
	rec := c.ts.get(tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return false
	}
	for path_tid in path {
		if path_tid == tid {
			return false
		}
	}
	path << tid
	for field in rec.data.st.fields {
		field_tid := field.tid
		field_rec := c.ts.get(field_tid)
		for field_rec.refs == 0 && field_rec.kind == .fixed_array {
			field_tid = field_rec.data.fa.value_type
			field_rec = c.ts.get(field_tid)
		}
		if field_rec.refs > 0 {
			continue
		}
		if field_tid == target || c.has_field_by_value(field_tid, target, path) {
			return true
		}
	}
	path.delete(path.len - 1)
	return false
}

// check_foreign_lib checks that `lib` of `$foreign <lib>` on declaration `ident` is declared via
// `$system_library` / `$library`.
fn (c &Cat) check_foreign_lib(unit &Unit, lib string, ident string, pos w.Pos) {
	if !c.is_values_declared || lib in unit.ffi_libs || lib in c.builtin.ffi_libs {
		return
	}
	if c.has_top(unit, lib) {
		c.error('`\$foreign ${lib}` for `${ident}`: `${lib}` is not a library declared via `\$system_library` / `\$library`'@error, pos)
	} else {
		c.error('`\$foreign ${lib}` for `${ident}`: library `${lib}` is not declared, declare it via `\$system_library` / `\$library`'@error, pos)
	}
}

// check_export_attr checks `@[export: 'name']` of fn `fn_data`.
fn (c &Cat) check_export_attr(unit &Unit, st ast.Stmt, fn_data &ast.FnExprData, export_attr ast.Attribute) {
	pos :: st.pos.with_len(2)
	export_name :: c.export_name(unit.code_ast, export_attr)
	if export_attr.ident == w.c_attr_jni_export {
		if export_name == '' || w.jni_export_name(export_name, context.temp_allocator) == '' {
			c.error('`@[jni_export]` needs a Java class and method, for example `@[jni_export: \'io.example.Foo.bar\']`'@error, pos)
		}
	} else if export_name == '' || !is_c_ident(export_name) {
		c.error('`@[export]` needs a valid C function name, for example `@[export: \'my_fn\']`'@error, pos)
	} else if fn_data.poly_params.len > 0 || c.has_poly_params(fn_data) {
		c.error_details('`$T` template `${fn_data.value}` can not be exported'@error, pos, 'export a fn calling it with concrete types instead')
	} else if fn_data.foreign_lib != '' {
		c.error('`$foreign` fn `${fn_data.value}` can not be exported'@error, pos)
	} else if fn_data.return_tid != 0 && c.is_option_or_result(fn_data.return_tid) {
		c.error('fn `${fn_data.value}` returns an option or a result and can not be exported'@error, pos)
	}
}

// export_name returns the C name of `@[export: 'name']` attribute `export_attr`, or `''`.
fn (c &Cat) export_name(a &ast.Ast, export_attr ast.Attribute) string {
	if export_attr.value == ast.c_nothing {
		return ''
	}
	e := a.expr(export_attr.value)
	if e.kind != .basic_lit || e.data.lit.lit_kind != .string {
		return ''
	}
	return e.data.lit.value
}

fn is_c_ident(name string) bool {
	for i in 0..name.len {
		ch := name[i]
		is_letter := (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || ch == `_`
		if !is_letter && !(i > 0 && ch >= `0` && ch <= `9`) {
			return false
		}
	}
	return name.len > 0
}

// check_fn_signature checks signature of a top-level fn or method.
fn (c &Cat) check_fn_signature(unit &Unit, st ast.Stmt, fn_data &ast.FnExprData) {
	if unit.is_program && !fn_data.is_method && fn_data.value == w.c_main_fn_ident {
		if fn_data.captures.len > 0 {
			c.main_error(.closure, st.pos.with_len(2))
		} else if fn_data.params.len > 0 {
			c.main_error(.params, st.pos.with_len(2))
		} else if fn_data.return_tid != 0 && c.is_option_or_result(fn_data.return_tid) {
			c.main_error(.option_or_result, st.pos.with_len(2))
		}
	}
	if !unit.is_program && !fn_data.is_method && fn_data.value == w.c_main_fn_ident && fn_data.foreign_lib == '' {
		c.error('module `${unit.key}` can not define a `main` function, only the program can'@error, st.pos.with_len(2))
	}
	if fn_data.is_method && fn_data.value == w.c_str_method && fn_data.poly_params.len == 0
		&& !c.has_poly_params(fn_data) {
		allocator_tid := c.allocator_type()
		if allocator_tid > 0
			&& (fn_data.params.len < 2 || c.type_of_unaliased(fn_data.params[fn_data.params.len - 1].tid) != c.type_of_unaliased(allocator_tid)) {
			c.error('`str` method must take a `${w.c_mem_allocator}` as its last argument'@error, st.pos.with_len(2))
		}
	}
	if fn_data.params.len > 254 {
		c.error_details('function `${fn_data.value}` declares ${fn_data.params.len} parameters. Maximum is 254'@error, st.pos.with_len(2), 'group related parameters into a struct and pass that instead'@(c.allocator))
	}
	if !fn_data.is_method && fn_data.value == 'error' && fn_data.foreign_lib == '' {
		c.error_details('shadowing of the builtin `error(...)` is not allowed'@error, st.pos.with_len(2), 'methods can be named `error`, functions should be renamed'@(c.allocator))
	}
	if !unit.is_program && fn_data.is_pub {
		for i := -1; i < int(fn_data.params.len); i++ {
			tid := if i < 0 { fn_data.return_tid } else { fn_data.params[i].tid }
			if hidden := c.type_private_name(unit, tid) {
				c.error('`pub` declaration `${fn_data.value}` exposes private type `${hidden}`. Mark `${hidden}` as `pub` too'@error, st.pos.with_len(2))
				break
			}
		}
	}
	if export_attr := fn_data.attributes.get(w.c_attr_export) {
		c.check_export_attr(unit, st, fn_data, export_attr)
	}
	if jni_attr := fn_data.attributes.get(w.c_attr_jni_export) {
		c.check_export_attr(unit, st, fn_data, jni_attr)
	}
	if fn_data.attributes.has(w.c_attr_no_macro) && fn_data.foreign_lib == '' {
		c.error('`@[no_macro]` is only for `\$foreign` functions'@error, st.pos.with_len(2))
	}
	if fn_data.attributes.has(w.c_attr_noreturn) && fn_data.return_tid != 0 && !c.is_void(fn_data.return_tid) {
		c.error('`@[noreturn]` functions cannot have a return type'@error, st.pos.with_len(2))
	}
	for i, param in fn_data.params {
		is_receiver := i == 0 && fn_data.is_method
		if is_receiver {
			continue
		}
		if fn_data.foreign_lib == '' && c.is_foreign_unsized(param.tid) {
			c.foreign_size_error('parameter `${param.ident}` of `${fn_data.value}`', param.tid, param.pos)
		}
		if c.unaliased_ref_count(param.tid) > 0 && c.has_struct_attr(param.tid, w.c_attr_params) {
			base := c.type_source_name(c.ts.with_refs(c.type_of_unaliased(param.tid), 0))
			c.error_details('`@[params]` struct `${base}` must not be passed by reference'@error, param.pos, 'use `${param.ident} ${base}` instead of `${param.ident} ${c.type_source_name(param.tid)}`'@(c.allocator))
		}
	}
	if !fn_data.is_method || fn_data.params.len == 0 || fn_data.poly_params.len > 0 || c.has_poly_params(fn_data) {
		return
	}
	recv :: fn_data.params[0]
	recv_tid := recv.tid
	recv_rec := c.ts.get(recv_tid)
	base := c.ts.with_refs(recv_tid, 0)
	base_rec :: c.ts.get(base)
	if base_rec.kind == .primitive {
		c.error_details('methods on primitive type `${c.type_source_name(base)}` are only allowed in the `builtin` module'@error, st.pos.with_len(2), 'A method on an `alias` is an alternative. For example: `alias MyInt = int; fn (n MyInt) x2() { ... }`')
		return
	}
	is_shadow :: fn_data.attributes.has(w.c_attr_shadow)
	if base_rec.kind == .alias_type {
		target := base_rec.data.al.value_type
		if c.has_declared_method(target, fn_data.value) {
			if !is_shadow {
				// the error is at the method declared last
				other := c.type_method_pos(target, fn_data.value)
				pos := if other.input_id == st.pos.input_id && other.index > st.pos.index { other } else { st.pos }
				details := if pos.index == st.pos.index {
					'mark the method `@[shadow]` if the shadowing is intended'
				} else {
					'mark the `${base_rec.data.al.ident}.${fn_data.value}` method `@[shadow]` if the shadowing is intended'@(c.allocator)
				}
				c.error_details('method `${fn_data.value}` on alias `${base_rec.data.al.ident}` shadows method `${c.type_source_name(c.ts.with_refs(target, 0))}.${fn_data.value}`. Shadowing is not allowed'@error, pos.with_len(2), details)
			}
		} else if is_shadow {
			c.error('`@[shadow]` method `${fn_data.value}` on alias `${base_rec.data.al.ident}` shadows no `${c.type_source_name(c.ts.with_refs(target, 0))}.${fn_data.value}` method'@error, st.pos.with_len(2))
		}
	} else if is_shadow {
		c.error('`@[shadow]` is only allowed on `alias` methods, `${c.type_source_name(base)}` is not an alias'@error, st.pos.with_len(2))
	}
	if base_rec.kind == .enum_type && recv_rec.refs > 0 {
		c.error_details('a method on `enum ${base_rec.data.en.ident}` can only be receiver by value'@error, recv.pos, 'use `${recv.ident} ${base_rec.data.en.ident}` instead of `${recv.ident} &${base_rec.data.en.ident}`'@(c.allocator))
	}
	if is_operator_ident(fn_data.value) {
		type_name :: c.type_source_name(base)
		if fn_data.params.len != 2 || fn_data.return_tid == 0 || !c.is_bool(fn_data.return_tid) {
			c.error('operator method `${fn_data.value}` must be declared as `fn (a &${type_name}) ${fn_data.value} (b &${type_name}) bool`'@error, st.pos.with_len(2))
		}
		return
	}
	if base_rec.kind == .struct_type || base_rec.kind == .union_type {
		for field in base_rec.data.st.fields {
			if field.ident == fn_data.value {
				c.error('method `${fn_data.value}` shadows the `${base_rec.data.st.ident}.${field.ident}` field, shadowing a field with a method is not allowed'@error, st.pos.with_len(2))
				return
			}
		}
	}
	if base_rec.kind == .array || base_rec.kind == .map_type {
		builtin := if base_rec.kind == .array { 'array' } else { 'map' }
		builtin_tid := c.type_of_builtin_struct(builtin)
		if builtin_tid == 0 {
			return
		}
		for field in c.ts.get(builtin_tid).data.st.fields {
			if field.ident == fn_data.value {
				c.error_details('method "${fn_data.value}" on `${c.type_source_name(base)}` shadowing of builtin field `${builtin}.${field.ident}` is not allowed'@error, st.pos.with_len(2), '`${builtin}.${field.ident}`'@(c.allocator))
				return
			}
		}
		if c.facts.intern('global.${builtin}.${fn_data.value}'@(c.facts.allocator)) in c.methods {
			use :: match fn_data.value {
				'__push' { ' is used internally for the `arr << val` operator' }
				'pop' { ' is used for resolving return types for the array element type' }
				'__set' { ' is used internally for `arr[i] = val`' }
				else { '' }
			}
			c.error_details('method "${fn_data.value}" on `${c.type_source_name(base)}` shadowing of builtin method `${builtin}.${fn_data.value}` is not allowed'@error, st.pos.with_len(2), if builtin == 'map' { '' } else { '`${builtin}.${fn_data.value}`${use}'@(c.allocator) })
		}
	}
}

// StructDecl is the declaration of a struct type.
struct StructDecl {
	unit       &Unit = nil
	attributes [4]ast.Attribute
}

// type_struct_decl returns the declaration of struct or union `tid`, or `none`.
fn (c &Cat) type_struct_decl(tid types.TypeId) ?StructDecl {
	rec := c.ts.get(c.ts.with_refs(c.type_of_unaliased(tid), 0))
	if rec.kind != .struct_type && rec.kind != .union_type {
		return none
	}
	unit :: c.unit_of_scope(rec.data.st.scope_id)
	if rec.data.st.ident !in unit.syms {
		return none
	}
	sym := unit.syms[rec.data.st.ident]
	st := sym.unit.code_ast.stmt(sym.stmt)
	if st.kind != .struct_decl {
		return none
	}
	return StructDecl{
		unit:       sym.unit
		attributes: sym.unit.code_ast.struct_decl_data(st).attributes
	}
}

// has_struct_attr returns `true` if the declaration of struct `tid` has attribute `ident`.
fn (c &Cat) has_struct_attr(tid types.TypeId, ident string) bool {
	base_tid := c.ts.with_refs(c.type_of_unaliased(tid), 0)
	rec := c.ts.get(base_tid)
	if rec.kind != .struct_type && rec.kind != .union_type {
		return false
	}
	unit :: c.unit_of_scope(rec.data.st.scope_id)
	if rec.data.st.ident !in unit.syms {
		return false
	}
	sym := unit.syms[rec.data.st.ident]
	st := sym.unit.code_ast.stmt(sym.stmt)
	if st.kind != .struct_decl {
		return false
	}
	return sym.unit.code_ast.struct_decl_data(st).attributes.has(ident)
}

// type_private_name returns the name of `tid` if it is a private type of `unit`, or `none`.
fn (c &Cat) type_private_name(unit &Unit, tid types.TypeId) ?string {
	if tid <= 0 {
		return none
	}
	rec :: c.ts.get(c.ts.with_refs(tid, 0))
	ident :: match rec.kind {
		.struct_type, .union_type { rec.data.st.ident }
		.enum_type { rec.data.en.ident }
		else { '' }
	}
	if ident == '' || ident !in unit.syms {
		return none
	}
	sym :: unit.syms[ident]
	if sym.kind != .type_decl || sym.is_pub || sym.tid != c.ts.with_refs(tid, 0) {
		return none
	}
	return ident
}

// has_declared_method returns `true` if method `name` is declared on `tid` itself.
fn (c &Cat) has_declared_method(tid types.TypeId, name string) bool {
	base := c.ts.with_refs(tid, 0)
	scope := c.type_scope(base)
	if scope != '' && c.method_key(scope, name) in c.methods {
		return true
	}
	return c.method_key('${w.c_global_ident}.${c.ts.ident(base)}'@(c.allocator), name) in c.methods
}

// type_method_pos returns the position of method `name` of `tid`, or an empty position.
fn (c &Cat) type_method_pos(tid types.TypeId, name string) w.Pos {
	base := c.ts.with_refs(tid, 0)
	scope := c.type_scope(base)
	key := c.method_key(scope, name)
	if scope != '' && key in c.methods {
		return c.methods[key].pos
	}
	return w.Pos{}
}

// type_of_builtin_struct returns the type of prelude struct `ident`, or 0 if there is none.
fn (c &Cat) type_of_builtin_struct(ident string) types.TypeId {
	if ident !in c.builtin.syms {
		return 0
	}
	return c.builtin.syms[ident].tid
}

// is_operator_ident returns `true` if `name` is an operator method name.
fn is_operator_ident(name string) bool {
	return name in w.c_op_method_idents || name in w.c_arith_op_method_idents
}

// check_pub_aliases checks that `unit` exposes all `@[foreign]` types by one `pub alias` at most.
fn (c &Cat) check_pub_aliases(unit &Unit, start int) {
	if unit.is_program {
		// the program exposes nothing
		return
	}
	a := unit.code_ast
	exposed := #[types.TypeId]string{@allocator: c.allocator}
	for i := start; i < a.body.len; i++ {
		st := a.stmt(a.body[i])
		if st.kind != .alias_decl {
			continue
		}
		alias_data :: st.data.alias_decl
		if !alias_data.is_pub {
			continue
		}
		rec := c.ts.get(alias_data.target_tid)
		if rec.refs > 0 || (rec.kind != .struct_type && rec.kind != .union_type) || !rec.data.st.is_foreign {
			continue
		}
		if alias_data.target_tid in exposed {
			prev :: exposed[alias_data.target_tid]
			c.error_details('`${rec.data.st.ident}` is already exposed by `alias ${prev}`'@error, st.pos.with_len(5), 'module is only allowed to expose type `pub alias` once. Use `${prev}`'@(c.allocator))
			continue
		}
		exposed[alias_data.target_tid] = alias_data.ident
	}
}

// snake_case returns `ident` (`DoStuff`) in snake case (`do_stuff`).
fn snake_case(ident string, allocator mem.Allocator) string {
	out := []u8{cap: int(ident.len) + 4, @allocator: allocator}
	for i := 0; i < int(ident.len); i++ {
		letter := ident[i]
		if letter >= `A` && letter <= `Z` {
			if i > 0 {
				out << `_`
			}
			out << u8(int(letter) + 32)
		} else {
			out << letter
		}
	}
	return out.bytestr(allocator)
}

// check_int_fits checks that integer literal `value`, negated if `negative`, fits `prim`.
fn (c &Cat) check_int_fits(value string, negative bool, prim types.Prim, pos w.Pos) {
	literal :: w.parse_integer_literal(value, c.allocator) or { return }
	if !prim.integer_fits(if negative { -literal.signed } else { literal.signed }, literal.magnitude, negative != literal.negative) {
		lit :: if negative { '-${value}'@(c.allocator) } else { value }
		if c.overflow_pos.line > 0 {
			c.error('constant `${lit}` overflows `${prim.name()}`'@error, c.overflow_pos)
		} else if c.array_literal_depth > 0 {
			c.error_details('constant `${lit}` overflows `${prim.name()}`'@error, pos, 'Use a value that fits `${prim.name()}`'@(c.allocator))
		} else {
			c.error('constant `${lit}` overflows `${prim.name()}`'@error, pos)
		}
	}
}

// check_compare checks that values of types `left_tid` and `right_tid` of comparison `e` compare.
fn (c &Cat) check_compare(e ast.Expr, left_tid types.TypeId, right_tid types.TypeId) {
	if left_tid <= 0 || right_tid <= 0 {
		return
	}
	if c.is_number(left_tid) && c.is_number(right_tid) {
		return
	}
	if c.ts.is_nil(left_tid) || c.ts.is_nil(right_tid) {
		other := c.type_of_unaliased(if c.ts.is_nil(left_tid) { right_tid } else { left_tid })
		if c.type_ref_count(other) > 0 || c.type_kind(other) == .fn_type || c.ts.is_nil(other) {
			return
		}
		c.compare_error(other, c.ts.tid_nil(), e)
		return
	}
	if c.is_bool(left_tid) && c.is_bool(right_tid) {
		return
	}
	if c.is_string(left_tid) && c.is_string(right_tid) {
		return
	}
	if c.type_ref_count(left_tid) > 0 && c.type_ref_count(right_tid) > 0
		&& (c.ts.is_voidptr(c.type_of_unaliased(left_tid)) || c.ts.is_voidptr(c.type_of_unaliased(right_tid))) {
		return
	}
	if !c.is_same_type(c.type_of_unaliased(left_tid), c.type_of_unaliased(right_tid))
		&& !c.is_same_type(left_tid, right_tid) {
		c.compare_error(left_tid, right_tid, e)
	}
}

// compare_error adds an error for operand types `left_tid` and `right_tid` of comparison `e` that differ.
fn (c &Cat) compare_error(left_tid types.TypeId, right_tid types.TypeId, e ast.Expr) {
	left_name :: c.type_source_name(left_tid)
	right_name :: c.type_source_name(right_tid)
	if left_name == right_name && c.has_same_fields(left_tid, right_tid) {
		left_full_name :: c.ts.fqi(c.ts.with_refs(left_tid, 0)) or { left_name }
		right_full_name :: c.ts.fqi(c.ts.with_refs(right_tid, 0)) or { right_name }
		c.error('cannot bind type parameter `\$T` of "eq": argument 2 is `${right_full_name}` but another argument is already using `\$T` as `${left_full_name}`'@error, e.pos)
		return
	}
	details := if left_name == right_name {
		'both operands are named `${left_name}` but are not the same type, they are declared in different modules'@(c.allocator)
	} else {
		'both operands of `${e.data.infix.operator.lexeme}` must be of the same type'@(c.allocator)
	}
	c.error_details('`${left_name}` does not compare to `${right_name}`'@error, e.pos, details)
}

// check_assign_target checks that `id` can be assigned to and is not a constant.
fn (c &Cat) check_assign_target(id ast.ExprId, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	match e.kind {
		.ident {
			local_index := c.find_local(e.data.ident.value)
			if local_index >= 0 {
				if c.fn_ctx.locals[local_index].is_const {
					c.error('cannot assign to constant `${e.data.ident.value}` (declared with `::`)'@error, pos)
				} else if c.read_only_param_of(id) != '' {
					c.error('cannot assign to read-only parameter `${e.data.ident.value}`, take it by `&`'@error, pos)
				}
				return
			}
			if sym := c.lookup_top(c.unit_of_scope(e.data.ident.scope_id), e.data.ident.value) {
				if (sym.is_const && !c.is_foreign_var(sym)) || sym.kind != .variable {
					c.error('cannot assign to constant `${e.data.ident.value}` (declared with `::`)'@error, pos)
				}
			}
		}
		.member, .index {
			c.check_modify(id, pos)
		}
		.prefix {
			prefix_data :: e.data.prefix
			right_expr := a.expr(prefix_data.right)
			if prefix_data.operator.kind == .star && right_expr.kind == .ident {
				local_index :: c.find_local(right_expr.data.ident.value)
				if local_index >= 0 && c.fn_ctx.locals[local_index].is_const {
					c.error('cannot write through `*${right_expr.data.ident.value}`: `${right_expr.data.ident.value}` is a constant pointer (declared with `::`)'@error, pos)
				}
			}
		}
		.group {
			c.check_assign_target(e.data.group.left, pos)
		}
		.context_expr {}
		else {
			c.error('left side of `=` can not be assigned to'@error, pos)
		}
	}
}

// check_modify checks that value `id` is not part of a `::` constant, a `$for` item or a variadic parameter.
fn (c &Cat) check_modify(id ast.ExprId, pos w.Pos) {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(id)
	if e.kind == .member && e.data.ident.value == 'attributes' {
		left_expr :: a.expr(e.data.ident.left)
		if left_expr.kind == .ident && c.comptime_for_items.len > 0 {
			if _ := c.comptime_for_item(left_expr.data.ident.value) {
				c.error('cannot modify `attributes` in `\$for`, it is read-only'@error, pos)
				return
			}
		}
	}
	if e.kind == .index {
		base_expr :: a.expr(e.data.index.left)
		if base_expr.kind == .ident {
			local_index :: c.find_local(base_expr.data.ident.value)
			if local_index >= 0 && c.fn_ctx.locals[local_index].is_variadic {
				c.error('cannot assign to an element of variadic parameter `${base_expr.data.ident.value}`, variadics are immutable'@error, pos)
				return
			}
		}
	}
	name :: c.const_ident_of(id)
	if name != '' {
		c.error('cannot modify constant `${name}` (declared with `::`)'@error, pos)
		return
	}
	param :: c.read_only_param_of(id)
	if param != '' {
		c.error('cannot modify an array or map of read-only parameter `${param}`, take it by `&`'@error, pos)
	}
}

// read_only_param_of returns the by-value parameter that `id` changes an array or map of, or ''.
fn (c &Cat) read_only_param_of(id ast.ExprId) string {
	a := c.fn_ctx.unit.code_ast
	reaches_array_or_map := c.is_array_or_map_value(c.type_of(id))
	base := id
	for {
		e :: a.expr(base)
		match e.kind {
			.ident {
				break
			}
			.member {
				base = e.data.ident.left
			}
			.index {
				base = e.data.index.left
				reaches_array_or_map = reaches_array_or_map || c.is_array_or_map_value(c.type_of(base))
			}
			.group {
				base = e.data.group.left
			}
			else {
				return ''
			}
		}

		// a write through a reference changes what it points to, not a copy
		if c.type_ref_count(c.type_of_unaliased(c.type_of(base))) > 0 {
			return ''
		}
	}
	if !reaches_array_or_map {
		return ''
	}
	local_index :: c.find_local(a.expr(base).data.ident.value)
	if local_index < 0 {
		return ''
	}
	local :: c.fn_ctx.locals[local_index]
	// a variadic array and a `@[params]` struct are built by the call, the fn owns them
	if (local.kind != .parameter && local.kind != .receiver) || local.is_variadic
		|| c.has_struct_attr(local.tid, w.c_attr_params) {
		return ''
	}
	return local.ident
}

// is_array_or_map_value returns `true` if `tid` is a `[]T` or `#[K]V` value, not a reference.
fn (c &Cat) is_array_or_map_value(tid types.TypeId) bool {
	if tid <= 0 {
		return false
	}
	unaliased :: c.type_of_unaliased(tid)
	if c.type_ref_count(unaliased) > 0 {
		return false
	}
	kind :: c.ts.kind_of(unaliased)
	return kind == .array || kind == .map_type
}

// check_exhaustive checks that `match` `id` without `else` has arms for all variants of enum `enum_tid`.
fn (c &Cat) check_exhaustive(id ast.ExprId, enum_tid types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	if_data :: a.expr(id).data.if
	matched := #[string]bool{@allocator: c.allocator}
	c.collect_arms(if_data.cond, &matched)
	for else_if in if_data.elseif {
		c.collect_arms(else_if.cond, &matched)
	}
	missing := ''
	for field in c.ts.get(enum_tid).data.en.enum_fields {
		if field.ident !in matched {
			missing = if missing == '' { '`.${field.ident}`'@(c.allocator) } else { '${missing}, `.${field.ident}`'@(c.allocator) }
		}
	}
	matched.free()
	if missing != '' {
		c.error('`match` statement must be exhaustive; missing variants: ${missing}'@error, a.expr(id).pos)
	}
}

// check_fixed_index checks that constant index `idx` is in bounds of fixed array type `array_tid`.
fn (c &Cat) check_fixed_index(idx ast.ExprId, array_tid types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	e := a.expr(idx)
	if e.kind != .basic_lit || e.data.lit.lit_kind != .integer {
		return
	}
	array_len :: c.ts.get(array_tid).data.fa.len
	index :: e.data.lit.value.i64()
	if index < 0 || index >= array_len {
		c.error('fixed-size array index ${index} out of bounds for `${c.type_source_name(array_tid)}`'@error, e.pos)
	}
}

// check_unnecessary_cast checks that array element `id` is no `T(<literal>)` cast to its element type `T`.
fn (c &Cat) check_unnecessary_cast(id ast.ExprId, elem_tid types.TypeId) {
	a := c.fn_ctx.unit.code_ast
	e :: a.expr(id)
	if e.kind != .cast_expr || e.data.group.tid != elem_tid || c.ts.kind_of(elem_tid) != .primitive
		|| a.expr_kind(e.data.group.left) != .basic_lit || a.expr(e.data.group.left).data.lit.lit_kind != .integer {
		return
	}
	type_name :: c.type_source_name(elem_tid)
	c.error('unnecessary `${type_name}` cast. Use W\'s formatter `fmt` to remove it'@error, w.Pos{
		...e.pos
		index: e.pos.index - int(type_name.len)
		col:   e.pos.col - int(type_name.len)
		len:   int(type_name.len)
	})
}

// check_local_name checks that local `ident` does not redeclare or shadow another declaration.
fn (c &Cat) check_local_name(ident string, scope_id string, pos w.Pos, kind LocalKind) {
	for i := int(c.fn_ctx.locals.len) - 1; i >= 0; i-- {
		local :: c.fn_ctx.locals[i]
		if local.ident == ident {
			if local.decl_scope_id == scope_id {
				c.error('redeclaration of `${ident}` (declared in `${c.pos_str(local.pos)}`) is not allowed'@error, pos)
			} else {
				c.error('shadowing of existing identifier `${ident}` (declared in `${c.pos_str(local.pos)}`) is not allowed'@error, pos)
			}
			return
		}
	}
	defer {
		if kind == .variable && ident.len > 1 && ident[0] >= `A` && ident[0] <= `Z` {
			c.error('declaration `${ident}` must use snake_case (e.g. `${snake_case(ident, c.allocator)}`)'@error, pos.with_len(int(ident.len)))
		}
	}
	usage :: match kind {
		.parameter { 'parameter' }
		.receiver { 'receiver' }
		else { 'variable' }
	}
	unit :: c.fn_ctx.unit
	if unit.is_program && pos.input_id in c.input_imports && ident in c.input_imports[pos.input_id] {
		c.error_details('shadowing of imported module `${ident}` is not allowed'@error, pos, 'a ${usage} and an imported module can not share the same name `${ident}`, rename the ${usage}'@(c.allocator))
		return
	}
	if kind == .receiver && !unit.is_program && ident == unit.key {
		c.error_details('shadowing of module `${ident}` is not allowed'@error, pos, 'a ${usage} and the module it is declared in can not share the same name `${ident}`, rename the ${usage}'@(c.allocator))
		return
	}
	if kind != .variable || ident !in unit.syms || c.fn_ctx.fn_name == '' {
		// statements of a global initializer are no fn body
		return
	}
	input :: c.facts.get_input(pos.input_id) or { w.Input{} }
	if input.type != .file {
		// generated code
		return
	}
	sym := unit.syms[ident]
	match sym.kind {
		.function { c.error('shadowing of existing type `${ident}` (declared in `${c.pos_str(sym.pos)}`) is not allowed'@error, pos) }
		.variable {
			if sym.pos.input_id == pos.input_id && sym.pos.index > pos.index {
				return
			}
			c.error('shadowing of existing identifier `${ident}` (declared in `${c.pos_str(sym.pos)}`) is not allowed'@error, pos)
		}
		.type_decl { c.error('shadowing of existing type `${ident}` is not allowed'@error, pos) }
	}
}

// check_return_end checks that fn `name` returning `return_tid` evntually does / ends in a `return`.
fn (c &Cat) check_return_end(name string, body ast.StmtId, return_tid types.TypeId, pos w.Pos) {
	if c.is_guaranteed_to_return(body) {
		return
	}
	c.error('missing `return` at the end of `${name}`, the function returns `${c.type_source_name(return_tid)}`'@error, pos)
}

fn (c &Cat) is_guaranteed_to_return(sid ast.StmtId) bool {
	if sid == ast.c_nothing {
		return false
	}
	a := c.fn_ctx.unit.code_ast
	st :: a.stmt(sid)
	match st.kind {
		.return_stmt, .comptime_stmt {
			return true
		}
		.block {
			for child in st.data.block.body {
				if c.is_guaranteed_to_return(child) {
					return true
				}
			}
		}
		.for_stmt {
			// TODO: `for {}` technically never ends without a `break` - not checked here
			cond := st.data.for.cond
			return st.data.for.init == ast.c_nothing && (cond == ast.c_nothing || (a.expr(cond).kind == .basic_lit && a.expr(cond).data.lit.value == 'true'))
		}
		.expr_stmt {
			id := st.data.es.expr
			if a.expr_kind(id) == .call {
				return c.is_noreturn_call(id)
			}
			if a.expr_kind(id) == .if_expr {
				if_data := a.expr(id).data.if
				if if_data.else_id == ast.c_nothing && if_data.match_expr == ast.c_nothing {
					return false
				}
				if !c.is_guaranteed_to_return(if_data.body) {
					return false
				}
				for else_if in if_data.elseif {
					if !c.is_guaranteed_to_return(else_if.body) {
						return false
					}
				}
				return if_data.else_id == ast.c_nothing || c.is_guaranteed_to_return(if_data.else_id)
			}
		}
		else {}
	}
	return false
}

// check_noreturn_end checks that `@[noreturn]` fn `body` ends with a call of another `@[noreturn]` fn or `for {}`.
fn (c &Cat) check_noreturn_end(body ast.StmtId) {
	a := c.fn_ctx.unit.code_ast
	stmts :: a.stmt(body).data.block.body
	if stmts.len == 0 {
		return
	}
	last := a.stmt(stmts[stmts.len - 1])
	if last.kind == .for_stmt && last.data.for.init == ast.c_nothing {
		cond := last.data.for.cond
		if cond == ast.c_nothing || (a.expr(cond).kind == .basic_lit && a.expr(cond).data.lit.value == 'true') {
			return
		}
	}
	if last.kind == .expr_stmt {
		e :: a.expr(last.data.es.expr)
		if e.kind == .call {
			fn_tid := c.type_of_unaliased(c.type_of(e.data.call.left))
			if fn_tid > 0 && c.ts.kind_of(fn_tid) == .fn_type && c.ts.get(fn_tid).data.fnt.is_noreturn {
				return
			}
		}
	}
	c.error('`@[noreturn]` functions must end with a call of another `@[noreturn]` function or with an empty `for {}` loop'@error, last.pos)
}

// unhandled_option_error adds an error for a call of option or result type `tid` without `or {}` or `!`.
fn (c &Cat) unhandled_option_error(tid types.TypeId, pos w.Pos) {
	if c.ts.kind_of(tid) == .result {
		c.error_details('the result (`!`) returned by this call must be handled'@error, pos, 'handle it with `or { }` or propagate it with `!`')
	} else {
		c.error_details('the option (`?`) returned by this call must be handled'@error, pos, 'handle it with `or { }`, unwrap it with `if x := <call> { }`, or propagate it with `!`')
	}
}

// check_foreign_getter checks that a `$foreign <lib> fn '<getter>'` variable is of a primitive value type.
fn (c &Cat) check_foreign_getter(decl ast.DeclData, tid types.TypeId, pos w.Pos) {
	symbol :: if decl.foreign_symbol != '' { decl.foreign_symbol } else { decl.ident }
	if c.type_ref_count(tid) > 0 {
		c.error('(${@code.file}:${@code.line}) `\$foreign ${decl.foreign_lib} fn \'${symbol}\'` for "${decl.ident}": getter vars must be a non-reference primitive type, got "${c.type_source_name(tid)}"'@error, pos)
	} else if c.type_prim(tid) == .unknown {
		c.error('(${@code.file}:${@code.line}) `\$foreign ${decl.foreign_lib} fn \'${symbol}\'` for "${decl.ident}": getter vars must be a primitive type (int, u32, f64, ...), got "${c.type_source_name(tid)}"'@error, pos)
	}
}
