module vm

import w
import w.ast
import w.facts { ScopeKey }
import w.token { Token }
import w.types

pub fn (mut c Compiler) expr(expr ast.Expr) {
	match expr {
		ast.PrefixExpr {
			c.expr(expr.right)
			if expr.operator.kind == .dash {
				c.emit_op(.negate)
			} else if expr.operator.kind == .not {
				c.emit_op(.not)
			} else {
				c.error('only "-" and "!" allowed in front of expressions', pos: expr.operator.pos())
			}
		}
		ast.GroupExpr {
			c.expr(expr.expr)
		}
		ast.InfixExpr {
			if expr.operator.kind in [.and, .or] {
				// Logical expressions &&, ||
				c.expr(expr.left)
				after_left_jump_pos := if expr.operator.kind == .and {
					c.emit_jump(.jump_if_false)
				} else {
					c.emit_jump(.jump_if_true)
				}
				c.emit_op(.pop)
				c.expr(expr.right)
				c.patch_jump(after_left_jump_pos, c.code_end())
			} else {
				c.expr(expr.left)
				c.expr(expr.right)
				c.operator(expr.operator)
			}
		}
		ast.IntegerLitExpr {
			value := expr.value.int()
			c.emit_constant(value)
		}
		ast.FloatLitExpr {
			value := expr.value.f64()
			c.emit_constant(value)
		}
		ast.StringExpr {
			value := expr.value
			c.emit_constant(value)
		}
		ast.BoolLitExpr {
			value := expr.value
			if value == true {
				c.emit_op(.true)
			} else {
				c.emit_op(.false)
			}
		}
		ast.IdentExpr {
			var_ident := expr.value
			symbol := c.resolve_var(var_ident) or {
				c.error('resolving of "${var_ident}" failed: ${err.msg()}',
					pos:     expr.pos
					details: c.declare_help_details()
				)
				return
			}
			c.load_symbol(symbol)
		}
		ast.AssignExpr {
			if expr.operator.kind != .assign {
				c.error('only "=" allowed in assignment expressions', pos: expr.operator.pos())
				return
			}
			// emit operations for the ident / accessor
			c.expr(expr.left)

			// TODO: (/start) these lookups and checks for const / declared is very slow, they should be done in a
			// checker step beforehand somehow or alternatively by using a ".get_global_const" (so we know it is a const)
			// - also track declarations?!

			// Check that c.i_last_op is a valid access also (for undefined/first variables)
			if c.i_last_op > c.code_end() - 1 {
				c.error('can not assign to undeclared variable',
					pos:     expr.operator.pos()
					details: c.declare_help_details()
				)
				return
			}

			op_code := unsafe { OpCode(c.fun.chunk.code[c.i_last_op]) }

			// handles assign of struct fields `s.field = <expr>`
			if op_code == .member_get {
				op_code_arg := unsafe { c.fun.chunk.code[c.i_last_op + 1] }
				c.remove_last_op()
				c.expr(expr.right)
				c.emit_op_byte(.member_set, op_code_arg)
				// NOTE: this is accounting for the `emit_op(.pop)` when compiling `ExprStmt`...
				c.emit_op(.nil)
				return
			}

			assert Chunk.instruction_operands(op_code) == 1
			if op_code !in [OpCode.get_global, .get_local] {
				c.error('Unexpected OpCode (op_code == ${op_code})',
					pos:     expr.operator.pos()
					details: c.declare_help_details()
				)
				return
			}

			// Retrieve the global index sat by the emitted `get_global/get_local` OpCode
			global_index := c.fun.chunk.code[c.i_last_op + 1]
			// ident := c.fun.chunk.constants[global_index] as string
			// if sym := c.lookup_var(ident) {
			//      if sym.is_const {
			// 			c.error('variable "${ident}" is already defined as constant', pos: expr.operator.pos())
			// 			return
			//      }
			// }
			// dump(ident)

			// for _, sym in c.symbols {
			// 	if sym.index == global_index && sym.is_const == true {
			// 		c.error('can not assign to const value "${ident}". Use `:=` to declare a variable mutable',
			// 			pos: expr.operator.pos()
			// 		)
			// 		return
			// 	}
			// }
			// TODO: (/end)

			// emit operations for the value
			c.expr(expr.right)
			//
			if op_code == .get_global {
				c.emit_op_byte(.set_global, global_index)
			} else if op_code == .get_local {
				c.emit_op_byte(.set_local, global_index)
			} else {
				panic('unsupported OpCode ${op_code}')
			}
		}
		ast.StructInitExpr {
			// TODO: this should ideally be statically checked in a checker step
			assert expr.fields.len <= w.c_max_struct_fields
			ident := expr.type_ident
			// TODO: this should ideally be statically checked in a checker step
			_ := c.resolve_var(ident) or {
				c.error('(${@FILE_LINE}) resolving of struct "${ident}" failed: ${err.msg()}',
					pos:     expr.pos
					details: c.declare_help_details()
				)
				return
			}
			c.emit_constant(ident)
			for kv_pair in expr.fields {
				key_ident := kv_pair.key_as_string()
				c.emit_constant(key_ident)
				c.expr(kv_pair.value)
			}
			// NOTE: see `Compiler` `decl_stmt` for handling of `expr.methods`
			c.emit_op_byte(.struct, u8(expr.fields.len))
		}
		ast.MemberExpr {
			ident := expr.ident
			c.expr(expr.left)
			c.emit_constant(ident)

			mut member_type := w.MemberType.field
			// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
			if expr.left is ast.IdentExpr {
				ident_left := (expr.left as ast.IdentExpr).value
				key := ScopeKey.from_id(expr.scope_id)
				obj_opt, _ := c.facts().find_object(ident_left, key)
				if obj_opt != none {
					obj_type := obj_opt.type()
					if obj_type is types.Struct {
						member_type = obj_type.member_type(ident)
					} else {
						panic('(${@FILE_LINE}) expected struct type for ("${ident_left}" left hand side) of member ${ident}')
					}
				} else {
					panic('(${@FILE_LINE}) could not find type of ("${ident_left}" left hand side) of member ${ident}')
				}
			} else {
				panic('(${@FILE_LINE}) unexpected type "${expr.left.type_name()}" of left hand side of `MemberExpr` of member ${ident}')
			}

			c.emit_op_byte(.member_get, u8(member_type))
		}
		ast.ArrayInitExpr {
			assert expr.exprs.len <= 255, 'TODO: array length'
			for e in expr.exprs {
				c.expr(e)
			}
			c.emit_op_byte(.array, u8(expr.exprs.len))
		}
		ast.MapInitExpr {
			assert expr.kv_exprs.len <= 255, 'TODO: map length'
			for kv_pair in expr.kv_exprs {
				c.expr(kv_pair.key)
				c.expr(kv_pair.value)
			}
			c.emit_op_byte(.map, u8(expr.kv_exprs.len))
		}
		ast.IndexExpr {
			c.expr(expr.left)
			c.expr(expr.index)
			c.emit_op(.index)
		}
		ast.FnExpr {
			c.fn_expr(expr)
		}
		ast.CallExpr {
			c.call_expr(expr)
		}
		ast.CompTimeExpr {
			c.comp_time_expr(expr)
		}
		else {
			panic('(${@FILE_LINE}) unimplemented expr: ${expr}')
		}
	}
}

pub fn (mut c Compiler) operator(tok Token) {
	match tok.kind {
		.plus {
			c.emit_op(.add)
		}
		.dash {
			c.emit_op(.subtract)
		}
		.star {
			c.emit_op(.multiply)
		}
		.slash {
			c.emit_op(.divide)
		}
		.eq {
			c.emit_op(.eq)
		}
		.ne {
			c.emit_op(.eq)
			c.emit_op(.not)
		}
		.lt {
			c.emit_op(.lt)
		}
		.le {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.gt)
			c.emit_op(.not)
		}
		.gt {
			c.emit_op(.gt)
		}
		.ge {
			// TODO: can be optimized by having only 1 op for this
			c.emit_op(.lt)
			c.emit_op(.not)
		}
		.not {
			c.emit_op(.not)
		}
		else {
			panic('Unexpected operator token kind: "${tok.kind}"')
		}
	}
}

pub fn (mut c Compiler) fn_expr(expr ast.FnExpr) {
	body := expr.body
	mut nc := make_compiler(c.config)
	// mut nc := new_compiler(c.config)
	nc.enclosing = unsafe { &c }
	nc.init(.function)

	nc.define_var(expr.ident, scope: .function, is_const: true)
	for param in expr.params {
		// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} params')
		nc.define_var(param.ident, is_const: true)
	}
	arity := expr.params.len
	// eprintln('compiler (${ptr_str(nc)}) is compiling...')
	nc.compile(body) or {
		panic('TODO: this needs fixing. Nested compiler errored with: ${err.msg()}')
	}

	mut capture_errors := []string{}
	// eprintln('compiler (${ptr_str(c)}) transferring ${expr.captures.len} captures')
	for capture in expr.captures {
		v := c.resolve_var(capture) or {
			c.error('(${@FILE_LINE}) resolving of "${capture}" failed: ${err.msg()}',
				pos: expr.pos
			)
			return
		}
		// eprintln('compiler (${ptr_str(c)}) transferred capture "${capture}" as "${v.scope}"')
		if v.scope == .global {
			capture_errors << '(${@FILE_LINE}) no need to capture variable "${capture}" from global scope'
		}
	}

	// TODO: should be a checker error...
	if capture_errors.len > 0 {
		for capture_error in capture_errors {
			c.error(capture_error, pos: expr.pos)
		}
		return
	}

	for symbol in nc.free_symbols {
		// eprintln('compiler (${ptr_str(c)}) loading free (captured) symbol "${symbol.ident}"')
		c.load_symbol(symbol)
	}

	num_locals := nc.symbols.len

	chunk := nc.chunk()

	// transfer errors
	if nc.errors.len > 0 {
		for e in nc.errors {
			c.errors << e
		}
	}
	nc.shutdown()

	fun := Fn{
		arity:      arity
		chunk:      chunk
		name:       expr.ident
		num_locals: num_locals
	}
	// NOTE: no need to restore "current": current = current->enclosing;
	// NOTE: not on heap currently
	// unsafe { free(nc) }

	c.emit_closure(fun, expr.captures.len)
}

pub fn (mut c Compiler) call_expr(expr ast.CallExpr) {
	arg_count := expr.args.len

	if arg_count > 255 {
		fn_name := c.facts().call_expr_fn_name(expr)
		c.error('(${@FILE_LINE}) function "${fn_name}" argument list is > 255 (too many)',
			pos: expr.pos
		)
		return
	}

	c.expr(expr.callee)
	for arg_expr in expr.args {
		c.expr(arg_expr)
	}
	c.emit_op_byte(.call, u8(arg_count))
}

pub fn (mut c Compiler) comp_time_expr(expr ast.CompTimeExpr) {
	// TODO: make this happen after parsing instead so ideally the value can be written as a *LitExpr node to the final program...
	if expr.ident == 'run' {
		call_expr := (expr.expr as ast.CallExpr)
		// dump(call_expr)
		ident_expr := (call_expr.callee as ast.IdentExpr)
		fn_ident := ident_expr.value
		fn_symbol := c.resolve_var(fn_ident) or {
			c.error('resolving of function "${fn_ident}" failed: ${err.msg()}', pos: ident_expr.pos)
			return
		}
		// dump(fn_symbol)
		mut fun := c.fun.chunk.constants[fn_symbol.index] or {
			c.error('look up of function "${fn_ident}" as constant ${fn_symbol.index}',
				pos: ident_expr.pos
			)
			return
		} as Fn
		assert fun.name == fn_ident
		closure := Closure{
			fun: fun
		}
		// dump(fun)
		// dump(fun.chunk)
		// dump(closure)
		mut v := make()
		// fn call_and_run(mut v vm.VM, closure vm.Closure, c vm.CompilerConfig) !vm.Result {
		v.stack_push(closure)
		// TODO: this might have to be in reverse order, untested
		for arg_expr in call_expr.args {
			match arg_expr {
				ast.IntegerLitExpr {
					v.stack_push(arg_expr.value.int())
				}
				else {
					c.error('expecting literals only as arguments when running functions like "${fn_ident}" at compile time',
						pos: arg_expr.pos
					)
					return
				}
			}
		}
		v.call(closure, closure.fun.arity) or {
			c.error('running function "${fn_ident}" at compile time failed: ${err.msg()}',
				pos: ident_expr.pos
			)
			return
		}
		res := v.run(closure, c.config)
		value := v.stack_last_popped()
		// dump(value)
		if res != .ok {
			if v.errors.len > 0 {
				mut errors := ''
				for e in v.errors {
					errors += e.msg() + '\n'
				}
				c.error(errors.trim('\n'))
				return
			}
		}
		// dump(res)
		// value := expr.value.int()
		c.emit_constant(value as int)
	}
}
