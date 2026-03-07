// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w.ast

$if time_cat ? || time_all ? {
	import time
}

fn (mut c Cat) sanity_checks(code_ast ast.AST) bool {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	// At this point all comptime_stmt/comptime_expr should have been resolved
	if code_ast.type == .program {
		assert c.facts.stats.comptime.exprs() == 0
		assert c.facts.stats.comptime.stmts() == 0
	}

	for k, _ in c.facts.scopes {
		assert !k.contains('builtin'), 'facts.scopes should not contain any trace of "builtin"'
	}

	// NOTE: currently should not be checked here, it is the responsibility of programmers,
	// calling "CAT.finalize" to check for AST errors afterwards...
	// assert code_ast.errors.len == 0

	return true
}
