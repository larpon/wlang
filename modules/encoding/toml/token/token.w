// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Pos is a position in a TOML document.
pub struct Pos {
	len     int // length of the literal in the source
	line_nr int // line number in the source where the token occurred
	pos     int // position of the token in scanner text
	col     int // column in the source where the token occurred
}

// Token is the result of a scan of bytes.
pub struct Token {
	kind    Kind // token kind, for quick comparisons
	lit     string // literal representation of the token
	col     int // column in the source where the token occurred
	line_nr int // line number in the source where the token occurred
	pos     int // position of the token in scanner text
	len     int // length of the literal
}

// Kind is a logical type of entity found in any given TOML document.
pub enum Kind {
	unknown
	eof
	bare // user
	boolean // true or false
	number // 123
	quoted // 'foo', "foo", """foo""" or '''foo'''
	plus // +
	minus // -
	underscore // _
	comma // ,
	colon // :
	hash // # comment
	assign // =
	lcbr // {
	rcbr // }
	lsbr // [
	rsbr // ]
	nl // \n linefeed / newline character
	cr // \r carriage return
	tab // \t character
	whitespace // ` `
	period // .
}

// position returns the exact position of a token in the input.
@[inline]
pub fn (tok &Token) position() Pos {
	return Pos{
		len:     tok.len
		line_nr: tok.line_nr - 1
		pos:     tok.pos
		col:     tok.col - 1
	}
}
