// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.code

// Case is one expectation: a W source snippet and the output it should print, its lines
// joined by `|`.
pub struct Case {
	src  string
	want string
}

// Config configures an `expect_batch` run.
@[params]
pub struct Config {
	origin    string
	defines   []string
	allocator mem.Allocator
}

// expect_batch runs every case of `cases` through ONE pipeline and returns a description of
// what did not match, `''` if every case printed its `want`.
// The cases share one program, so each must declare its own identifiers and none may bring
// its own `fn main` - see `code.interpret_batch`.
pub fn expect_batch(cases []Case, config Config) string {
	al := config.allocator
	srcs := []string{@allocator: al}
	for _, c in cases {
		srcs << c.src
	}
	r := code.interpret_batch(srcs, origin: config.origin, defines: config.defines, allocator: al)
	if !r.ok() {
		return r.message()
	}
	if r.outputs.len != cases.len {
		return 'expected ${cases.len} case outputs, got ${r.outputs.len}'
	}
	for i, c in cases {
		if r.outputs[i] != c.want {
			return 'case ${i}: got "${r.outputs[i]}" want "${c.want}"\nsource:\n${c.src}'
		}
	}
	return ''
}
