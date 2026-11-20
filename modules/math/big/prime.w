// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

c_small_odd_primes :: [53]u32{
	// odd primes below 256
	3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103,
	107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197, 199, 211, 223, 227,
	229, 233, 239, 241, 251,
}

c_trial_division_limit :: 66049 // 257 * 257, numbers below, without factor below 256, are prime

c_exact_bases :: [13]u32{
	// Miller-Rabin bases
	2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41,
}

c_exact_bits :: 81 // 2^81 is below 3317044064679887385961981 - smallest strong pseudoprime to all `c_exact_bases`

// mod_small returns magnitude of `a` modulo `divisor`.
pub fn (a Integer) mod_small(divisor u32) u32 {
	if divisor == 0 {
		panic('math.big: mod_small by zero')
	}
	div :: u64(divisor)
	half_bits :: u64(digit_bits / 2)
	half_mask :: (u64(1) << half_bits) - u64(1)
	remainder := u64(0)
	for i := a.digits.len - 1; i >= 0; i-- {
		digit :: a.digits[i]
		remainder = ((remainder << half_bits) | (digit >> half_bits)) % div
		remainder = ((remainder << half_bits) | (digit & half_mask)) % div
	}
	return u32(remainder)
}

// is_prime returns `true` if `n` is considered a prime.
pub fn (n Integer) is_prime() bool {
	if is_decided := n.is_prime_by_trial_division() {
		return is_decided
	}
	test := make_miller_rabin(n)
	if n.bit_len() <= c_exact_bits {
		for base in c_exact_bases {
			if !test.passes(integer_from_u32(base)) {
				return false
			}
		}
		return true
	}
	return test.passes(two_int) && n.is_strong_lucas_probable_prime()
}

// is_probable_prime returns `true` if `n` passes `is_prime` and Miller-Rabin tests with `rounds` pseudorandom bases.
pub fn (n Integer) is_probable_prime(rounds int) bool {
	if !n.is_prime() {
		return false
	}
	if n.bit_len() <= c_exact_bits {
		return true
	}
	test := make_miller_rabin(n)

	span :: n.minus(three_int)
	bytes := []u8{len: (n.bit_len() + 7) / 8 + 8}
	defer {
		bytes.free()
	}
	state := n.digits[0]
	for _ in 0..rounds {
		for i := 0; i < bytes.len; i += 8 {
			state += 0x9e3779b97f4a7c15
			z := (state ^ (state >> 30)) * 0xbf58476d1ce4e5b9
			z = (z ^ (z >> 27)) * 0x94d049bb133111eb
			z ^= z >> 31
			for j in 0..int_min(8, bytes.len - i) {
				bytes[i + j] = u8(z >> u64(8 * j))
			}
		}
		if !test.passes(integer_from_bytes(bytes).mod_euclid(span).plus(two_int)) {
			return false
		}
	}
	return true
}

// is_prime_by_trial_division returns if `n` is a prime.
fn (n Integer) is_prime_by_trial_division() ?bool {
	if n.signum <= 0 {
		return false
	}
	if n.bit_len() <= 8 {
		value :: u32(n.int())
		if value == 2 {
			return true
		}
		for p in c_small_odd_primes {
			if value == p {
				return true
			}
		}
		return false
	}
	if !n.is_odd() {
		return false
	}
	for p in c_small_odd_primes {
		if n.mod_small(p) == 0 {
			return false
		}
	}
	if n.bit_len() <= 17 && n.int() < c_trial_division_limit {
		return true
	}
	return none
}

struct MillerRabin {
	n           Integer
	n_minus_one Integer
	odd_part    Integer // `n - 1` is `odd_part * 2^twos`
	twos        u32
}

fn make_miller_rabin(n Integer) MillerRabin {
	n_minus_one :: n.minus(one_int)
	split :: n_minus_one.rsh_to_set_bit()
	return MillerRabin{
		n:           n
		n_minus_one: n_minus_one
		odd_part:    split.x
		twos:        split.n
	}
}

fn (t &MillerRabin) passes(witness Integer) bool {
	x := witness.big_mod_pow(t.odd_part, t.n) or { return false }
	if x == one_int || x == t.n_minus_one {
		return true
	}
	for _ in 1..int(t.twos) {
		x = x.mul(x).mod(t.n)
		if x == t.n_minus_one {
			return true
		}
		if x == one_int {
			return false
		}
	}
	return false
}

// is_strong_lucas_probable_prime returns `true` if odd `n`, with no factor below 256, pass a strong Lucas test.
// With parameters of Selfridge: `D` is the first of 5, -7, 9, -11, ... with Jacobi symbol `(D/n) == -1`, `P` is 1 and `Q` is `(1 - D) / 4`.
fn (n Integer) is_strong_lucas_probable_prime() bool {
	root :: n.isqrt()
	if root.mul(root) == n {
		// square has no `D` with `(D/n) == -1`
		return false
	}
	d := 5
	for {
		symbol :: jacobi_of_small(d, n)
		if symbol == -1 {
			break
		}
		if symbol == 0 {
			// `|D|` and `n` have common factor, `n` is larger than `|D|`
			return false
		}
		d = if d > 0 { -(d + 2) } else { -d + 2 }
	}
	big_d :: integer_from_int(d).mod_euclid(n)
	big_q :: integer_from_int((1 - d) / 4).mod_euclid(n)
	// `n + 1` is `odd_part * 2^twos`
	split :: n.plus(one_int).rsh_to_set_bit()
	odd_part :: split.x
	// `u`, `v` and `q_k` are U(k), V(k) and Q^k modulo `n` for leading bits `k` of `odd_part`
	u := one_int
	v := one_int
	q_k := big_q
	for i := odd_part.bit_len() - 2; i >= 0; i-- {
		u = u.mul(v).mod(n)
		v = v.mul(v).minus(q_k.left_shift(1)).mod_euclid(n)
		q_k = q_k.mul(q_k).mod(n)
		if odd_part.get_bit(u32(i)) {
			next_u :: half_mod(u.plus(v), n)
			v = half_mod(big_d.mul(u).plus(v), n)
			u = next_u
			q_k = q_k.mul(big_q).mod(n)
		}
	}
	if u.signum == 0 || v.signum == 0 {
		return true
	}
	for _ in 1..int(split.n) {
		v = v.mul(v).minus(q_k.left_shift(1)).mod_euclid(n)
		if v.signum == 0 {
			return true
		}
		q_k = q_k.mul(q_k).mod(n)
	}
	return false
}

// half_mod returns `x / 2` modulo odd `n`.
fn half_mod(x Integer, n Integer) Integer {
	y := x.mod_euclid(n)
	if y.is_odd() {
		y = y.plus(n)
	}
	return y.right_shift(1)
}

// jacobi_of_small returns the Jacobi symbol `(d/n)` of odd `d` and odd `n` larger than `|d|`.
fn jacobi_of_small(d int, n Integer) int {
	magnitude :: u32(if d < 0 { -d } else { d })
	n_mod_4 :: n.mod_small(4)
	result := 1
	if d < 0 && n_mod_4 == 3 {
		// (-1/n) is -1 if n is 3 modulo 4
		result = -result
	}
	if magnitude % 4 == 3 && n_mod_4 == 3 {
		// quadratic reciprocity
		result = -result
	}
	return result * jacobi(n.mod_small(magnitude), magnitude)
}

// jacobi returns the Jacobi symbol `(a/m)` of odd `m`.
fn jacobi(a u32, m u32) int {
	x := a % m
	y := m
	result := 1
	for x != 0 {
		for x % 2 == 0 {
			x /= 2
			if y % 8 == 3 || y % 8 == 5 {
				result = -result
			}
		}
		tmp :: x
		x = y
		y = tmp
		if x % 4 == 3 && y % 4 == 3 {
			result = -result
		}
		x = x % y
	}
	return if y == 1 { result } else { 0 }
}
