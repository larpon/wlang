// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import math.bits

// NOTE: W arrays are references, V's `mut sum []u64` parameters are `sum []u64`

// Compares the magnitude of the two unsigned integers represented the given
// digit arrays. Returns -1 if a < b, 0 if a == b and +1 if a > b. Here
// a is operand_a and b is operand_b (for brevity).
fn compare_digit_array(operand_a []u64, operand_b []u64) int {
	a_len :: operand_a.len
	b_len :: operand_b.len
	if a_len != b_len {
		return if a_len < b_len { -1 } else { 1 }
	}
	// They have the same number of digits now
	// Go from the most significant digit to the least significant one
	for index := a_len - 1; index >= 0; index-- {
		a_digit :: operand_a[index]
		b_digit :: operand_b[index]
		if a_digit != b_digit {
			return if a_digit < b_digit { -1 } else { 1 }
		}
	}
	return 0
}

// Add the digits in operand_a and operand_b and stores the result in sum.
// This function does not perform any allocation and assumes that the storage is
// large enough. It may affect the last element, based on the presence of a carry
fn add_digit_array(operand_a []u64, operand_b []u64, sum &[]u64) {
	// Zero length cases
	if operand_a.len == 0 {
		for index in 0..operand_b.len {
			sum[index] = operand_b[index]
		}
		shrink_tail_zeros(sum)
		return
	}
	if operand_b.len == 0 {
		for index in 0..operand_a.len {
			sum[index] = operand_a[index]
		}
		shrink_tail_zeros(sum)
		return
	}

	// NOTE: W has no multiple values, V's `mut a, mut b := if ... { operand_a, operand_b } else { ... }`
	a :: if operand_a.len >= operand_b.len { operand_a } else { operand_b }
	b :: if operand_a.len >= operand_b.len { operand_b } else { operand_a }
	carry := u64(0)
	for index in 0..b.len {
		partial := carry + a[index] + b[index]
		sum[index] = partial & max_digit
		carry = partial >> digit_bits
	}

	for index in b.len..a.len {
		partial :: carry + a[index]
		sum[index] = partial & max_digit
		carry = partial >> digit_bits
	}

	sum[a.len] = carry
	shrink_tail_zeros(sum)
}

// Subtracts operand_b from operand_a and stores the difference in storage.
// It assumes operand_a contains the larger "integer" and that storage is
// the same size as operand_a and is 0
fn subtract_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	// Zero length cases
	if operand_a.len == 0 {
		// nothing to subtract from
		return
	}
	if operand_b.len == 0 {
		// nothing to subtract
		for index in 0..operand_a.len {
			storage[index] = operand_a[index]
		}
		return
	}

	borrow := u64(0)
	for index in 0..operand_b.len {
		a :: operand_a[index]
		b :: operand_b[index] + borrow
		diff := a - b
		borrow = (diff >> digit_bits) & 1
		storage[index] = diff + (borrow << digit_bits)
	}
	for index in operand_b.len..operand_a.len {
		diff :: operand_a[index] - borrow
		borrow = (diff >> digit_bits) & 1
		storage[index] = diff + (borrow << digit_bits)
	}

	shrink_tail_zeros(storage)
}

karatsuba_multiplication_limit :: 70

toom3_multiplication_limit :: 360

@[inline]
fn multiply_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	max_len :: if operand_a.len >= operand_b.len {
		operand_a.len
	} else {
		operand_b.len
	}
	if max_len >= toom3_multiplication_limit {
		toom3_multiply_digit_array(operand_a, operand_b, storage)
	} else if max_len >= karatsuba_multiplication_limit {
		karatsuba_multiply_digit_array(operand_a, operand_b, storage)
	} else {
		simple_multiply_digit_array(operand_a, operand_b, storage)
	}
}

// Multiplies the unsigned (non-negative) integers represented in a and b and the product is
// stored in storage. It assumes that storage has length equal to the sum of lengths
// of a and b. Length refers to length of array, that is, digit count.
fn simple_multiply_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	for b_index in 0..operand_b.len {
		hi := u64(0)
		lo := u64(0)
		for a_index in 0..operand_a.len {
			hl :: bits.mul_add_64(operand_a[a_index], operand_b[b_index], storage[a_index + b_index] + hi)
			hi = hl.hi
			lo = hl.lo
			storage[a_index + b_index] = lo & max_digit
			hi = (hi << (64 - digit_bits)) | (lo >> digit_bits)
		}
		if hi != 0 {
			storage[b_index + operand_a.len] = hi
		}
	}
	shrink_tail_zeros(storage)
}

// Stores the product of the unsigned (non-negative) integer represented in a and the digit in value
// in the storage array. It assumes storage is pre-initialised and populated with 0's
fn multiply_array_by_digit(operand_a []u64, value u64, storage &[]u64) {
	if value == 0 {
		storage.clear()
		return
	}
	if value == 1 {
		for index in 0..operand_a.len {
			storage[index] = operand_a[index]
		}
		shrink_tail_zeros(storage)
		return
	}
	hi := u64(0)
	lo := u64(0)
	for index in 0..operand_a.len {
		hl :: bits.mul_add_64(operand_a[index], value, hi)
		hi = hl.hi
		lo = hl.lo
		storage[index] = lo & max_digit
		hi = hi << (64 - digit_bits) + (lo >> digit_bits)
	}

	if hi > 0 {
		storage[operand_a.len] = hi
	}
	shrink_tail_zeros(storage)
}

// Divides the non-negative integer in a by non-negative integer b and store the two results
// in quotient and remainder respectively. It is different from the rest of the functions
// because it assumes that quotient and remainder are empty zero length arrays. They can be
// made to have appropriate capacity though
fn divide_digit_array(operand_a []u64, operand_b []u64, quotient &[]u64, remainder &[]u64) {
	cmp_result :: compare_digit_array(operand_a, operand_b)
	// a == b => q, r = 1, 0
	if cmp_result == 0 {
		quotient[0] = 1
		remainder.clear()
		return
	}

	// a < b => q, r = 0, a
	if cmp_result < 0 {
		quotient.clear()
		for i in 0..operand_a.len {
			remainder[i] = operand_a[i]
		}
		return
	}
	if operand_b.len == 1 {
		divide_array_by_digit(operand_a, operand_b[0], quotient, remainder)
	} else {
		divide_array_by_array(operand_a, operand_b, quotient, remainder)
	}
}

// Performs division on the non-negative dividend in a by the single digit divisor b. It assumes
// quotient and remainder are empty zero length arrays without previous allocation
fn divide_array_by_digit(operand_a []u64, divisor u64, quotient &[]u64, remainder &[]u64) {
	if operand_a.len == 1 {
		// 1 digit for both dividend and divisor
		dividend :: operand_a[0]
		q :: dividend / divisor
		quotient[0] = q

		rem := dividend % divisor
		remainder[0] = rem

		shrink_tail_zeros(quotient)
		shrink_tail_zeros(remainder)
		return
	}
	// Dividend has more digits
	rem := u64(0)
	quo := u64(0)

	// Perform division step by step
	for index := operand_a.len - 1; index >= 0; index-- {
		hi := rem >> (64 - digit_bits)
		lo := rem << digit_bits | operand_a[index]
		qr :: bits.div_64(hi, lo, divisor)
		quo = qr.quo
		rem = qr.rem
		quotient[index] = quo & max_digit
	}

	// Remove leading zeros from quotient
	shrink_tail_zeros(quotient)
	remainder[0] = rem
	shrink_tail_zeros(remainder)
}

@[inline]
fn divide_array_by_array(operand_a []u64, operand_b []u64, quotient &[]u64, remainder &[]u64) {
	knuth_divide_array_by_array(operand_a, operand_b, quotient, remainder)
}

// Shifts the contents of the original array by the given amount of bits to the left.
// This function assumes that the amount is less than `digit_bits`. The storage is expected to
// allocated with zeroes.
fn shift_digits_left(original []u64, amount u32, storage &[]u64) {
	leftover := u64(0)
	offset := digit_bits - amount
	for index in 0..original.len {
		value :: (leftover | (original[index] << amount)) & max_digit
		// NOTE: W does not cast `-1` to `u64`, `~u64(0)` is V's `u64(-1)`
		leftover = (original[index] & (~u64(0) << offset)) >> offset
		storage[index] = value
	}
	if leftover != 0 {
		storage << leftover
	}
}

// Shifts the contents of the original array by the given amount of bits to the right.
// This function assumes that the amount is less than `digit_bits`. The storage is expected to
// be allocated with zeroes.
fn shift_digits_right(original []u64, amount u32, storage &[]u64) {
	moveover := u64(0)
	mask := (u64(1) << amount) - 1
	offset := digit_bits - amount
	for index := original.len - 1; index >= 0; index-- {
		value :: (moveover << offset) | (original[index] >> amount)
		moveover = original[index] & mask
		storage[index] = value
	}
	shrink_tail_zeros(storage)
}

fn bitwise_or_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	// NOTE: W has no multiple values, V's `lower, upper, bigger := if ... { ... } else { ... }`
	lower :: if operand_a.len < operand_b.len { operand_a.len } else { operand_b.len }
	upper :: if operand_a.len < operand_b.len { operand_b.len } else { operand_a.len }
	bigger :: if operand_a.len < operand_b.len { operand_b } else { operand_a }
	for index in 0..lower {
		storage[index] = operand_a[index] | operand_b[index]
	}
	for index in lower..upper {
		storage[index] = bigger[index]
	}
	shrink_tail_zeros(storage)
}

fn bitwise_and_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	lower :: imin(operand_a.len, operand_b.len)
	for index in 0..lower {
		storage[index] = operand_a[index] & operand_b[index]
	}
	shrink_tail_zeros(storage)
}

fn bitwise_xor_digit_array(operand_a []u64, operand_b []u64, storage &[]u64) {
	// NOTE: W has no multiple values, V's `lower, upper, bigger := if ... { ... } else { ... }`
	lower :: if operand_a.len < operand_b.len { operand_a.len } else { operand_b.len }
	upper :: if operand_a.len < operand_b.len { operand_b.len } else { operand_a.len }
	bigger :: if operand_a.len < operand_b.len { operand_b } else { operand_a }
	for index in 0..lower {
		storage[index] = operand_a[index] ^ operand_b[index]
	}
	for index in lower..upper {
		storage[index] = bigger[index]
	}
	shrink_tail_zeros(storage)
}

fn bitwise_not_digit_array(original []u64, storage &[]u64) {
	for index in 0..original.len {
		storage[index] = (~original[index]) & max_digit
	}
	shrink_tail_zeros(storage)
}
