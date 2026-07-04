// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// TODO: move to `builtin/sizes.w` and $load ...
int_size :: 32 // TODO: this should be platform / comptime filled in

max_u64 :: u64(18446744073709551615)

// err:
//  0 = OK
// >0 = index of first non-parseable character + 1
// -1 = wrong base
// -2 = wrong bit size
// -3 = overflow
struct ParseUintResult {
	value u64
	err   int
}

// common_parse_uint2 parses an unsigned integer and returns the value with an error code.
fn common_parse_uint2(s string, _base int, _bit_size int) ParseUintResult {
	if s.len == 0 {
		return ParseUintResult{value: u64(0), err: 1}
	}

	slen := int(s.len)
	bit_size := _bit_size
	base := _base
	start_index := 0

	if base == 0 {
		// Look for octal, binary and hex prefix.
		base = 10
		if s.str[0] == 48 { // `0`
			ch := if slen > 1 { s.str[1].to_lower() } else { u8(48) }
			if slen >= 3 {
				if ch == 98 { // `b`
					base = 2
					start_index += 2
				} else if ch == 111 { // `o`
					base = 8
					start_index += 2
				} else if ch == 120 { // `x`
					base = 16
					start_index += 2
				}

				// check for underscore after the base prefix
				if s.str[start_index] == 95 { // `_`
					start_index++
				}
			} else if slen >= 2 && (s.str[1] >= 48 && s.str[1] <= 57) {
				// manage leading zeros in decimal base's numbers
				// otherwise it is an octal for C compatibility
				// `0`..`9`
				base = 10
				start_index++
			} else {
				base = 8
				start_index++
			}
		}
	}

	if bit_size == 0 {
		bit_size = int_size
	} else if bit_size < 0 || bit_size > 64 {
		return ParseUintResult{value: u64(0), err: -2}
	}
	// Cutoff is the smallest number such that cutoff*base > maxUint64.
	cutoff := max_u64 / u64(base) + u64(1)
	max_val := if bit_size == 64 { max_u64 } else { (u64(1) << u64(bit_size)) - u64(1) }
	basem1 := base - 1

	n := u64(0)
	for i in start_index..slen {
		c := s.str[i]

		// manage underscore inside the number
		if c == 95 { // `_`
			if i == start_index || i >= (slen - 1) {
				return ParseUintResult{value: u64(0), err: 1}
			}
			if s.str[i - 1] == 95 || s.str[i + 1] == 95 {
				return ParseUintResult{value: u64(0), err: 1}
			}
			continue
		}

		sub_count := 0

		// get the 0-9 digit
		c -= 48 // subtract the rune `0`

		// check if we are in the superior base rune interval [A..Z]
		if c >= 17 { // (65 - 48)
			sub_count++
			c -= 7 // subtract the `A` - `0` rune to obtain the value of the digit

			// check if we are in the superior base rune interval [a..z]
			if c >= 42 { // (97 - 7 - 48)
				sub_count++
				c -= 32 // subtract the `a` - `0` rune to obtain the value of the digit
			}
		}

		// check for digit over base
		if c > basem1 || (sub_count == 0 && c > 9) {
			return ParseUintResult{value: n, err: i + 1}
		}

		// check if we are in the cutoff zone
		if n >= cutoff {
			// n*base overflows
			return ParseUintResult{value: max_val, err: -3}
		}
		n *= u64(base)
		n1 := n + u64(c)
		if n1 < n || n1 > max_val {
			// n+v overflows
			return ParseUintResult{value: max_val, err: -3}
		}
		n = n1
	}
	return ParseUintResult{value: n, err: 0}
}

// common_parse_uint is called by parse_uint and allows the parsing to stop on non or invalid digit characters and
// return with an error.
fn common_parse_uint(s string, _base int, _bit_size int, error_on_non_digit bool, error_on_high_digit bool) !u64 {
	r := common_parse_uint2(s, _base, _bit_size)
	// TODO: error_on_non_digit and error_on_high_digit have no difference
	if r.err != 0 && (error_on_non_digit || error_on_high_digit) {
		match r.err {
			-1 {
				return error(__str_concat('common_parse_uint: wrong base for ', s, context.@allocator))
			}
			-2 {
				return error(__str_concat('common_parse_uint: wrong bit size for ', s, context.@allocator))
			}
			-3 {
				return error(__str_concat('common_parse_uint: integer overflow ', s, context.@allocator))
			}
			else {
				return error(__str_concat('common_parse_uint: syntax error ', s, context.@allocator))
			}
		}
	}
	return r.value
}

fn common_parse_int(_s string, base int, _bit_size int, error_on_non_digit bool, error_on_high_digit bool) !i64 {
	if _s.len == 0 {
		// return error('parse_int: syntax error ${s}')
		return i64(0)
	}
	bit_size := _bit_size
	if bit_size == 0 {
		bit_size = int_size
	}
	s := _s
	// Pick off leading sign.
	neg := false
	if s.str[0] == 43 { // `+`
		s = string{str: s.str + 1, len: s.len - 1}
	} else if s.str[0] == 45 { // `-`
		neg = true
		s = string{str: s.str + 1, len: s.len - 1}
	}

	// Convert unsigned and check range.
	un := common_parse_uint(s, base, bit_size, error_on_non_digit, error_on_high_digit)!
	if un == 0 {
		return i64(0)
	}
	// TODO: check should u64(bit_size-1) be size of int (32)?
	cutoff := u64(1) << u64(bit_size - 1)
	if !neg && un >= cutoff {
		// return error('parse_int: range error ${s0}')
		return i64(cutoff - u64(1))
	}
	if neg && un > cutoff {
		// return error('parse_int: range error ${s0}')
		return -i64(cutoff)
	}
	return if neg { -i64(un) } else { i64(un) }
}
