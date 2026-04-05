// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
// import w.dag
import w.token
import w.facts as _ { Facts }
// import w.types

$if time_cat ? || time_all ? {
	import time
}

@[params]
pub struct PreParseConfig {
pub:
	include_builtin bool
	parallel        bool = true
}

pub struct PreParsedFile {
pub:
	ast    ast.AST
	facts  &Facts = unsafe { nil }
	errors []w.WError
	err    string // fatal error message (empty = success)
}

pub fn (mut c Cat) pre_parse(tokens []token.Token, config PreParseConfig) ! {
	assert c.facts != unsafe { nil }
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}

	assert tokens.len > 0
	// Get input from pos of first token
	input_id := tokens[0].pos().input_id

	if config.include_builtin {
		c.include_builtin()!
	}

	$if !no_parallel ? {
		if config.parallel {
			input := c.facts.get_input(input_id) or {
				return error('(${@FILE_LINE}) could not locate input from id "${input_id}"')
			}
			c.parallel_pre_parse(tokens, input)!
		}
	}
}
