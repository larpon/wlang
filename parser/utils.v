// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module parser

// parse_string_expr_value returns the runtime value of `lexeme`.
// parse_string_expr_value strips any opening/closing delimiter and processes any escape sequences in a single pass.
fn parse_string_expr_value(lexeme string) string {
	if lexeme.len < 2 {
		return lexeme
	}
	start := 1
	end := lexeme.len - 1
	if !lexeme.contains('\\') {
		return lexeme.substr(start, end)
	}
	content_len := end - start
	mut result := unsafe { malloc_noscan(content_len + 1) }
	mut ri := 0
	mut i := start
	mut escaped := false
	for i < end {
		if lexeme[i] == `\\` && i + 1 < end {
			escaped = true
			match lexeme[i + 1] {
				`n` {
					unsafe {
						result[ri] = `\n`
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
