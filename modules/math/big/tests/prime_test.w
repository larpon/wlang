$import math.big

fn int_of(hex string) big.Integer {
	return big.integer_from_radix(hex, 16) or { panic('bad hex ${hex}') }
}

fn bases(values ...int) []big.Integer {
	res := []big.Integer{}
	for v in values {
		res << big.integer_from_int(v)
	}
	return res
}

fn test_mod_small() {
	x := int_of('123456789abcdef0123456789abcdef0123456789')
	for divisor in [u32(3), 7, 251, 65521, 1000000007] {
		want :: x.mod(big.integer_from_i64(i64(divisor))).int()
		assert x.mod_small(divisor) == u32(want), 'divisor ${divisor}'
	}
	assert big.zero_int.mod_small(7) == 0
	assert x.neg().mod_small(7) == x.mod_small(7)
}

fn test_small_numbers() {
	all := bases(2, 3, 5, 7, 11)
	for p in [2, 3, 5, 97, 251, 257, 65537, 1000003] {
		assert big.integer_from_int(p).is_probable_prime(all)!, 'prime ${p}'
	}
	for c in [0, 1, 4, 9, 255, 1000001, 65535] {
		assert !big.integer_from_int(c).is_probable_prime(all)!, 'composite ${c}'
	}
	assert !big.integer_from_int(-7).is_probable_prime(all)!
}

fn test_pseudoprimes() {
	// 3825123056546413051 = 149491 * 747451 * 34233211 is a strong pseudoprime to all prime bases up to 31
	spsp := big.integer_from_i64(3825123056546413051)
	assert spsp.is_probable_prime(bases(2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31))!
	assert !spsp.is_probable_prime(bases(2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37))!
	// Carmichael numbers
	for c in [561, 1105, 1729, 41041, 825265] {
		assert !big.integer_from_int(c).is_probable_prime(bases(2, 3, 5))!, 'carmichael ${c}'
	}
}

fn test_large_numbers() {
	all := bases(2, 3, 5, 7, 11, 13)
	// 2^127 - 1 and 2^89 - 1 are Mersenne primes
	assert big.one_int.left_shift(127).minus(big.one_int).is_probable_prime(all)!
	assert big.one_int.left_shift(89).minus(big.one_int).is_probable_prime(all)!
	assert !big.one_int.left_shift(67).minus(big.one_int).is_probable_prime(all)!
	// p * q of two 64 bit primes
	p := int_of('ffffffffffffffc5')
	q := int_of('ffffffffffffffad')
	assert p.is_probable_prime(all)!
	assert q.is_probable_prime(all)!
	assert !p.mul(q).is_probable_prime(all)!
}

fn test_needs_a_base() {
	// 67591 = 257 * 263 has no factor below 256
	n := big.integer_from_int(67591)
	for b in [[]big.Integer{}, bases(0, 1, 67590, 67591, 67592)] {
		n.is_probable_prime(b) or {
			assert err.msg() == 'math.big: is_probable_prime needs a base in [2, n - 2]'
			continue
		}
		assert false
	}
	assert !n.is_probable_prime(bases(1, 2))!
	// trial division decides small numbers without bases
	assert big.integer_from_int(65537).is_probable_prime([]big.Integer{})!
	assert !big.integer_from_int(65535).is_probable_prime([]big.Integer{})!
}

fn is_prime_by_division(n int) bool {
	if n < 2 {
		return false
	}
	for d := 2; d * d <= n; d++ {
		if n % d == 0 {
			return false
		}
	}
	return true
}

fn test_is_prime_small() {
	for n in -2..3000 {
		assert big.integer_from_int(n).is_prime() == is_prime_by_division(n), '${n}'
	}
	// 3825123056546413051 is a strong pseudoprime to all prime bases up to 31
	assert !big.integer_from_i64(3825123056546413051).is_prime()
	assert big.integer_from_i64(9223372036854775783).is_prime()
}

fn test_is_prime_large() {
	for e in [u32(89), 107, 127] {
		assert big.one_int.left_shift(e).minus(big.one_int).is_prime(), '2^${e} - 1'
	}
	for e in [u32(83), 97, 101, 103] {
		assert !big.one_int.left_shift(e).minus(big.one_int).is_prime(), '2^${e} - 1'
	}
	p := int_of('ffffffffffffffc5')
	q := int_of('ffffffffffffffad')
	assert !p.mul(q).is_prime()
	assert !p.mul(p).is_prime()
	assert !p.mul(q).mul(int_of('fffffffb')).is_prime()
}
