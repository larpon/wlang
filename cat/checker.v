// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

// import w
import w.ast
// import w.dag
// import w.token
// import w.vm
// import w.facts as _
// import w.types

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct CheckerConfig {}

fn (mut c Cat) checker(mut code_ast ast.AST, config CheckerConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
}
