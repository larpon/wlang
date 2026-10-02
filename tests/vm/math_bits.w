//
// test suite for bits and bits math functions
//
$import math.bits

fn test_bits() {
	i := 0
	i1 := u64(0)

	//
	// --- LeadingZeros ---
	//

	// 8 bit
	i = 1
	for x in 0..8 {
		// C.printf("x:%02x lz: %d cmp: %d\n", i << x, bits.leading_zeros_8(i << x), 7-x)
		assert bits.leading_zeros_8(u8(u8(i) << x)) == 7 - x
	}
	assert bits.leading_zeros_8(0) == 8

	// 16 bit
	i = 1
	for x in 0..16 {
		// C.printf("x:%04x lz: %d cmp: %d\n", u16(i) << x, bits.leading_zeros_16(u16(i) << x), 15-x)
		assert bits.leading_zeros_16(u16(i) << x) == 15 - x
	}
	assert bits.leading_zeros_16(0) == 16

	// 32 bit
	i = 1
	for x in 0..32 {
		// C.printf("x:%08x lz: %d cmp: %d\n", u32(i) << x, bits.leading_zeros_32(u32(i) << x), 31-x)
		assert bits.leading_zeros_32(u32(i) << x) == 31 - x
	}
	assert bits.leading_zeros_32(0) == 32

	// 64 bit
	i = 1
	for x in 0..64 {
		// C.printf("x:%016llx lz: %llu cmp: %d\n", u64(i) << x, bits.leading_zeros_64(u64(i) << x), 63-x)
		assert bits.leading_zeros_64(u64(i) << x) == 63 - x
	}
	assert bits.leading_zeros_64(0) == 64

	//
	// --- TrailingZeros ---
	//

	// 8 bit
	i = 1
	for x in 0..8 {
		assert bits.trailing_zeros_8(u8(u8(i) << x)) == x
	}
	assert bits.trailing_zeros_8(0) == 8

	// 16 bit
	i = 1
	for x in 0..16 {
		assert bits.trailing_zeros_16(u16(i) << x) == x
	}
	assert bits.trailing_zeros_16(0) == 16

	// 32 bit
	i = 1
	for x in 0..32 {
		assert bits.trailing_zeros_32(u32(i) << x) == x
	}
	assert bits.trailing_zeros_32(0) == 32

	// 64 bit
	i = 1
	for x in 0..64 {
		assert bits.trailing_zeros_64(u64(i) << x) == x
	}
	assert bits.trailing_zeros_64(0) == 64

	//
	// --- ones_count ---
	//

	// 8 bit
	i = 0
	for x in 0..9 {
		// C.printf("x:%02x lz: %llu cmp: %d\n", u8(i), bits.ones_count_8(u8(i)), x)
		assert bits.ones_count_8(u8(i)) == x
		i = int(u32(i) << 1) + 1
	}
	assert bits.ones_count_8(0) == 0
	assert bits.ones_count_8(0xFF) == 8

	// 16 bit
	i = 0
	for x in 0..17 {
		// C.printf("x:%04x lz: %llu cmp: %d\n", u16(i), bits.ones_count_16(u16(i)), x)
		assert bits.ones_count_16(u16(i)) == x
		i = int(u32(i) << 1) + 1
	}
	assert bits.ones_count_16(0) == 0
	assert bits.ones_count_16(0xFFFF) == 16

	// 32 bit
	i = 0
	for x in 0..33 {
		// C.printf("x:%08x lz: %llu cmp: %d\n", u32(i), bits.ones_count_32(u32(i)), x)
		assert bits.ones_count_32(u32(i)) == x
		i = int(u32(i) << 1) + 1
	}
	assert bits.ones_count_32(0) == 0
	assert bits.ones_count_32(0xFFFF_FFFF) == 32

	// 64 bit
	i1 = 0
	for x in 0..65 {
		// C.printf("x:%016llx lz: %llu cmp: %d\n", u64(i1), bits.ones_count_64(u64(i1)), x)
		assert bits.ones_count_64(i1) == x
		i1 = (i1 << 1) + 1
	}
	assert bits.ones_count_64(0) == 0
	assert bits.ones_count_64(0xFFFF_FFFF_FFFF_FFFF) == 64

	//
	// --- rotate_left/right ---
	//
	assert bits.rotate_left_8(0x12, 4) == 0x21
	assert bits.rotate_left_16(0x1234, 8) == 0x3412
	assert bits.rotate_left_32(0x12345678, 16) == 0x56781234
	assert bits.rotate_left_64(0x1234567887654321, 32) == 0x8765432112345678

	//
	// --- reverse ---
	//

	// 8 bit
	i = 0
	for _ in 0..9 {
		rv := u8(0)
		bc := 0
		n := i
		for bc < 8 {
			rv = (rv << 1) | (u8(n) & 0x01)
			bc++
			n = n >> 1
		}
		// C.printf("x:%02x lz: %llu cmp: %d\n", u8(i), bits.reverse_8(u8(i)), rv)
		assert bits.reverse_8(u8(i)) == rv
		i = int(u32(i) << 1) + 1
	}

	// 16 bit
	i = 0
	for _ in 0..17 {
		rv := u16(0)
		bc := 0
		n := i
		for bc < 16 {
			rv = (rv << 1) | (u16(n) & 0x01)
			bc++
			n = n >> 1
		}
		// C.printf("x:%04x lz: %llu cmp: %d\n", u16(i), bits.reverse_16(u16(i)), rv)
		assert bits.reverse_16(u16(i)) == rv
		i = int(u32(i) << 1) + 1
	}

	// 32 bit
	i = 0
	for _ in 0..33 {
		rv := u32(0)
		bc := 0
		n := i
		for bc < 32 {
			rv = (rv << 1) | (u32(n) & 0x01)
			bc++
			n = n >> 1
		}
		// C.printf("x:%08x lz: %llu cmp: %d\n", u32(i), bits.reverse_32(u32(i)), rv)
		assert bits.reverse_32(u32(i)) == rv
		i = int(u32(i) << 1) + 1
	}

	// 64 bit
	i1 = 0
	for _ in 0..64 {
		rv := u64(0)
		bc := 0
		n := i1
		for bc < 64 {
			rv = (rv << 1) | (n & 0x01)
			bc++
			n = n >> 1
		}
		// C.printf("x:%016llx lz: %016llx cmp: %016llx\n", u64(i1), bits.reverse_64(u64(i1)), rv)
		assert bits.reverse_64(i1) == rv
		i1 = (i1 << 1) + 1
	}

	//
	// --- add ---
	//

	// 32 bit
	i = 1
	for x in 0..32 {
		v := u32(i) << x
		r_sum := bits.add_32(v, v, u32(0))
		sum := r_sum.sum
		carry := r_sum.carry_out
		// C.printf("x:%08x [%llu,%llu] %llu\n", u32(i) << x, sum, carry, u64(v) + u64(v))
		assert ((u64(carry) << 32) | u64(sum)) == u64(v) + u64(v)
	}
	r_sum_32t := bits.add_32(0x8000_0000, 0x8000_0000, u32(0))
	sum_32t := r_sum_32t.sum
	carry_32t := r_sum_32t.carry_out
	assert sum_32t == u32(0)
	assert carry_32t == u32(1)

	r_sum_32t = bits.add_32(0xFFFF_FFFF, 0xFFFF_FFFF, u32(1))
	sum_32t = r_sum_32t.sum
	carry_32t = r_sum_32t.carry_out
	assert sum_32t == 0xFFFF_FFFF
	assert carry_32t == u32(1)

	// 64 bit
	i = 1
	for x in 0..63 {
		v := u64(i) << x
		r_sum := bits.add_64(v, v, u64(0))
		sum := r_sum.sum
		carry := r_sum.carry_out
		// C.printf("x:%16x [%llu,%llu] %llu\n", u64(i) << x, sum, carry, u64(v >> 32) + u64(v >> 32))
		assert ((carry << 32) | sum) == v + v
	}
	r_sum_64t := bits.add_64(0x8000_0000_0000_0000, 0x8000_0000_0000_0000, u64(0))
	sum_64t := r_sum_64t.sum
	carry_64t := r_sum_64t.carry_out
	assert sum_64t == u64(0)
	assert carry_64t == u64(1)

	r_sum_64t = bits.add_64(0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFF, u64(1))
	sum_64t = r_sum_64t.sum
	carry_64t = r_sum_64t.carry_out
	assert sum_64t == 0xFFFF_FFFF_FFFF_FFFF
	assert carry_64t == u64(1)

	//
	// --- sub ---
	//

	// 32 bit
	i = 1
	for x in 1..32 {
		v0 := u32(i) << x
		v1 := v0 >> 1
		r_diff := bits.sub_32(v0, v1, u32(0))
		diff := r_diff.diff
		borrow_out := r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n", u32(i) << x, diff, borrow_out, v0 - v1)
		assert diff == v1

		r_diff = bits.sub_32(v0, v1, u32(1))
		diff = r_diff.diff
		borrow_out = r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n", u32(i) << x, diff, borrow_out, v0 - v1)
		assert diff == (v1 - 1)
		assert borrow_out == u32(0)

		r_diff = bits.sub_32(v1, v0, u32(1))
		diff = r_diff.diff
		borrow_out = r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n", u32(i) << x, diff, borrow_out, v1 - v0)
		assert borrow_out == u32(1)
	}

	// 64 bit
	i = 1
	for x in 1..64 {
		v0 := u64(i) << x
		v1 := v0 >> 1
		r_diff := bits.sub_64(v0, v1, u64(0))
		diff := r_diff.diff
		borrow_out := r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n", u64(i) << x, diff, borrow_out, v0 - v1)
		assert diff == v1

		r_diff = bits.sub_64(v0, v1, u64(1))
		diff = r_diff.diff
		borrow_out = r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n", u64(i) << x, diff, borrow_out, v0 - v1)
		assert diff == (v1 - 1)
		assert borrow_out == u64(0)

		r_diff = bits.sub_64(v1, v0, u64(1))
		diff = r_diff.diff
		borrow_out = r_diff.borrow_out
		// C.printf("x:%08x [%llu,%llu] %08x\n",u64(i) << x, diff, borrow_out, v1 - v0)
		assert borrow_out == u64(1)
	}

	//
	// --- mul ---
	//

	// 32 bit
	i = 1
	for x in 0..32 {
		v0 := u32(i) << x
		v1 := v0 - 1
		r_hi := bits.mul_32(v0, v1)
		hi := r_hi.hi
		lo := r_hi.lo
		assert (u64(hi) << 32) | (u64(lo)) == u64(v0) * u64(v1)
		v2 := u32(x)
		r_h := bits.mul_add_32(v0, v1, v2)
		h := r_h.hi
		l := r_h.lo
		assert (u64(h) << 32) | (u64(l)) == u64(v0) * u64(v1) + u64(v2)
	}

	// 64 bit
	i = 1
	for x in 0..64 {
		v0 := u64(i) << x
		v1 := v0 - 1
		r_hi := bits.mul_64(v0, v1)
		hi := r_hi.hi
		lo := r_hi.lo
		// C.printf("v0: %llu v1: %llu [%llu,%llu] tt: %llu\n", v0, v1, hi, lo, (v0 >> 32) * (v1 >> 32))
		assert (hi & 0xFFFF_FFFF_0000_0000) == (((v0 >> 32) * (v1 >> 32)) & 0xFFFF_FFFF_0000_0000)
		assert (lo & 0x0000_0000_FFFF_FFFF) == (((v0 & 0x0000_0000_FFFF_FFFF) * (v1 & 0x0000_0000_FFFF_FFFF)) & 0x0000_0000_FFFF_FFFF)
		v2 := u64(x)
		r_h := bits.mul_add_64(v0, v1, v2)
		h := r_h.hi
		l := r_h.lo
		assert (h & 0xFFFF_FFFF_0000_0000) == (((v0 >> 32) * (v1 >> 32)) & 0xFFFF_FFFF_0000_0000)
		assert (l & 0x0000_0000_FFFF_FFFF) == (((v0 & 0x0000_0000_FFFF_FFFF) * (v1 & 0x0000_0000_FFFF_FFFF) + v2) & 0x0000_0000_FFFF_FFFF)
	}

	//
	// --- div ---
	//

	// 32 bit
	i = 1
	for x in 0..31 {
		hi := u32(i) << x
		lo := hi - 1
		y := u32(3) << x
		r_quo := bits.div_32(hi, lo, y)
		quo := r_quo.quo
		rem := r_quo.rem
		// C.printf("[%08x_%08x] %08x (%08x,%08x)\n", hi, lo, y, quo, rem)
		tst := ((u64(hi) << 32) | u64(lo))
		assert quo == (tst / u64(y))
		assert rem == (tst % u64(y))
		assert rem == bits.rem_32(hi, lo, y)
	}

	// 64 bit
	i = 1
	for x in 0..62 {
		hi := u64(i) << x
		lo := u64(2) // hi - 1
		y := u64(0x4000_0000_0000_0000)
		r_quo := bits.div_64(hi, lo, y)
		quo := r_quo.quo
		rem := r_quo.rem
		// C.printf("[%016llx_%016llx] %016llx (%016llx,%016llx)\n", hi, lo, y, quo, rem)
		assert quo == u64(2) << (x + 1)
		r_rem1 := bits.div_64(hi % y, lo, y)
		rem1 := r_rem1.rem
		assert rem == rem1
		assert rem == bits.rem_64(hi, lo, y)
	}
}

fn test_div_64_edge_cases() {
	r_qq := bits.div_64(10, 12, 11)
	qq := r_qq.quo
	rr := r_qq.rem
	assert qq == 16769767339735956015
	assert rr == 7
	r_q := bits.div_64(0, 23, 10000000000000000000)
	q := r_q.quo
	r := r_q.rem
	assert q == 0
	assert r == 23
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_bits()
	test_div_64_edge_cases()
}
