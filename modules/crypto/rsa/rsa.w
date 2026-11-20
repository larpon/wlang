// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `rsa` implements RSA key generation and PKCS#1 v1.5 signatures as defined in RFC 8017.
//
// NOTE: `math.big` arithmetic is not constant time. Big integers of keys are NOT zeroed.
// NOTE: Private key operations blind their input with a random `r^e`, so timing does not depend on the signed message
$import mem
$import math.big
$import crypto.rand

pub default_exponent :: 65537
pub default_bits :: 2048

// DER DigestInfo prefixes
// w:fmt off
c_prefix_sha1 :: [
	u8(0x30), 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14,
]
c_prefix_sha224 :: [
	u8(0x30), 0x2d, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x04, 0x05, 0x00, 0x04,
	0x1c,
]
c_prefix_sha256 :: [
	u8(0x30), 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04,
	0x20,
]
c_prefix_sha384 :: [
	u8(0x30), 0x41, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02, 0x05, 0x00, 0x04,
	0x30,
]
c_prefix_sha512 :: [
	u8(0x30), 0x51, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x03, 0x05, 0x00, 0x04,
	0x40,
]
// w:fmt on

pub enum Hash {
	sha1
	sha224
	sha256
	sha384
	sha512
}

// digest_size returns digest size of `h` in bytes.
pub fn (h Hash) digest_size() int {
	return match h {
		.sha1 { 20 }
		.sha224 { 28 }
		.sha256 { 32 }
		.sha384 { 48 }
		.sha512 { 64 }
	}
}

fn (h Hash) digest_info_prefix() []u8 {
	return match h {
		.sha1 { c_prefix_sha1 }
		.sha224 { c_prefix_sha224 }
		.sha256 { c_prefix_sha256 }
		.sha384 { c_prefix_sha384 }
		.sha512 { c_prefix_sha512 }
	}
}

pub struct PublicKey {
	n big.Integer
	e big.Integer
}

pub struct PrivateKey {
	public_key PublicKey
	d          big.Integer
	p          big.Integer
	q          big.Integer
	dp         big.Integer // `d mod (p - 1)`
	dq         big.Integer // `d mod (q - 1)`
	qinv       big.Integer // `q^-1 mod p`
}

// size returns modulus size of `k` in bytes which is also signature size.
pub fn (k &PublicKey) size() int {
	return (k.n.bit_len() + 7) / 8
}

// make_private_key returns the private key of primes `p` and `q` and exponents `e` and `d`.
pub fn make_private_key(p big.Integer, q big.Integer, e big.Integer, d big.Integer) !PrivateKey {
	if p.bit_len() < 2 || q.bit_len() < 2 || p == q {
		return error('rsa: invalid primes')
	}
	qinv :: q.mod_inverse(p)!
	return PrivateKey{
		public_key: PublicKey{
			n: p.mul(q)
			e: e
		}
		d:          d
		p:          p
		q:          q
		dp:         d.mod(p.minus(big.one_int))
		dq:         d.mod(q.minus(big.one_int))
		qinv:       qinv
	}
}

// generate_key returns a new private key with a modulus of `bits` and public exponent.
pub fn generate_key(bits int) !PrivateKey {
	if bits < 512 || bits % 2 != 0 {
		// TODO: hide behind `-no-bounds-checking` ??
		return error('rsa: key size must be even and at least 512 bits, got ${bits}')
	}
	e :: big.integer_from_int(default_exponent)
	half :: bits / 2
	for {
		p :: rand.prime(half)!
		q :: rand.prime(half)!
		// FIPS 186-4 B.3.1: |p - q| > 2^(bits/2 - 100)
		if p.minus(q).abs().bit_len() <= half - 100 {
			continue
		}
		p_minus_one :: p.minus(big.one_int)
		q_minus_one :: q.minus(big.one_int)
		if e.gcd(p_minus_one) != big.one_int || e.gcd(q_minus_one) != big.one_int {
			continue
		}
		// `d` is the inverse of `e modulo lcm(p - 1, q - 1)`, and FIPS 186-4 needs `d > 2^(bits/2)`
		lcm :: p_minus_one.mul(q_minus_one).div(p_minus_one.gcd(q_minus_one))
		d :: e.mod_inverse(lcm) or { continue }
		if d.bit_len() <= half {
			continue
		}
		key :: make_private_key(p, q, e, d)!
		if key.public_key.n.bit_len() != bits {
			continue
		}
		return key
	}
	return error('rsa: unreachable')
}

// sign_pkcs1v15 returns PKCS#1 v1.5 signature of `digest`, a `hash` digest of the signed data.
pub fn sign_pkcs1v15(key &PrivateKey, hash Hash, digest []u8, a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	size :: key.public_key.size()
	encoded := encode_pkcs1v15(hash, digest, size)!
	defer {
		encoded.free()
	}
	message :: big.integer_from_bytes(encoded)
	signature :: key.decrypt(message)!
	return fixed_size_bytes(signature, size, alloc)
}

// verify_pkcs1v15 checks PKCS#1 v1.5 `signature` of `digest`, a `hash` digest of the signed data.
pub fn verify_pkcs1v15(key &PublicKey, hash Hash, digest []u8, signature []u8) ! {
	size :: key.size()
	if signature.len != size {
		return error('rsa: signature has ${signature.len} bytes, the key needs ${size}')
	}
	value :: big.integer_from_bytes(signature)
	if value >= key.n {
		return error('rsa: verification failed')
	}
	message :: value.big_mod_pow(key.e, key.n)!
	got := fixed_size_bytes(message, size)
	expected := encode_pkcs1v15(hash, digest, size)!
	defer {
		got.free()
		expected.free()
	}
	diff := u8(0)
	for i in 0..size {
		diff = diff | (got[i] ^ expected[i])
	}
	if diff != 0 {
		return error('rsa: verification failed')
	}
}

// encode_pkcs1v15 returns EMSA-PKCS1-v1_5 encoding `00 01 FF..FF 00 DigestInfo` of `digest`.
fn encode_pkcs1v15(hash Hash, digest []u8, size int) ![]u8 {
	if digest.len != hash.digest_size() {
		return error('rsa: ${hash} digest must have ${hash.digest_size()} bytes, got ${digest.len}')
	}
	prefix :: hash.digest_info_prefix()
	info_len :: prefix.len + digest.len
	if size < info_len + 11 {
		return error('rsa: key too short for a ${hash} digest')
	}
	res := []u8{len: size}
	res[1] = 1
	padding_end :: size - info_len - 1
	for i in 2..padding_end {
		res[i] = 0xff
	}
	for i in 0..prefix.len {
		res[padding_end + 1 + i] = prefix[i]
	}
	for i in 0..digest.len {
		res[padding_end + 1 + prefix.len + i] = digest[i]
	}
	return res
}

// decrypt returns `c^d mod n`.
fn (k &PrivateKey) decrypt(c big.Integer) !big.Integer {
	n :: k.public_key.n
	e :: k.public_key.e
	// blinding: work on c * r^e, the result is (c * r^e)^d = c^d * r, then multiply by r^-1
	blinding := big.zero_int
	unblinding := big.zero_int
	for {
		blinding = rand.int_below(n)!
		if blinding.bit_len() <= 1 {
			continue
		}
		unblinding = blinding.mod_inverse(n) or { continue }
		break
	}
	blinded :: c.mul(blinding.big_mod_pow(e, n)!).mod(n)
	result := big.zero_int
	if k.p.bit_len() == 0 {
		result = blinded.big_mod_pow(k.d, n)!
	} else {
		m1 :: blinded.mod(k.p).big_mod_pow(k.dp, k.p)!
		m2 :: blinded.mod(k.q).big_mod_pow(k.dq, k.q)!
		h :: k.qinv.mul(m1.minus(m2)).mod_euclid(k.p)
		result = m2.plus(h.mul(k.q))
	}
	result = result.mul(unblinding).mod(n)
	if result.big_mod_pow(e, n)! != c {
		return error('rsa: private key operation failed its check, the key is invalid')
	}
	return result
}

// fixed_size_bytes returns big endian bytes of `value`, padded to `size` bytes.
fn fixed_size_bytes(value big.Integer, pad_size int, a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	magnitude := value.bytes()
	defer {
		magnitude.bytes.free()
	}
	res := []u8{len: pad_size, @allocator: alloc}
	offset :: pad_size - magnitude.bytes.len
	for i in 0..magnitude.bytes.len {
		res[offset + i] = magnitude.bytes[i]
	}
	return res
}
