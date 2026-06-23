// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

// Generation of magic `str()` methods
import w
import w.ast
import w.token
import w.types
import w.facts as _ { ScopeKey }
import strings

const c_ptr_str_prefix = '__wstr_ptr_'

const c_ptr_str_fn = 'ptr_str'

const c_gen_recv = 'it'

const c_allocator_ident = 'Allocator'

const c_mem_allocator = 'mem.Allocator'

const c_mem_module = 'mem'

const c_allocator_field = 'allocator'

// TODO: really? Another separate list... *sigh*
const c_str_elem_primitives = ['int', 'i8', 'i16', 'i32', 'i64', 'isize', 'u8', 'u16', 'u32', 'u64',
	'usize', 'char', 'bool', 'f32', 'f64']!

fn (mut c Cat) rewrite_print_calls(mut code_ast ast.AST) {
	original_len := code_ast.exprs.len
	for i in 0 .. original_len {
		expr := code_ast.expr(ast.ExprId(i))
		if expr !is ast.CallExpr {
			continue
		}
		call := expr as ast.CallExpr
		if call.args.len != 1 {
			continue
		}
		callee := code_ast.expr(call.callee)
		if callee !is ast.IdentExpr {
			continue
		}
		ident_callee := callee as ast.IdentExpr
		if ident_callee.value !in w.print_identifiers {
			continue
		}
		arg_id := call.args[0]
		arg_expr := code_ast.expr(arg_id)

		arg_scope := c.expr_scope_id(code_ast, arg_id) or { call.scope_id }
		key := ScopeKey.from_id(arg_scope)
		mut new_arg := ast.ExprId(ast.c_nothing)
		if arg_type := c.infer_type_from_expr(code_ast, key, arg_expr) {
			resolved := c.facts.resolve_type(arg_type, key, alias: true)
			base := resolved.with_refs(0)
			if !resolved.is_ref() && resolved.unwrap_alias() is types.String {
				continue // already a string
			}
			is_char := if base is types.Primitive { base.type == .char } else { false }
			is_rune := if base is types.Primitive { base.type == .untyped_rune } else { false }
			if !resolved.is_ref() && (base is types.Rune || is_char || is_rune) {
				// `__rune_str` takes a `u32` as first argument cast argument as `u32` value (not a `rune`/`char`)
				u32_arg := ast_cast(mut code_ast, types.Type(types.primitive(.u32)), arg_id,
					call.pos)
				new_arg = code_ast.make_expr(ast.CallExpr{
					pos:      call.pos
					callee:   code_ast.make_expr(ast.IdentExpr{
						value:    w.c_rune_str_fn
						scope_id: arg_scope
					})
					args:     [u32_arg, c.ctx_allocator_expr(mut code_ast, arg_scope, call.pos)]
					scope_id: arg_scope
				})
			} else if resolved.is_ref() && base is types.Struct {
				new_arg = code_ast.make_expr(ast.CallExpr{
					pos:      call.pos
					callee:   code_ast.make_expr(ast.IdentExpr{
						value:    '${c_ptr_str_prefix}${base.ident}'
						scope_id: arg_scope
					})
					args:     [arg_id, c.ctx_allocator_expr(mut code_ast, arg_scope, call.pos)]
					scope_id: arg_scope
				})
			} else if base is types.Struct {
				member := code_ast.make_expr(ast.MemberExpr{
					pos:      call.pos
					left:     arg_id
					ident:    w.c_str_method
					scope_id: arg_scope
				})
				new_arg = code_ast.make_expr(ast.CallExpr{
					pos:      call.pos
					callee:   member
					args:     [arg_id, c.ctx_allocator_expr(mut code_ast, arg_scope, call.pos)]
					scope_id: arg_scope
				})
			} else if (resolved.is_ref() || arg_type.is_ref()) && pointee_has_str(base) {
				member := code_ast.make_expr(ast.MemberExpr{
					pos:      call.pos
					left:     arg_id
					ident:    w.c_str_method
					scope_id: arg_scope
				})
				new_arg = code_ast.make_expr(ast.CallExpr{
					pos:      call.pos
					callee:   member
					args:     [arg_id, c.ctx_allocator_expr(mut code_ast, arg_scope, call.pos)]
					scope_id: arg_scope
				})
			} else if resolved.is_ref() || arg_type.is_ref() {
				cast := ast_cast(mut code_ast, types.c_type_void.with_refs(1), arg_id,
					call.pos)
				new_arg = code_ast.make_expr(ast.CallExpr{
					pos:      call.pos
					callee:   code_ast.make_expr(ast.IdentExpr{
						value:    c_ptr_str_fn
						scope_id: arg_scope
					})
					args:     [cast, c.ctx_allocator_expr(mut code_ast, arg_scope, call.pos)]
					scope_id: arg_scope
				})
			}
		}

		// TODO: 'mon' + 'key' will/should be invalid W ASAP
		uses_context := new_arg != ast.ExprId(ast.c_nothing)
		if new_arg == ast.ExprId(ast.c_nothing) {
			empty := code_ast.make_expr(ast.BasicLitExpr{
				pos:   call.pos
				kind:  .string
				value: ''
			})
			new_arg = code_ast.make_expr(ast.InfixExpr{
				pos:      call.pos
				left:     empty
				operator: token.make(.plus, '+', call.pos)
				right:    arg_id
			})
		}
		code_ast.set_expr(ast.ExprId(i), ast.CallExpr{
			...call
			args: [new_arg]
		})
		if uses_context {
			c.facts.code.has_context = true
		}
	}
}

fn is_runtime_only_stmt(code_ast &ast.AST, sid ast.StmtId) bool {
	s := code_ast.stmt(sid)
	if s is ast.AssertStmt {
		return true
	}
	if s is ast.ExprStmt {
		e := code_ast.expr(s.expr)
		if e is ast.CallExpr {
			callee := code_ast.expr(e.callee)
			if callee is ast.IdentExpr {
				return callee.value in w.print_identifiers
			}
		}
	}
	return false
}

fn (mut c Cat) check_custom_str_methods(mut code_ast ast.AST) {
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt !is ast.DeclStmt {
			continue
		}
		decl := stmt as ast.DeclStmt
		value := code_ast.expr(decl.value)
		if value !is ast.FnExpr {
			continue
		}
		fe := value as ast.FnExpr
		if !fe.is_method || fe.ident != w.c_str_method {
			continue
		}
		// params[0] is the receiver and the last param must be a `mem.Allocator`.
		ok := fe.params.len >= 2 && fe.params[fe.params.len - 1].type.unwrap_alias().ident(
			ptr: false
		) == c_allocator_ident
		if !ok {
			code_ast.error('(${@FILE_LINE}) `str` method must take a `${c_mem_allocator}` as its last argument',
				pos: fe.pos
			)
			continue
		}

		if fe.params.len > 0 {
			c.user_str_idents[fe.params[0].type.ident(ptr: false)] = true
		}
	}
}

fn pointee_has_str(base types.Type) bool {
	if base is types.Void {
		return true
	}
	if base is types.Primitive {
		return base.type in [.u8, .char]
	}
	return false
}

// TODO: this is bad performance - and should be picked up by some other "thing" that iterates all exprs *anyway*
// what about even as early as the parser??

// needs_str_methods returns `true` when the program references a `str()` method.
fn needs_str_methods(code_ast &ast.AST) bool {
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.expr(ast.ExprId(i))
		if e is ast.CallExpr {
			callee := code_ast.expr(e.callee)
			if callee is ast.IdentExpr && callee.value in w.print_identifiers {
				return true
			}
			if callee is ast.MemberExpr && callee.ident == w.c_str_method {
				return true
			}
		}
	}
	return false
}

// TODO: move to ast_build
// ctx_allocator_expr builds `context.allocator`.
fn (mut c Cat) ctx_allocator_expr(mut code_ast ast.AST, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     code_ast.make_expr(ast.ContextExpr{})
		ident:    c_allocator_field
		scope_id: scope_id
	})
}

fn (mut c Cat) has_user_str(receiver_ident string, scope_key ScopeKey) bool {
	if receiver_ident in c.user_str_idents {
		return true
	}
	for sid in ['${scope_key.id()}.${receiver_ident}', '${w.c_global_ident}.${receiver_ident}'] {
		if scope := c.facts.find_scope(ScopeKey.from_id(sid)) {
			if scope.find(w.c_str_method) != none {
				return true
			}
		}
	}
	return false
}

fn (mut c Cat) generate_str_methods(mut code_ast ast.AST) ! {
	if code_ast.type == .module {
		return
	}
	c.check_custom_str_methods(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	if c_mem_module !in c.facts.modules {
		return
	}

	// Only generate when a `str()` is actually needed: a `print*` call or an explicit `.str()` call.
	if !needs_str_methods(code_ast) {
		return
	}
	scope_key := ScopeKey.from_id(code_ast.scope_id)
	mut sb := strings.new_builder(1024)

	if !c.has_user_str(w.c_builtin_string_ident, scope_key) {
		sb.writeln('fn (${c_gen_recv} string) ${w.c_str_method}(a ${c_mem_allocator}) string { return ${c_gen_recv} }')
	}

	for prim in c_str_elem_primitives {
		c.gen_value_array_str(mut sb, prim, scope_key)
	}

	c.gen_decls_str(mut sb, code_ast.body, code_ast, scope_key)

	source := sb.str()
	if source.trim_space() != '' {
		ids := c.lex_parse_and_merge(mut code_ast, w.Input{
			source: source
			type:   .code
		},
			reset_key:  ScopeKey.from_id(code_ast.scope_id)
			label:      '<auto-generated magic str methods>'
			copy_facts: true
		)!

		mut new_body := ids.clone()
		new_body << code_ast.body
		code_ast.body = new_body
	}

	// `str()` for imported structs/enums in their own scope
	mod_aliases := c.facts.modules.keys()
	for mod_alias in mod_aliases {
		if mod_alias == w.c_builtin_ident {
			continue
		}
		module_ := c.facts.modules[mod_alias] or { continue }
		c.generate_module_str_methods(mut code_ast, mod_alias, module_)!
	}
}

// generate_module_str_methods generates `str()` methods for `module_`'s structs/enums under `global.<mod>.<Type>.str`.
fn (mut c Cat) generate_module_str_methods(mut code_ast ast.AST, mod_alias string, module_ ast.AST) ! {
	mod_scope_key := ScopeKey.from_id('${w.c_global_ident}.${mod_alias}')
	mut sb := strings.new_builder(256)
	c.gen_decls_str(mut sb, module_.body, &module_, mod_scope_key)

	source := sb.str()
	if source.trim_space() == '' {
		return
	}
	ids := c.lex_parse_and_merge(mut code_ast, w.Input{
		source: source
		type:   .code
	},
		reset_key:  mod_scope_key
		label:      '<auto-generated magic str methods for module ${mod_alias}>'
		copy_facts: true
	)!

	mut new_body := ids.clone()
	new_body << code_ast.body
	code_ast.body = new_body
}

// gen_decls_str writes `str()` methods for every non-builtin struct/enum declared in `body`.
fn (mut c Cat) gen_decls_str(mut sb strings.Builder, body []ast.StmtId, decl_ast &ast.AST, scope_key ScopeKey) {
	for sid in body {
		stmt := decl_ast.stmt(sid)
		match stmt {
			ast.UnionOrStructDeclStmt {
				if !stmt.is_union && !w.is_builtin_type_ident(stmt.ident) {
					c.gen_struct_str(mut sb, stmt.ident, stmt.fields, scope_key)
					c.gen_value_array_str(mut sb, stmt.ident, scope_key)

					if !stmt.attributes.has(w.c_attr_params) {
						c.gen_ptr_struct_str(mut sb, stmt.ident, stmt.fields, scope_key)
						c.gen_ptr_array_str(mut sb, stmt.ident, stmt.fields, scope_key)
					}
				}
			}
			ast.EnumDeclStmt {
				c.gen_enum_str(mut sb, stmt, scope_key)
			}
			else {}
		}
	}
}

fn (mut c Cat) struct_body_expr(recv string, ident string, fields []ast.StructField, amp string, scope_key ScopeKey) string {
	mut s := "'${amp}${ident} {"
	for f in fields {
		resolved0 := c.facts.resolve_type(f.type, scope_key).unwrap_alias()

		resolved := if resolved0 is types.Deferred {
			type_opt, _ := c.facts.find_type(resolved0.ident, ScopeKey.from_id(resolved0.scope_id))
			if rt := type_opt {
				c.facts.resolve_type(rt, scope_key).unwrap_alias()
			} else {
				types.Type(resolved0)
			}
		} else {
			resolved0
		}
		// TODO: fix this mess...
		field := if resolved is types.String {
			'\'\\\'\' + ${recv}.${f.ident} + \'\\\'\''
		} else if resolved is types.FnType {
			"'<fn>'"
		} else if f.type.is_ref() || resolved is types.Void {
			"'<ptr>'"
		} else {
			'${recv}.${f.ident}'
		}
		s += '\\n  ${f.ident}: ' + "' + ${field} + '"
	}
	s += "\\n}'"
	return s
}

fn (mut c Cat) gen_struct_str(mut sb strings.Builder, ident string, fields []ast.StructField, scope_key ScopeKey) {
	if c.has_user_str(ident, scope_key) {
		return
	}
	sb.write_string('fn (${c_gen_recv} ${ident}) ${w.c_str_method}(a ${c_mem_allocator}) string {\n  return ')
	sb.write_string(c.struct_body_expr(c_gen_recv, ident, fields, '', scope_key))
	sb.write_string('\n}\n')
}

fn (mut c Cat) gen_ptr_struct_str(mut sb strings.Builder, ident string, fields []ast.StructField, scope_key ScopeKey) {
	sb.write_string('fn ${c_ptr_str_prefix}${ident}(${c_gen_recv} &${ident}, a ${c_mem_allocator}) string {\n  return ')
	sb.write_string(c.struct_body_expr(c_gen_recv, ident, fields, '&', scope_key))
	sb.write_string('\n}\n')
}

fn (mut c Cat) gen_value_array_str(mut sb strings.Builder, elem_ident string, scope_key ScopeKey) {
	if c.has_user_str('[]${elem_ident}', scope_key) {
		return
	}
	elem_repr := if elem_ident == w.c_builtin_string_ident {
		'\'\\\'\' + ${c_gen_recv}[i] + \'\\\'\''
	} else {
		'${c_gen_recv}[i].${w.c_str_method}(context.allocator)'
	}
	c.write_array_str(mut sb, '[]${elem_ident}', elem_repr)
}

fn (mut c Cat) gen_ptr_array_str(mut sb strings.Builder, ident string, fields []ast.StructField, scope_key ScopeKey) {
	if c.has_user_str('[]&${ident}', scope_key) {
		return
	}
	c.write_array_str(mut sb, '[]&${ident}', c.struct_body_expr('${c_gen_recv}[i]', ident,
		fields, '&', scope_key))
}

fn (mut c Cat) write_array_str(mut sb strings.Builder, receiver string, elem_repr string) {
	sb.write_string('fn (${c_gen_recv} ${receiver}) ${w.c_str_method}(a ${c_mem_allocator}) string {\n')
	sb.write_string("  s := '['\n")
	sb.write_string('  i := 0\n')
	sb.write_string('  for i < ${c_gen_recv}.len {\n')
	sb.write_string("    if i > 0 { s = s + ', ' }\n")
	sb.write_string('    s = s + ${elem_repr}\n')
	sb.write_string('    i = i + 1\n')
	sb.write_string('  }\n')
	sb.write_string("  return s + ']'\n}\n")
}

fn (mut c Cat) gen_enum_str(mut sb strings.Builder, decl ast.EnumDeclStmt, scope_key ScopeKey) {
	if c.has_user_str(decl.ident, scope_key) {
		return
	}
	sb.write_string('fn (${c_gen_recv} ${decl.ident}) ${w.c_str_method}(a ${c_mem_allocator}) string {\n')
	for f in decl.fields {
		sb.write_string('  if ${c_gen_recv} == ${decl.ident}.${f.ident} { return \'.${f.ident}\' }\n')
	}
	sb.write_string("  return '.<unknown>'\n}\n")
}
