$import math.big

fn int_of(hex string) big.Integer {
	return big.integer_from_radix(hex, 16) or { panic('bad hex ${hex}') }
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

fn test_probable_prime_small_numbers() {
	for p in [2, 3, 5, 97, 251, 257, 65537, 1000003] {
		assert big.integer_from_int(p).is_probable_prime(20), 'prime ${p}'
	}
	for c in [0, 1, 4, 9, 255, 1000001, 65535, 67591] {
		assert !big.integer_from_int(c).is_probable_prime(20), 'composite ${c}'
	}
	assert !big.integer_from_int(-7).is_probable_prime(20)
}

fn test_probable_prime_pseudoprimes() {
	// 3825123056546413051 = 149491 * 747451 * 34233211 is a strong pseudoprime to all prime bases up to 31
	assert !big.integer_from_i64(3825123056546413051).is_probable_prime(20)
	// Carmichael numbers
	for c in [561, 1105, 1729, 41041, 825265] {
		assert !big.integer_from_int(c).is_probable_prime(20), 'carmichael ${c}'
	}
}

fn test_probable_prime_large_numbers() {
	for rounds in [0, 1, 20] {
		assert big.one_int.left_shift(127).minus(big.one_int).is_probable_prime(rounds), 'rounds ${rounds}'
		assert big.one_int.left_shift(89).minus(big.one_int).is_probable_prime(rounds), 'rounds ${rounds}'
	}
	assert !big.one_int.left_shift(67).minus(big.one_int).is_probable_prime(20)
	// p * q of two 64 bit primes
	p := int_of('ffffffffffffffc5')
	q := int_of('ffffffffffffffad')
	assert p.is_probable_prime(20)
	assert q.is_probable_prime(20)
	assert !p.mul(q).is_probable_prime(20)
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
