// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math.big

c_prime_rounds :: 20 // Miller-Rabin rounds of `prime` (like Go's `crypto/rand.Prime`)
c_search_span :: u32(1 << 16)
c_small_primes :: [15]u32{3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53}

// int_below returns a random integer in `[0, max)`.
pub fn int_below(max big.Integer) !big.Integer {
	if max.bit_len() == 0 || max.signum < 0 {
		return error('rand: int_below needs a positive max')
	}
	bits :: max.bit_len()
	buf := []u8{len: (bits + 7) / 8}
	defer {
		buf.free()
	}

	for {
		read(buf)!
		buf[0] = buf[0] & u8(0xff >> u32(buf.len * 8 - bits))
		value :: big.integer_from_bytes(buf)
		if value < max {
			return value
		}
	}
	return error('rand: unreachable')
}

// prime returns a random prime of `bits` bits.
// NOTE: product of two of primes has exactly `2 * bits`, this is useful for RSA keys
pub fn prime(bits int) !big.Integer {
	if bits < 16 {
		return error('rand: prime needs at least 16 bits, got ${bits}')
	}
	buf := []u8{len: (bits + 7) / 8}
	residues := []u32{len: c_small_primes.len}
	defer {
		buf.free()
		residues.free()
	}
	extra_bits :: buf.len * 8 - bits
	for {
		read(buf)!
		buf[0] = buf[0] & u8(0xff >> u32(extra_bits))
		top_bit :: 7 - extra_bits
		buf[0] = buf[0] | u8(1 << u32(top_bit))
		if top_bit > 0 {
			buf[0] = buf[0] | u8(1 << u32(top_bit - 1))
		} else {
			buf[1] = buf[1] | u8(0x80)
		}
		buf[buf.len - 1] = buf[buf.len - 1] | u8(1)
		start :: big.integer_from_bytes(buf)
		for i, p in c_small_primes {
			residues[i] = start.mod_small(p)
		}
		search: for delta := u32(0); delta < c_search_span; delta += 2 {
			for i, p in c_small_primes {
				if (residues[i] + delta) % p == 0 {
					continue search
				}
			}
			candidate :: start.plus(big.integer_from_i64(i64(delta)))
			if candidate.bit_len() != bits {
				break
			}
			if candidate.is_probable_prime(c_prime_rounds) {
				return candidate
			}
		}
	}
	return error('rand: unreachable')
}
