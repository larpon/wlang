// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx

// main opens a window, an invalid `-d gfx_window` value must fail the compile before it runs.
fn main() {
	gfx_context := gfx.new() or { panic(err.msg()) }
	gfx_context.make_window(width: 64, height: 64) or { panic(err.msg()) }
	gfx_context.free()
	println('compiled with an invalid `-d gfx_window`')
}
