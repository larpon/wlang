$import crypto.rand
$import math.big

fn test_int_below() {
	max := big.integer_from_int(1000)
	for _ in 0..50 {
		value :: rand.int_below(max) or { panic(err.msg()) }
		assert value < max
		assert value.signum >= 0
	}
	zero_failed := false
	rand.int_below(big.zero_int) or { zero_failed = true }
	assert zero_failed
}

fn test_prime() {
	for bits in [16, 17, 64, 128] {
		p :: rand.prime(bits) or { panic(err.msg()) }
		assert p.bit_len() == bits
		assert p.get_bit(u32(bits - 2))
		assert p.is_odd()
		assert p.is_prime()
	}
	small_failed := false
	rand.prime(8) or { small_failed = true }
	assert small_failed
}
