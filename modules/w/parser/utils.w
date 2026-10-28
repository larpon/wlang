// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

c_colon :: u8(0x3a) // ascii colon
c_lpar :: u8(0x28) // ascii (
c_rpar :: u8(0x29) // ascii )
c_lsbr :: u8(0x5b) // ascii [
c_rsbr :: u8(0x5d) // ascii ]
c_lcbr :: u8(0x7b) // ascii {
c_rcbr :: u8(0x7d) // ascii }

pub struct ParseStringInterpolationRetRes {
	ok     bool
	values []string
	raws   []string
	exprs  []string
	fmts   []string
	starts []int // index in the lexeme where each `${...}` source starts
}

// is_str_quote returns `true` when `ch` is a single or double quote.
@[inline]
fn is_str_quote(ch u8) bool {
	return ch == `'` || ch == `"`
}

// parse_string_interpolation parses an interpolated `lexeme` into decoded literal "values".
// NOTE: port: W has no tuples
fn parse_string_interpolation(lexeme string, allocator mem.Allocator) ParseStringInterpolationRetRes {
	if int(lexeme.len) < 2 {
		return ParseStringInterpolationRetRes{}
	}
	inner := lexeme.substr(1, int(lexeme.len) - 1, allocator)
	values := []string{cap: 4, @allocator: allocator}
	raws := []string{cap: 4, @allocator: allocator}
	exprs := []string{cap: 4, @allocator: allocator}
	fmts := []string{cap: 4, @allocator: allocator}
	starts := []int{cap: 4, @allocator: allocator}
	ilen := int(inner.len)
	cur_start := 0
	i := 0
	for i < ilen {
		c := inner.at(i)
		if c == `$` && i + 1 < ilen && inner.at(i + 1) == `{` {
			raws << inner.substr(cur_start, i, allocator)
			values << decode_string_escapes(inner.substr(cur_start, i, allocator), allocator)
			i += 2 // skip $
			src_start := i
			starts << (i + 1) // `inner` starts after the quote
			depth := 1
			for i < ilen && depth > 0 {
				cc := inner.at(i)
				if is_str_quote(cc) {
					i++
					for i < ilen {
						c3 := inner.at(i)
						if c3 == `\\` && i + 1 < ilen {
							i += 2
							continue
						}
						i++
						if c3 == cc {
							break
						}
					}
					continue
				}
				if cc == `{` {
					depth++
				} else if cc == `}` {
					depth--
					if depth == 0 {
						break
					}
				}
				i++
			}
			src := inner.substr(src_start, i, allocator)
			if i < ilen {
				i++ // step over the closing `}`
			}
			cur_start = i
			ci := split_format_spec(src)
			if ci >= 0 {
				exprs << src.substr(0, ci, allocator)
				fmts << src.substr(ci + 1, int(src.len), allocator)
				allocator.free(src.str)
			} else {
				exprs << src
				fmts << ''.clone(allocator)
			}
			continue
		}
		if c == `\\` && i + 1 < ilen {
			// keep the escape as-is
			i += 2
			continue
		}
		i++
	}
	if int(exprs.len) == 0 {
		allocator.free(inner.str)
		values.free()
		raws.free()
		exprs.free()
		fmts.free()
		starts.free()
		return ParseStringInterpolationRetRes{}
	}
	raws << inner.substr(cur_start, ilen, allocator)
	values << decode_string_escapes(inner.substr(cur_start, ilen, allocator), allocator)
	allocator.free(inner.str)
	return ParseStringInterpolationRetRes{ok: true, values: values, raws: raws, exprs: exprs, fmts: fmts, starts: starts}
}

// split_format_spec returns the index of the `:` that splits "n:5d" into "n" and "5d", or `-1`.
// `::` (const decl / type hint) and colons inside brackets or strings do not count.
fn split_format_spec(src string) int {
	depth := 0
	i := 0
	slen := int(src.len)
	for i < slen {
		c := src.at(i)
		if is_str_quote(c) {
			i++
			for i < slen {
				c2 := src.at(i)
				if c2 == `\\` && i + 1 < slen {
					i += 2
					continue
				}
				i++
				if c2 == c {
					break
				}
			}
			continue
		}
		if c == c_lpar || c == c_lsbr || c == c_lcbr {
			depth++
		} else if c == c_rpar || c == c_rsbr || c == c_rcbr {
			depth--
		} else if c == c_colon && depth == 0 {
			if i + 1 < slen && src.at(i + 1) == c_colon {
				i += 2
				continue
			}
			return i
		}
		i++
	}
	return -1
}

// is_raw_string_lexeme returns `true` if `lexeme` is a raw string literal `r'...'`.
@[inline]
fn is_raw_string_lexeme(lexeme string) bool {
	return int(lexeme.len) >= 3 && lexeme.at(0) == `r` && (lexeme.at(1) == `'` || lexeme.at(1) == `"`)
}

// parse_string_expr_value returns the runtime value of `lexeme`.
// parse_string_expr_value strips any opening/closing delimiter and processes any escape sequences in a single pass.
fn parse_string_expr_value(lexeme string, allocator mem.Allocator) string {
	if is_raw_string_lexeme(lexeme) {
		return lexeme.substr(2, int(lexeme.len) - 1, allocator)
	}
	if int(lexeme.len) < 2 {
		return lexeme.clone(allocator)
	}
	return decode_string_escapes(lexeme.substr(1, int(lexeme.len) - 1, allocator), allocator)
}

// decode_string_escapes returns `lexeme` with escape sequences processed.
// `lexeme` must be allocated via `allocator`, the call takes ownership of it.
fn decode_string_escapes(lexeme string, allocator mem.Allocator) string {
	end := int(lexeme.len)
	if !lexeme.contains_u8(`\\`) {
		return lexeme
	}
	bld := strings.new_builder(end + 1, allocator)
	i := 0
	escaped := false
	for i < end {
		if lexeme.at(i) == `\\` && i + 1 < end {
			// `\xHH` hex escape (1 or 2 hex digits), e.g. `\x1b` is the ESC byte
			if lexeme.at(i + 1) == `x` {
				val := 0
				digits := 0
				j := i + 2
				for digits < 2 && j < end {
					d := hex_digit_val(lexeme.at(j))
					if d < 0 {
						break
					}
					val = val * 16 + d
					j++
					digits++
				}
				if digits > 0 {
					bld.write_byte(u8(val))
					i = j
					continue
				}
			}
			escaped = true
			match lexeme.at(i + 1) {
				`n` {
					bld.write_byte(`\n`)
				}
				`e` {
					// `\e` is the ESC byte (0x1b), a shorthand for `\x1b`
					bld.write_byte(27)
				}
				`t` {
					bld.write_byte(`\t`)
				}
				`r` {
					bld.write_byte(`\r`)
				}
				`v` {
					// `\v`, vertical tab byte (0x0b)
					bld.write_byte(11)
				}
				`f` {
					// `\f` is the form feed byte (0x0c)
					bld.write_byte(12)
				}
				`\\` {
					bld.write_byte(`\\`)
				}
				`0` {
					bld.write_byte(0)
				}
				`"` {
					bld.write_byte(`"`)
				}
				`'` {
					bld.write_byte(`'`)
				}
				`$` {
					// `\$` should result in a literal `$`
					bld.write_byte(`$`)
				}
				else {
					escaped = false
				}
			}
			if escaped {
				i += 2
			} else {
				bld.write_byte(lexeme.at(i))
				i++
			}
		} else {
			bld.write_byte(lexeme.at(i))
			i++
		}
	}
	allocator.free(lexeme.str) // decode owns its input (always a fresh `substr`)
	out := bld.clone(allocator)
	bld.free()
	return out
}

// hex_digit_val returns the value 0..15 of the hex digit `c`, or -1 if `c` is not a hex digit.
fn hex_digit_val(c u8) int {
	if c >= `0` && c <= `9` {
		return int(c - `0`)
	}
	if c >= `a` && c <= `f` {
		return int(c - `a`) + 10
	}
	if c >= `A` && c <= `F` {
		return int(c - `A`) + 10
	}
	return -1
}
