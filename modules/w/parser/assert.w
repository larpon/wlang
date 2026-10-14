// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.ast
$import w.token

pub struct FnFrame {
	name    string
	is_test bool // a top level `test_` fn of a test file
}

fn (p &Parser) assert_info(expr ast.ExprId, message ast.ExprId, src string) ast.ExprStmtData {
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
	return ast.ExprStmtData{
		expr:     expr
		message:  message
		scope_id: p.facts.cur_scope_id()
		src:      src
		fn_name:  top.name.clone(p.code_ast.allocator)
		report:   report
	}
}

fn (p &Parser) assert_source(start int, end int) string {
	last := end - 1
	for last > start && is_ignored(p.tokens[last].kind) {
		last--
	}
	src := []u8{@allocator: p.code_ast.allocator} // bytes of returned string
	has_prev := false
	prev := token.Token{}
	for i in start..last + 1 {
		t := p.tokens[i]
		if p.mode != .test {
			if is_ignored(t.kind) {
				continue
			}
			if has_prev {
				if t.pos.line > prev.pos.line {
					src << u8(`\n`)
				} else if t.pos.index > prev.pos.index + prev.pos.len {
					src << u8(` `)
				}
			}
			prev = t
			has_prev = true
		}
		for k in 0..int(t.lexeme.len) {
			src << t.lexeme.str[k]
		}
	}
	return string{
		str: src.data
		len: u32(src.len)
	}
}
