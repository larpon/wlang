module vm

// import w
import w.ast
// import w.token

pub fn (mut c Compiler) stmt(stmt ast.Stmt) {
	match stmt {
		ast.BlockStmt {
			// TODO: scope handling
			for stm in stmt.body {
				c.stmt(stm)
			}
		}
		ast.ExprStmt {
			c.expr(stmt.expr)
			c.emit_op(.pop)
		}
		ast.IfStmt {
			c.if_stmt(stmt)
		}
		ast.DeclStmt {
			c.decl_stmt(stmt)
		}
		ast.AssertStmt {
			c.assert_stmt(stmt)
		}
		ast.PrintStmt {
			c.print_stmt(stmt)
		}
		ast.SemicolonStmt {}
		ast.FnDeclStmt {
			c.fn_decl_stmt(stmt)
			// NOTE: the .pop is here because that is how it looks in Monkey lang
			c.emit_op(.pop)
		}
		ast.ReturnStmt {
			c.return_stmt(stmt)
		}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
}

pub fn (mut c Compiler) if_stmt(stmt ast.IfStmt) {
	c.expr(stmt.cond)
	// c.emit_op(.pop) // TODO: mimic ast.ExprStmt ... but W should be an ast.Expr... well see how that works out with jumping later on...

	mut jump_if_false_pos := c.emit_jump(.jump_relative_if_false)
	// mut jump_if_false_pos := c.emit_jump(.jump_direct_if_false)

	c.stmt(stmt.body) // "Consequence"

	patch_from := c.i_last_op
	if c.is_last_op(.pop) {
		c.remove_last_op()
	}

	// mut jump_pos := int(max_u16)
	has_else_if := stmt.elseif.len > 0
	// if has_else_if {
	c.emit_jump(.code_end)
	// } else {
	// jump_pos = c.emit_jump(.jump_relative)
	// }
	//  mut jump_to := c.i_last_op //+ Chunk.instruction_size(unsafe { OpCode(c.i_last_op) })
	// jump_pos := c.emit_jump(.jump_direct)

	c.patch_relative_jump(jump_if_false_pos)
	// c.patch_direct_jump(jump_if_false_pos, jump_to)

	if has_else_if {
		for stmt_elif in stmt.elseif {
			c.expr(stmt_elif.cond)

			jump_if_false_pos = c.emit_jump(.jump_relative_if_false)
			// mut jump_if_false_pos := c.emit_jump(.jump_direct_if_false)

			c.stmt(stmt_elif.body) // "Consequence"

			if c.is_last_op(.pop) {
				c.remove_last_op()
			}
			c.emit_jump(.code_end)

			c.patch_relative_jump(jump_if_false_pos)
		}
	}

	if stmt_else := stmt.else {
		c.stmt(stmt_else)

		if c.is_last_op(.pop) {
			c.remove_last_op()
		}
	} else {
		c.emit_op(.nil)
		// c.emit_op(.pop)
	}
	// if !has_else_if {
	// c.patch_relative_jump(jump_pos)
	// } else {
	c.patch_code_ends(patch_from) // always only call as absolute last call...
	// }
	// jump_to = c.i_last_op + Chunk.instruction_size(unsafe { OpCode(c.i_last_op) })
	// c.patch_direct_jump(jump_pos, jump_to)
}

pub fn (mut c Compiler) decl_stmt(stmt ast.DeclStmt) {
	c.expr(stmt.value)
	// ::
	if stmt.is_const {
		global_index := c.define_var(stmt.ident, scope: .global, is_const: true)
		c.emit_op_byte(.set_global, u8(global_index))
		// c.emit_op(.pop)
	} else {
		// :=
		global_index := c.define_var(stmt.ident, scope: .global)
		c.emit_op_byte(.set_global, u8(global_index))
	}
}

pub fn (mut c Compiler) assert_stmt(stmt ast.AssertStmt) {
	c.expr(stmt.expr)
	c.emit_op(.assert)
}

pub fn (mut c Compiler) print_stmt(stmt ast.PrintStmt) {
	c.expr(stmt.expr)
	c.emit_op(.print)
}

pub fn (mut c Compiler) fn_decl_stmt(stmt ast.FnDeclStmt) {
	// pub struct FnDeclStmt {
	// pub mut:
	// 	pos         w.Pos
	// 	ident       string
	// 	receiver    ?Receiver
	// 	captures    []string
	// 	params      []FnParameter
	// 	body        ?Stmt
	// 	return_type Type
	// }

	if stmt.is_anon() {
		// TODO: should be a checker error?!
		c.error('can not declare a function with no name. Use `name :: fn() ...` or `fn name() ...` to declare a function',
			pos: stmt.pos
		)
		return
	}

	if body := stmt.body {
		// dump(stmt)
		mut nc := make_compiler(c.config)
		// mut nc := new_compiler(c.config)
		nc.enclosing = unsafe { &c }
		nc.init(.function)

		nc.compile(body) or {
			panic('TODO: this needs fixing. Nested compiler errored with: ${err.msg()}')
		}
		// nc.emit_op(.return) // TODO: implict / explicit returns...
		chunk := nc.chunk()

		if nc.errors.len > 0 {
			// mut errors := ''
			for e in nc.errors {
				// errors += e.msg() + '\n'
				c.errors << e
			}
			// return error(errors.trim('\n'))
		}

		fun := Fn{
			arity: stmt.params.len
			chunk: chunk
			name:  stmt.ident
		}

		// endCompiler:
		if nc.errors.len > 0 {
			for e in nc.errors {
				c.errors << e
			}
		}

		// NOTE: no need to restore "current": current = current->enclosing;
		// NOTE: not on heap currently
		// unsafe { free(nc) }

		// global_index := c.define_var(stmt.ident, scope: .global, is_const: true)
		// c.emit_op_byte(.set_global, u8(global_index))
		c.emit_constant(fun)
	}
}

pub fn (mut c Compiler) return_stmt(stmt ast.ReturnStmt) {
	if expr := stmt.expr {
		c.expr(expr)
		c.emit_op(.return_value)
	} else {
		c.emit_op(.return)
	}
}
