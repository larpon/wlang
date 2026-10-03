// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

import w.ast
import w.token

struct FnFrame {
	name    string
	is_test bool // a top level `test_` fn of a test file
}

fn (mut p Parser) assert_info(stmt ast.AssertStmt, src string) ast.AssertStmt {
	frames := p.state.fn_frames
	top := if frames.len > 0 { frames[0] } else { FnFrame{} }
	report := if p.mode != .test {
		ast.AssertReport.exit
	} else if !top.is_test {
		ast.AssertReport.test_exit
	} else if frames.len == 1 {
		ast.AssertReport.test_return
	} else {
		ast.AssertReport.test_continue
	}
	return ast.AssertStmt{
		...stmt
		scope_id: p.facts.cur_scope_id()
		src:      src
		fn_name:  top.name
		report:   report
	}
}

fn (p &Parser) assert_source(start int, end int) string {
	mut last := end - 1
	for last > start && p.tokens[last].kind in c_default_ignored_tokens {
		last--
	}
	mut src := []u8{}
	mut prev := token.unknown()
	for i in start .. last + 1 {
		t := p.tokens[i]
		if p.mode == .test {
			src << t.lexeme.bytes()
			continue
		}
		if t.kind in c_default_ignored_tokens {
			continue
		}
		if prev.kind != .unknown {
			if t.pos().line > prev.pos().line {
				src << `\n`
			} else if t.pos().index > prev.pos().index + prev.pos().len {
				src << ` `
			}
		}
		src << t.lexeme.bytes()
		prev = t
	}
	return src.bytestr()
}
