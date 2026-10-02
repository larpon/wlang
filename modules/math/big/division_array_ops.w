// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import math.bits

// help routines for cleaner code but inline for performance
// quicker than BitField.set_bit
fn bit_set(a []u64, n int) {
	byte_offset := n / digit_bits
	mask := u64(1) << u32(n % digit_bits)
	$if @d.debug {
		assert a.len >= byte_offset
	}
	a[byte_offset] |= mask
}

fn knuth_divide_array_by_array(operand_a []u64, operand_b []u64, quotient []u64, remainder []u64) {
	m := operand_a.len - operand_b.len
	n := operand_b.len
	u := []u64{len: operand_a.len + 1}
	v := []u64{len: n}
	// NOTE: W has no `array.last()`
	leading_zeros := bits.leading_zeros_64(operand_b[operand_b.len - 1]) - (64 - digit_bits)

	if leading_zeros > 0 {
		carry := u64(0)
		amount := digit_bits - leading_zeros
		for i in 0..operand_a.len {
			temp := (operand_a[i] << leading_zeros) | carry
			u[i] = temp & max_digit
			carry = operand_a[i] >> amount
		}
		u[operand_a.len] = carry
		carry = 0
		for i in 0..operand_b.len {
			temp := (operand_b[i] << leading_zeros) | carry
			v[i] = temp & max_digit
			carry = operand_b[i] >> amount
		}
	} else {
		for i in 0..operand_a.len {
			u[i] = operand_a[i]
		}
		for i in 0..operand_b.len {
			v[i] = operand_b[i]
		}
	}

	// TODO: W has no `array.trim()`, and a new array assigned to the `remainder` parameter does not reach
	// caller in the VM, V's `remainder = []u64{len: n + 1}` zero fills it
	if remainder.len >= (n + 1) {
		remainder.len = n + 1
	} else {
		remainder.clear()
		for _ in 0..n + 1 {
			remainder << u64(0)
		}
	}

	v_n_1 := v[n - 1]
	v_n_2 := v[n - 2]
	for j := m; j >= 0; j-- {
		u_j_n := u[j + n]
		u_j_n_1 := u[j + n - 1]
		u_j_n_2 := u[j + n - 2]

		qr := bits.div_64(u_j_n >> (64 - digit_bits), (u_j_n << digit_bits) | u_j_n_1, v_n_1)
		qhat := qr.quo
		rhat := qr.rem
		x := bits.mul_64(qhat, v_n_2)
		x1 := x.hi
		x2 := x.lo
		x2 = x2 & max_digit
		x1 = (x1 << (64 - digit_bits)) | (x2 >> digit_bits)
		for greater_than(x1, x2, rhat, u_j_n_2) {
			qhat--
			prev := rhat
			rhat += v_n_1
			if rhat < prev {
				break
			}
			x = bits.mul_64(qhat, v_n_2)
			x1 = x.hi
			x2 = x.lo
			x2 = x2 & max_digit
			x1 = (x1 << (64 - digit_bits)) | (x2 >> digit_bits)
		}
		carry := u64(0)
		for i in 0..n {
			hl := bits.mul_add_64(v[i], qhat, carry)
			hi := hl.hi
			lo := hl.lo
			remainder[i] = lo & max_digit
			carry = (hi << (64 - digit_bits)) | (lo >> digit_bits)
		}
		remainder[n] = carry

		borrow := u64(0)
		for i in 0..n + 1 {
			result := u[j + i] - remainder[i] - borrow
			u[j + i] = result & max_digit
			borrow = (result >> digit_bits) & 1
		}
		if borrow == 1 {
			qhat--
			carry = u64(0)
			for i in 0..n {
				sum := u[j + i] + v[i] + carry
				u[j + i] = sum & max_digit
				carry = sum >> digit_bits
			}
		}
		quotient[j] = qhat
	}

	// NOTE: W has no `array.delete_last()`
	remainder.len = remainder.len - 1
	if leading_zeros > 0 {
		carry := u64(0)
		max_leading_digit := (u64(1) << leading_zeros) - 1
		for i := n - 1; i >= 0; i-- {
			current_limb := u[i]
			remainder[i] = (current_limb >> leading_zeros) | carry
			carry = (current_limb & max_leading_digit) << (digit_bits - leading_zeros)
		}
	} else {
		for i in 0..n {
			remainder[i] = u[i]
		}
	}
	shrink_tail_zeros(quotient)
	shrink_tail_zeros(remainder)
}

fn greater_than(x1 u64, x2 u64, y1 u64, y2 u64) bool {
	return x1 > y1 || (x1 == y1 && x2 > y2)
}
