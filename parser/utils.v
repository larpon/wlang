// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

const c_colon = u8(0x3a) // ascii colon
const c_lpar = u8(0x28) // ascii (
const c_rpar = u8(0x29) // ascii )
const c_lsbr = u8(0x5b) // ascii [
const c_rsbr = u8(0x5d) // ascii ]
const c_lcbr = u8(0x7b) // ascii {
const c_rcbr = u8(0x7d) // ascii }

// is_str_quote returns `true` when `ch` is a single or double quote.
fn is_str_quote(ch u8) bool {
	return ch == `'` || ch == `"`
}

// parse_string_interpolation parses an interpolated `lexeme` into decoded literal "values".
fn parse_string_interpolation(lexeme string) ?([]string, []string, []string, []string, []int) {
	if lexeme.len < 2 {
		return none
	}
	inner := lexeme.substr(1, lexeme.len - 1)
	if !inner.contains(r'${') {
		return none
	}
	mut values := []string{}
	mut raws := []string{}
	mut exprs := []string{}
	mut fmts := []string{}
	mut starts := []int{}
	mut cur := []u8{}
	mut i := 0
	for i < inner.len {
		c := inner[i]
		if c == `$` && i + 1 < inner.len && inner[i + 1] == `{` {
			raws << cur.bytestr()
			values << decode_string_escapes(cur.bytestr())
			cur = []u8{}
			i += 2 // skip $
			starts << i + 1 // `inner` starts after the quote
			mut depth := 1
			mut src := []u8{}
			for i < inner.len && depth > 0 {
				cc := inner[i]
				if is_str_quote(cc) {
					src << cc
					i++
					for i < inner.len {
						c3 := inner[i]
						if c3 == `\\` && i + 1 < inner.len {
							src << c3
							src << inner[i + 1]
							i += 2
							continue
						}
						src << c3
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
						i++
						break
					}
				}
				src << cc
				i++
			}
			expr_src, fmt_spec := split_format_spec(src.bytestr())
			exprs << expr_src
			fmts << fmt_spec
			continue
		}
		if c == `\\` && i + 1 < inner.len {
			// keep the escape as-is
			cur << c
			cur << inner[i + 1]
			i += 2
			continue
		}
		cur << c
		i++
	}
	if exprs.len == 0 {
		return none
	}
	raws << cur.bytestr()
	values << decode_string_escapes(cur.bytestr())
	return values, raws, exprs, fmts, starts
}

// split_format_spec splits "n:5d" into ("n", "5d").
fn split_format_spec(src string) (string, string) {
	mut depth := 0
	mut i := 0
	for i < src.len {
		c := src[i]
		if is_str_quote(c) {
			i++
			for i < src.len {
				c2 := src[i]
				if c2 == `\\` && i + 1 < src.len {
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
			if i + 1 < src.len && src[i + 1] == c_colon {
				i += 2
				continue
			}
			return src[..i].trim_space(), src[i + 1..].trim_space()
		}
		i++
	}
	return src.trim_space(), ''
}

// is_raw_string_lexeme returns `true` if `lexeme` is a raw string literal `r'...'`.
fn is_raw_string_lexeme(lexeme string) bool {
	return lexeme.len >= 3 && lexeme[0] == `r` && (lexeme[1] == `'` || lexeme[1] == `"`)
}

// parse_string_expr_value returns the runtime value of `lexeme`.
// parse_string_expr_value strips any opening/closing delimiter and processes any escape sequences in a single pass.
fn parse_string_expr_value(lexeme string) string {
	if is_raw_string_lexeme(lexeme) {
		return lexeme.substr(2, lexeme.len - 1)
	}
	if lexeme.len < 2 {
		return lexeme
	}
	return decode_string_escapes(lexeme.substr(1, lexeme.len - 1))
}

// decode_string_escapes returns `lexeme` with escape sequences processed
fn decode_string_escapes(lexeme string) string {
	start := 0
	end := lexeme.len
	if !lexeme.contains('\\') {
		return lexeme
	}
	content_len := end - start
	mut result := unsafe { malloc_noscan(content_len + 1) }
	mut ri := 0
	mut i := start
	mut escaped := false
	for i < end {
		if lexeme[i] == `\\` && i + 1 < end {
			// `\xHH` hex escape (1 or 2 hex digits), e.g. `\x1b`, ESC byte
			if lexeme[i + 1] == `x` {
				mut val := 0
				mut digits := 0
				mut j := i + 2
				for digits < 2 && j < end {
					d := hex_digit_val(lexeme[j])
					if d < 0 {
						break
					}
					val = val * 16 + d
					j++
					digits++
				}
				if digits > 0 {
					unsafe {
						result[ri] = u8(val)
					}
					ri++
					i = j
					continue
				}
			}
			escaped = true
			match lexeme[i + 1] {
				`n` {
					unsafe {
						result[ri] = `\n`
					}
				}
				`e` {
					// `\e`, ESC byte (0x1b), a shorthand for `\x1b`
					unsafe {
						result[ri] = 27
					}
				}
				`t` {
					unsafe {
						result[ri] = `\t`
					}
				}
				`r` {
					unsafe {
						result[ri] = `\r`
					}
				}
				`v` {
					// `\v`, vertical tab byte (0x0b)
					unsafe {
						result[ri] = 11
					}
				}
				`f` {
					// `\f` is the form feed byte (0x0c)
					unsafe {
						result[ri] = 12
					}
				}
				`\\` {
					unsafe {
						result[ri] = `\\`
					}
				}
				`0` {
					unsafe {
						result[ri] = 0
					}
				}
				`"` {
					unsafe {
						result[ri] = `"`
					}
				}
				`'` {
					unsafe {
						result[ri] = `'`
					}
				}
				`$` {
					// `\$` should result in a literal `$`
					unsafe {
						result[ri] = `$`
					}
				}
				else {
					escaped = false
				}
			}
			if escaped {
				ri++
				i += 2
			} else {
				unsafe {
					result[ri] = lexeme[i]
				}
				ri++
				i++
			}
		} else {
			unsafe {
				result[ri] = lexeme[i]
			}
			ri++
			i++
		}
	}
	unsafe {
		result[ri] = 0
		return tos(result, ri)
	}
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
