// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w.ast
import w.types

$if time_cat ? || time_all ? {
	import time
}

fn (mut c Cat) sanity_checks(code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	// At this point all comptime_stmt/comptime_expr should have been resolved
	assert c.facts.stats.comptime.exprs() == 0
	assert c.facts.stats.comptime.stmts() == 0

	for k, v in c.facts.scopes {
		assert !k.contains('builtin'), 'facts.scopes should not contain any trace of "builtin"'
		for _, object in v.objects {
			// Assert no Deferred types left in the type system.
			if object is types.Type {
				assert !object.has_deferred()
			}
		}
	}

	assert code_ast.errors.len == 0
}
