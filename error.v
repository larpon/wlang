// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module w

pub enum WErrorArea as u8 {
	lexer
	parser
	types
	ast
	vm
	bytecode_compiler
	cat
}

pub struct WError {
pub:
	area    WErrorArea
	origin  string
	text    string
	pos     Pos
	details Details
}

@[params]
pub struct Details {
pub:
	text string
}

@[params]
pub struct WErrorConfig {
pub:
	pos     Pos
	details Details
}

pub fn make_error(area WErrorArea, msg string, error_config WErrorConfig) WError {
	return WError{
		area:    area
		text:    msg
		pos:     error_config.pos
		details: error_config.details
	}
}
