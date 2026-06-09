import w.ast
import w.facts { Access, Facts }

fn test_reset_for_pass_clears_access_table() {
	mut f := Facts.new()

	f.vm_struct_method_index_set('global.Bx.foo', 42)
	ast_scope := 'global.main'
	f.access_table.set_access(ast_scope, ast.ExprId(7), Access{
		kind:            .method
		type_scope_id:   'global.Bx'
		method_scope_id: 'global.Bx.foo'
	})
	f.access_table.set_access(ast_scope, ast.ExprId(8), Access{
		kind:          .field
		type_scope_id: 'global.Bx'
	})

	assert f.vm_struct_method_index_get_opt('global.Bx.foo')? == 42
	assert f.access_table.access_of(ast_scope, ast.ExprId(7))?.kind == .method
	assert f.access_table.access_of(ast_scope, ast.ExprId(8))?.kind == .field
	assert f.access_table.is_method_needed('global.Bx.foo')

	f.reset_for_pass()

	assert f.vm_struct_method_index_get_opt('global.Bx.foo') == none
	assert f.access_table.access_of(ast_scope, ast.ExprId(7)) == none
	assert f.access_table.access_of(ast_scope, ast.ExprId(8)) == none
	assert !f.access_table.is_method_needed('global.Bx.foo')
}
