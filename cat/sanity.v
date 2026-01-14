module cat

import w.ast

fn (mut c Cat) sanity_checks(code_ast ast.AST) bool {
	// At this point all comptime_stmt/comptime_expr should have been handled
	assert c.facts.stats.comptime_expr == 0
	assert c.facts.stats.comptime_stmt == 0
	return true
}
