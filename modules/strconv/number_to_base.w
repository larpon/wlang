// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem

base_digits :: '0123456789abcdefghijklmnopqrstuvwxyz'

// format_int returns the string representation of the number n in base `radix`
// for digit values > 10, this function uses the small latin leters a-z.
pub fn format_int(n i64, radix int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if radix < 2 || radix > 36 {
		panic('invalid radix, it should be => 2 and <= 36, actual: ${radix}')
	}
	if n == 0 {
		return '0'.clone(alloc)
	}
	n_copy := n
	have_minus := false
	if n < 0 {
		have_minus = true
		n_copy = -n_copy
	}
	res := ''
	for n_copy != 0 {
		tmp_0 :: res
		bdx :: int(n_copy % radix)
		// NOTE: `builtin` imports `strconv`, `u8.ascii_str()`'s return type is not known yet, hence the type hint
		tmp_1 :string= base_digits[bdx].ascii_str(alloc)
		res = '${tmp_1}${res}'@(alloc)
		if tmp_0.len > 0 {
			alloc.free(tmp_0.str)
		}
		alloc.free(tmp_1.str)
		// res = base_digits[n_copy % radix].ascii_str() + res
		n_copy /= radix
	}
	if have_minus {
		final_res :: '-${res}'@(alloc)
		alloc.free(res.str)
		return final_res
	}
	return res
}

// format_uint returns the string representation of the number n in base `radix`
// for digit values > 10, this function uses the small latin leters a-z.
pub fn format_uint(n u64, radix int, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if radix < 2 || radix > 36 {
		panic('invalid radix, it should be => 2 and <= 36, actual: ${radix}')
	}
	if n == 0 {
		return '0'.clone(alloc)
	}
	n_copy := n
	res := ''
	uradix :: u64(radix)
	for n_copy != 0 {
		tmp_0 :: res
		tmp_1 :string= base_digits[n_copy % uradix].ascii_str(alloc)
		res = '${tmp_1}${res}'@(alloc)
		if tmp_0.len > 0 {
			alloc.free(tmp_0.str)
		}
		alloc.free(tmp_1.str)
		// res = base_digits[n_copy % uradix].ascii_str() + res
		n_copy /= uradix
	}
	return res
}
