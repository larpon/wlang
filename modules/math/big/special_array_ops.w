// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// Parts ported from V's module see examples/ports/v/LICENSE

$import mem
$import strings

fn shrink_tail_zeros(a []u64) {
	alen := a.len
	for alen > 0 && a[alen - 1] == 0 {
		alen--
	}
	a.len = alen
}

fn (i &Integer) shrink_tail_zeros() {
	alen := i.digits.len
	for alen > 0 && i.digits[alen - 1] == 0 {
		alen--
	}
	i.digits.len = alen
}

// debug_u64_str output a `[]u64`
fn debug_u64_str(a []u64) string {
	sb := strings.new_builder(30)
	sb.write_string('[')
	first := true
	for i in 0..a.len {
		if !first {
			sb.write_string(', ')
		}
		sb.write_string('0x${a[i].hex():016}')
		first = false
	}
	sb.write_string(']')
	return sb.clone(context.@allocator)
}

// debug_u32_str for 32bit bignum test only, convert a `[]u64` to `[]u32`.
fn debug_u32_str(a []u64) string {
	b := []u32{cap: a.len * 2}
	curr_u32 := u32(0)
	bits_collected := 0
	for w in a {
		for i in 0..digit_bits {
			bit := (w >> i) & 1
			curr_u32 |= u32(bit) << bits_collected
			bits_collected++
			if bits_collected == 32 {
				b << curr_u32
				curr_u32 = 0
				bits_collected = 0
			}
		}
	}
	if bits_collected > 0 {
		b << curr_u32
	}

	blen := b.len
	for blen > 0 && b[blen - 1] == 0 {
		blen--
	}
	b.len = blen
	sb := strings.new_builder(30)
	sb.write_string('[')
	first := true
	for i in 0..b.len {
		if !first {
			sb.write_string(', ')
		}
		sb.write_string('0x${b[i].hex():08}')
		first = false
	}
	sb.write_string(']')
	return sb.clone(context.@allocator)
}

fn found_multiplication_base_case(operand_a []u64, operand_b []u64, storage []u64) bool {
	// base case necessary to end recursion
	if operand_a.len == 0 || operand_b.len == 0 {
		storage.clear()
		return true
	}

	if operand_a.len < operand_b.len {
		multiply_digit_array(operand_b, operand_a, storage)
		return true
	}

	if operand_b.len == 1 {
		multiply_array_by_digit(operand_a, operand_b[0], storage)
		return true
	}
	return false
}

// karatsuba algorithm for multiplication
// possible optimisations:
// - transform one or all the recurrences in loops
fn karatsuba_multiply_digit_array(operand_a []u64, operand_b []u64, storage []u64) {
	if found_multiplication_base_case(operand_a, operand_b, storage) {
		return
	}

	// thanks to the base cases we can pass zero-length arrays to the mult func
	half := imax(operand_a.len, operand_b.len) / 2
	// NOTE: W has no `[..]` slices, `slice_of` shares the memory like V's `unsafe { operand_a[0..half] }`
	a_l := slice_of(operand_a, 0, half)
	a_h := slice_of(operand_a, half, operand_a.len)
	b_l := []u64{}
	b_h := []u64{}
	if half <= operand_b.len {
		b_l = slice_of(operand_b, 0, half)
		b_h = slice_of(operand_b, half, operand_b.len)
	} else {
		b_l = slice_of(operand_b, 0, operand_b.len)
		// b_h = []u64{}
	}
	shrink_tail_zeros(a_l)
	shrink_tail_zeros(a_h)
	shrink_tail_zeros(b_l)
	shrink_tail_zeros(b_h)

	// use storage for p_1 to avoid allocation and copy later
	multiply_digit_array(a_h, b_h, storage)

	p_3 := []u64{len: a_l.len + b_l.len + 1}
	multiply_digit_array(a_l, b_l, p_3)

	tmp_1 := []u64{len: imax(a_h.len, a_l.len) + 1}
	tmp_2 := []u64{len: imax(b_h.len, b_l.len) + 1}
	add_digit_array(a_h, a_l, tmp_1)
	add_digit_array(b_h, b_l, tmp_2)

	p_2 := []u64{len: operand_a.len + operand_b.len + 1}
	multiply_digit_array(tmp_1, tmp_2, p_2)
	subtract_in_place(p_2, storage) // p_1
	subtract_in_place(p_2, p_3)

	// return p_1.left_shift(2 * u32(half * 32)) + p_2.left_shift(u32(half * 32)) + p_3
	left_shift_digits_in_place(storage, 2 * half)
	left_shift_digits_in_place(p_2, half)
	add_in_place(storage, p_2)
	add_in_place(storage, p_3)

	shrink_tail_zeros(storage)
}

// all_zero returns `true` if every digit of `a` is 0.
// NOTE: W has no `array.all()`, `all_zero(a)` is V's `a.all(it == 0)`
fn all_zero(a []u64) bool {
	for i in 0..a.len {
		if a[i] != 0 {
			return false
		}
	}
	return true
}

// TODO: the manualfree tag here is a workaround for compilation with -autofree. Remove it, when the -autofree bug is fixed.
fn toom3_multiply_digit_array(operand_a []u64, operand_b []u64, storage []u64) {
	if found_multiplication_base_case(operand_a, operand_b, storage) {
		return
	}

	// After the base case, we have operand_a as the larger integer in terms of digit length

	// k is the length (in u64 digits) of the lower order slices
	k := (operand_a.len + 2) / 3
	k2 := 2 * k

	// The pieces of the calculation need to be worked on as proper big.Integers
	// because the intermediate results can be negative. After recombination, the
	// final result will be positive.

	// Slices of a and b
	// NOTE: W has no `[..]` slices, `slice_of` shares the memory like V's `unsafe { operand_a[..k] }`
	a0 := Integer{
		digits: slice_of(operand_a, 0, k)
		signum: if all_zero(slice_of(operand_a, 0, k)) {
			0
		} else {
			1
		}
	}
	a0.shrink_tail_zeros()
	a1 := Integer{
		digits: slice_of(operand_a, k, k2)
		signum: if all_zero(slice_of(operand_a, k, k2)) {
			0
		} else {
			1
		}
	}
	a1.shrink_tail_zeros()
	a2 := Integer{
		digits: slice_of(operand_a, k2, operand_a.len)
		signum: 1
	}

	// Zero arrays by default
	b0 := zero_int.clone()
	b1 := zero_int.clone()
	b2 := zero_int.clone()

	if operand_b.len < k {
		b0 = Integer{
			digits: slice_of(operand_b, 0, operand_b.len)
			signum: 1
		}
	} else if operand_b.len < k2 {
		if !all_zero(slice_of(operand_b, 0, k)) {
			b0 = Integer{
				digits: slice_of(operand_b, 0, k).clone()
				signum: 1
			}
		}
		b0.shrink_tail_zeros()
		b1 = Integer{
			digits: slice_of(operand_b, k, operand_b.len).clone()
			signum: 1
		}
	} else {
		if !all_zero(slice_of(operand_b, 0, k)) {
			b0 = Integer{
				digits: slice_of(operand_b, 0, k).clone()
				signum: 1
			}
		}
		b0.shrink_tail_zeros()
		if !all_zero(slice_of(operand_b, k, k2)) {
			b1 = Integer{
				digits: slice_of(operand_b, k, k2).clone()
				signum: 1
			}
		}
		b1.shrink_tail_zeros()
		b2 = Integer{
			digits: slice_of(operand_b, k2, operand_b.len).clone()
			signum: 1
		}
	}

	// https://en.wikipedia.org/wiki/Toom%E2%80%93Cook_multiplication#Details
	// DOI: 10.1007/978-3-540-73074-3_10

	p0 := a0.mul(b0)
	ptemp := a2.plus(a0)
	qtemp := b2.plus(b0)
	vm1 := (ptemp.minus(a1)).mul(qtemp.minus(b1))
	ptemp = ptemp.plus(a1)
	qtemp = qtemp.plus(b1)
	p1 := ptemp.mul(qtemp)
	p2 := ((ptemp.plus(a2)).left_shift(1).minus(a0)).mul((qtemp.plus(b2)).left_shift(1).minus(b0))
	pinf := a2.mul(b2)

	t2 := (p2.minus(vm1)).div_mod_internal(three_int).quotient
	tm1 := (p1.minus(vm1)).right_shift(1)
	t1 := p1.minus(p0)
	t2 = (t2.minus(t1)).right_shift(1)
	t1 = (t1.minus(tm1).minus(pinf))
	t2 = t2.minus(pinf.left_shift(1))
	tm1 = tm1.minus(t2)

	// shift amount
	s := u32(k) * digit_bits

	result := (((pinf.left_shift(s).plus(t2)).left_shift(s).plus(t1)).left_shift(s).plus(tm1)).left_shift(s).plus(p0)

	// TODO: a new array assigned to the `storage` parameter does not reach the caller in the VM,
	// digits are copied into it instead of V's `storage = result.digits.clone()`
	storage.clear()
	for d in result.digits {
		storage << d
	}
}

fn pow2(k int) Integer {
	ret := []u64{len: (k / digit_bits) + 1}
	bit_set(ret, k)
	return Integer{
		signum: 1
		digits: ret
	}
}

// optimized left shift in place. amount must be positive
fn left_shift_digits_in_place(a []u64, amount int) {
	// this is actual in builtin/array.v, prepend_many (private fn)
	// x := []u64{ len : amount }
	// a.prepend_many(&x[0], amount)
	old_len := a.len
	elem_size := a.elem_size
	// NOTE: W has no `array.grow_len()`
	a.ensure_cap(old_len + amount)
	a.len = old_len + amount
	sptr := &u8(a.data)
	dptr := &u8(a.data) + u64(amount) * u64(elem_size)
	mem.memmove(dptr, sptr, isize(u64(old_len) * u64(elem_size)))
	mem.memset(sptr, 0, isize(u64(amount) * u64(elem_size)))
}

// optimized right shift in place. amount must be positive
fn right_shift_digits_in_place(a []u64, amount int) {
	// NOTE: W has no `array.drop()`
	a.delete_many(0, amount)
}

// operand b can be greater than operand a
// the capacity of both array is supposed to be sufficient
fn add_in_place(a []u64, b []u64) {
	len_a := a.len
	len_b := b.len
	max := imax(len_a, len_b)
	min := imin(len_a, len_b)
	carry := u64(0)
	for index in 0..min {
		partial := carry + a[index] + b[index]
		a[index] = u64(partial) & max_digit
		carry = u64(partial >> digit_bits)
	}
	if len_a >= len_b {
		for index in min..max {
			partial := carry + a[index]
			a[index] = u64(partial) & max_digit
			carry = u64(partial >> digit_bits)
		}
	} else {
		for index in min..max {
			partial := carry + b[index]
			a << (u64(partial) & max_digit)
			carry = u64(partial >> digit_bits)
		}
	}
	if carry > 0 {
		a << carry
	}
}

// a := a - b supposed a >= b
fn subtract_in_place(a []u64, b []u64) {
	len_a := a.len
	len_b := b.len
	max := imax(len_a, len_b)
	min := imin(len_a, len_b)

	borrow := false
	for index in 0..min {
		a_digit := a[index]
		b_digit := b[index] + if borrow { u64(1) } else { u64(0) }
		borrow = a_digit < b_digit
		if borrow {
			a_digit = a_digit | (u64(1) << digit_bits)
		}
		a[index] = a_digit - b_digit
	}

	if len_a >= len_b {
		for index in min..max {
			a_digit := a[index]
			b_digit := if borrow { u64(1) } else { u64(0) }
			borrow = a_digit < b_digit
			if borrow {
				a_digit = a_digit | (u64(1) << digit_bits)
			}
			a[index] = a_digit - b_digit
		}
	} else { // if len.b > len.a return zero
		a.clear()
	}
}
