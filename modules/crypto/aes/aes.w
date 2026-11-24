// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `aes` implements an AES block cipher (FIPS 197) with 128, 192 and 256 bit keys including a CBC mode
// with PKCS#7 padding, CTR mode (NIST SP 800-38A) and a GCM authenticated mode (NIST SP 800-38D).
//
// Code should run in constant time: no branch or memory index depends on a key or on data
//
// NOTE: CBC and CTR does NOT detect changed ciphertext. Prefer GCM.
// Authenticate CBC or CTR ciphertext (with HMAC, encrypt then MAC) and check it before decrypting to avoid
// situations where attackers query against `cbc_decrypt` padding errors.
// Rules of thumb:
// * CBC IV must be random and new for each message
// * CTR IV or GCM nonce should only ever be used ONCE per key
//
// TODO: all this is a bit slow compared to Go's `crypto/aes` but it gets the job done...
//
// ```w
// key := []u8{len: 32}
// rand.read(key)!
// gcm := aes.make_gcm(key)!
// nonce := []u8{len: aes.gcm_nonce_size}
// rand.read(nonce)!
// data := gcm.seal(nonce, 'secret'.bytes(), []u8{})!
// plain := gcm.open(nonce, data, []u8{})!
// ```
$import encoding.binary

$load './cbc.w'
$load './ctr.w'
$load './gcm.w'

pub block_size :: 16 // bytes

c_round_keys_max :: 120
c_lanes :: u64(0x0001000100010001)

c_round_constants :: [11]u32{0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36}

pub struct Cipher {
	round_keys [c_round_keys_max]u64
	rounds     int
}

// make_cipher returns a `Cipher` for a 16, 24 or 32 byte `key` (AES-128, AES-192 or AES-256).
pub fn make_cipher(key []u8) !Cipher {
	if key.len != 16 && key.len != 24 && key.len != 32 {
		return error('aes: key must be 16, 24 or 32 bytes, got ${key.len}')
	}
	key_words :: key.len / 4
	c := Cipher{
		rounds: key_words + 6
	}
	words := [60]u32{}
	for i in 0..key_words {
		words[i] = binary.read_be_u32(key, i * 4)
	}
	for i in key_words..4 * (c.rounds + 1) {
		word := words[i - 1]
		if i % key_words == 0 {
			word = sub_word((word << 8) | (word >> 24)) ^ (c_round_constants[i / key_words] << 24)
		} else if key_words > 6 && i % key_words == 4 {
			word = sub_word(word)
		}
		words[i] = words[i - key_words] ^ word
	}

	for round in 0..c.rounds + 1 {
		for i in 0..block_size {
			byte_value :: u64(words[round * 4 + i / 4] >> (24 - 8 * (i % 4))) & 0xff
			for bit in 0..8 {
				c.round_keys[round * 8 + bit] |= ((byte_value >> u64(bit)) & 1) << u64(i)
			}
		}
		for bit in 0..8 {
			c.round_keys[round * 8 + bit] *= c_lanes
		}
	}
	for i in 0..words.len {
		words[i] = 0
	}
	return c
}

// clear sets the round keys of `c` to zeros.
pub fn (c &Cipher) clear() {
	for i in 0..c_round_keys_max {
		c.round_keys[i] = 0
	}
}

// encrypt_block encrypts `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) encrypt_block(src []u8, dst &[]u8) ! {
	check_block_args(src, dst)!
	state := State{}
	state.load(src, 0, block_size)
	c.encrypt_state(&state)
	state.store(dst, 0, block_size)
}

// decrypt_block decrypts the first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) decrypt_block(src []u8, dst &[]u8) ! {
	check_block_args(src, dst)!
	state := State{}
	state.load(src, 0, block_size)
	c.decrypt_state(&state)
	state.store(dst, 0, block_size)
}

fn check_block_args(src []u8, dst []u8) ! {
	if src.len < block_size {
		return error('aes: block input must be at least ${block_size} bytes, got ${src.len}')
	}
	if dst.len < block_size {
		return error('aes: block output must be at least ${block_size} bytes, got ${dst.len}')
	}
}

fn (c &Cipher) encrypt_state(s &State) {
	s.add_round_key(c, 0)
	for round in 1..c.rounds {
		s.sub_bytes()
		s.shift_rows()
		s.mix_columns()
		s.add_round_key(c, round)
	}
	s.sub_bytes()
	s.shift_rows()
	s.add_round_key(c, c.rounds)
}

fn (c &Cipher) decrypt_state(s &State) {
	s.add_round_key(c, c.rounds)
	for round := c.rounds - 1; round > 0; round-- {
		s.inv_shift_rows()
		s.inv_sub_bytes()
		s.add_round_key(c, round)
		s.inv_mix_columns()
	}
	s.inv_shift_rows()
	s.inv_sub_bytes()
	s.add_round_key(c, 0)
}

fn sub_word(word u32) u32 {
	state := State{}
	for i in 0..4 {
		for bit in 0..8 {
			state.q[bit] |= u64((word >> u32(8 * i + bit)) & 1) << u64(i)
		}
	}
	state.sub_bytes()
	res := u32(0)
	for i in 0..4 {
		for bit in 0..8 {
			res |= u32((state.q[bit] >> u64(i)) & 1) << u32(8 * i + bit)
		}
	}
	return res
}

struct State {
	q [8]u64
}

fn (s &State) load(src []u8, from int, len int) {
	for i in 0..8 {
		s.q[i] = if i < len / 8 { binary.read_le_u64(src, from + i * 8) } else { u64(0) }
	}
	s.words_to_bits()
}

fn (s &State) store(dst &[]u8, from int, len int) {
	s.bits_to_words()
	for i in 0..len / 8 {
		binary.write_le_u64(dst, from + i * 8, s.q[i])
	}
}

fn (s &State) words_to_bits() {
	for i in 0..8 {
		s.q[i] = transpose_bits(s.q[i])
	}
	s.transpose_bytes()
}

fn (s &State) bits_to_words() {
	s.transpose_bytes()
	for i in 0..8 {
		s.q[i] = transpose_bits(s.q[i])
	}
}

fn transpose_bits(x u64) u64 {
	t := (x ^ (x >> 7)) & 0x00aa00aa00aa00aa
	res := x ^ t ^ (t << 7)
	t = (res ^ (res >> 14)) & 0x0000cccc0000cccc
	res = res ^ t ^ (t << 14)
	t = (res ^ (res >> 28)) & 0x00000000f0f0f0f0
	return res ^ t ^ (t << 28)
}

fn (s &State) transpose_bytes() {
	for i := 0; i < 8; i += 2 {
		t :: ((s.q[i] >> 8) ^ s.q[i + 1]) & 0x00ff00ff00ff00ff
		s.q[i + 1] ^= t
		s.q[i] ^= t << 8
	}
	for j in 0..4 {
		i :: j + j / 2 * 2
		t :: ((s.q[i] >> 16) ^ s.q[i + 2]) & 0x0000ffff0000ffff
		s.q[i + 2] ^= t
		s.q[i] ^= t << 16
	}
	for i in 0..4 {
		t :: ((s.q[i] >> 32) ^ s.q[i + 4]) & 0x00000000ffffffff
		s.q[i + 4] ^= t
		s.q[i] ^= t << 32
	}
}

fn (s &State) add_round_key(c &Cipher, round int) {
	for i in 0..8 {
		s.q[i] ^= c.round_keys[round * 8 + i]
	}
}

fn (s &State) sub_bytes() {
	// S-box circuit of Boyar and Peralta
	x0 :: s.q[7]
	x1 :: s.q[6]
	x2 :: s.q[5]
	x3 :: s.q[4]
	x4 :: s.q[3]
	x5 :: s.q[2]
	x6 :: s.q[1]
	x7 :: s.q[0]

	// top linear transformation
	y14 :: x3 ^ x5
	y13 :: x0 ^ x6
	y9 :: x0 ^ x3
	y8 :: x0 ^ x5
	t0 :: x1 ^ x2
	y1 :: t0 ^ x7
	y4 :: y1 ^ x3
	y12 :: y13 ^ y14
	y2 :: y1 ^ x0
	y5 :: y1 ^ x6
	y3 :: y5 ^ y8
	t1 :: x4 ^ y12
	y15 :: t1 ^ x5
	y20 :: t1 ^ x1
	y6 :: y15 ^ x7
	y10 :: y15 ^ t0
	y11 :: y20 ^ y9
	y7 :: x7 ^ y11
	y17 :: y10 ^ y11
	y19 :: y10 ^ y8
	y16 :: t0 ^ y11
	y21 :: y13 ^ y16
	y18 :: x0 ^ y16

	// non-linear section
	t2 :: y12 & y15
	t3 :: y3 & y6
	t4 :: t3 ^ t2
	t5 :: y4 & x7
	t6 :: t5 ^ t2
	t7 :: y13 & y16
	t8 :: y5 & y1
	t9 :: t8 ^ t7
	t10 :: y2 & y7
	t11 :: t10 ^ t7
	t12 :: y9 & y11
	t13 :: y14 & y17
	t14 :: t13 ^ t12
	t15 :: y8 & y10
	t16 :: t15 ^ t12
	t17 :: t4 ^ t14
	t18 :: t6 ^ t16
	t19 :: t9 ^ t14
	t20 :: t11 ^ t16
	t21 :: t17 ^ y20
	t22 :: t18 ^ y19
	t23 :: t19 ^ y21
	t24 :: t20 ^ y18

	t25 :: t21 ^ t22
	t26 :: t21 & t23
	t27 :: t24 ^ t26
	t28 :: t25 & t27
	t29 :: t28 ^ t22
	t30 :: t23 ^ t24
	t31 :: t22 ^ t26
	t32 :: t31 & t30
	t33 :: t32 ^ t24
	t34 :: t23 ^ t33
	t35 :: t27 ^ t33
	t36 :: t24 & t35
	t37 :: t36 ^ t34
	t38 :: t27 ^ t36
	t39 :: t29 & t38
	t40 :: t25 ^ t39

	t41 :: t40 ^ t37
	t42 :: t29 ^ t33
	t43 :: t29 ^ t40
	t44 :: t33 ^ t37
	t45 :: t42 ^ t41
	z0 :: t44 & y15
	z1 :: t37 & y6
	z2 :: t33 & x7
	z3 :: t43 & y16
	z4 :: t40 & y1
	z5 :: t29 & y7
	z6 :: t42 & y11
	z7 :: t45 & y17
	z8 :: t41 & y10
	z9 :: t44 & y12
	z10 :: t37 & y3
	z11 :: t33 & y4
	z12 :: t43 & y13
	z13 :: t40 & y5
	z14 :: t29 & y2
	z15 :: t42 & y9
	z16 :: t45 & y14
	z17 :: t41 & y8

	// bottom linear transformation
	t46 :: z15 ^ z16
	t47 :: z10 ^ z11
	t48 :: z5 ^ z13
	t49 :: z9 ^ z10
	t50 :: z2 ^ z12
	t51 :: z2 ^ z5
	t52 :: z7 ^ z8
	t53 :: z0 ^ z3
	t54 :: z6 ^ z7
	t55 :: z16 ^ z17
	t56 :: z12 ^ t48
	t57 :: t50 ^ t53
	t58 :: z4 ^ t46
	t59 :: z3 ^ t54
	t60 :: t46 ^ t57
	t61 :: z14 ^ t57
	t62 :: t52 ^ t58
	t63 :: t49 ^ t58
	t64 :: z4 ^ t59
	t65 :: t61 ^ t62
	t66 :: z1 ^ t63
	s0 :: t59 ^ t63
	s6 :: t56 ^ ~t62
	s7 :: t48 ^ ~t60
	t67 :: t64 ^ t65
	s3 :: t53 ^ t66
	s4 :: t51 ^ t66
	s5 :: t47 ^ t65
	s1 :: t64 ^ ~s3
	s2 :: t55 ^ ~t67

	s.q[7] = s0
	s.q[6] = s1
	s.q[5] = s2
	s.q[4] = s3
	s.q[3] = s4
	s.q[2] = s5
	s.q[1] = s6
	s.q[0] = s7
}

fn (s &State) inv_sub_bytes() {
	s.inv_affine()
	s.sub_bytes()
	s.inv_affine()
}

// inv_affine applies the inverse of the affine transformation of the S-box to all bytes.
fn (s &State) inv_affine() {
	// `0x63` sets bits 0, 1, 5 and 6
	q0 :: ~s.q[0]
	q1 :: ~s.q[1]
	q2 :: s.q[2]
	q3 :: s.q[3]
	q4 :: s.q[4]
	q5 :: ~s.q[5]
	q6 :: ~s.q[6]
	q7 :: s.q[7]
	s.q[0] = q2 ^ q5 ^ q7
	s.q[1] = q3 ^ q6 ^ q0
	s.q[2] = q4 ^ q7 ^ q1
	s.q[3] = q5 ^ q0 ^ q2
	s.q[4] = q6 ^ q1 ^ q3
	s.q[5] = q7 ^ q2 ^ q4
	s.q[6] = q0 ^ q3 ^ q5
	s.q[7] = q1 ^ q4 ^ q6
}

fn (s &State) shift_rows() {
	for i in 0..8 {
		x :: s.q[i]
		s.q[i] = (x & 0x1111111111111111) | ((x >> 4) & 0x0222022202220222) | ((x << 12) & 0x2000200020002000) | ((x >> 8) & 0x0044004400440044) | ((x << 8) & 0x4400440044004400) | ((x >> 12) & 0x0008000800080008) | ((x << 4) & 0x8880888088808880)
	}
}

fn (s &State) inv_shift_rows() {
	for i in 0..8 {
		x :: s.q[i]
		s.q[i] = (x & 0x1111111111111111) | ((x << 4) & 0x2220222022202220) | ((x >> 12) & 0x0002000200020002) | ((x >> 8) & 0x0044004400440044) | ((x << 8) & 0x4400440044004400) | ((x >> 4) & 0x0888088808880888) | ((x << 12) & 0x8000800080008000)
	}
}

fn rotate_rows_1(x u64) u64 {
	return ((x >> 1) & 0x7777777777777777) | ((x << 3) & 0x8888888888888888)
}

fn rotate_rows_2(x u64) u64 {
	return ((x >> 2) & 0x3333333333333333) | ((x << 2) & 0xcccccccccccccccc)
}

fn (s &State) mix_columns() {
	// row `r` is `2 * (a[r] ^ a[r + 1]) ^ a[r + 1] ^ a[r + 2] ^ a[r + 3]`
	next := State{}
	sum := State{}
	for i in 0..8 {
		next.q[i] = rotate_rows_1(s.q[i])
		sum.q[i] = s.q[i] ^ next.q[i]
	}
	high :: sum.q[7]
	s.q[0] = high ^ next.q[0] ^ rotate_rows_2(sum.q[0])
	s.q[1] = sum.q[0] ^ high ^ next.q[1] ^ rotate_rows_2(sum.q[1])
	s.q[2] = sum.q[1] ^ next.q[2] ^ rotate_rows_2(sum.q[2])
	s.q[3] = sum.q[2] ^ high ^ next.q[3] ^ rotate_rows_2(sum.q[3])
	s.q[4] = sum.q[3] ^ high ^ next.q[4] ^ rotate_rows_2(sum.q[4])
	s.q[5] = sum.q[4] ^ next.q[5] ^ rotate_rows_2(sum.q[5])
	s.q[6] = sum.q[5] ^ next.q[6] ^ rotate_rows_2(sum.q[6])
	s.q[7] = sum.q[6] ^ next.q[7] ^ rotate_rows_2(sum.q[7])
}

fn (s &State) inv_mix_columns() {
	// InvMixColumns is MixColumns after `a[r] ^= 4 * (a[r] ^ a[r + 2])`
	sum := State{}
	for i in 0..8 {
		sum.q[i] = s.q[i] ^ rotate_rows_2(s.q[i])
	}
	sum.double()
	sum.double()
	for i in 0..8 {
		s.q[i] ^= sum.q[i]
	}
	s.mix_columns()
}

// double multiplies all bytes by 2 in GF(2^8) with the AES polynomial.
fn (s &State) double() {
	high :: s.q[7]
	s.q[7] = s.q[6]
	s.q[6] = s.q[5]
	s.q[5] = s.q[4]
	s.q[4] = s.q[3] ^ high
	s.q[3] = s.q[2] ^ high
	s.q[2] = s.q[1]
	s.q[1] = s.q[0] ^ high
	s.q[0] = high
}

fn (s &State) clear() {
	for i in 0..8 {
		s.q[i] = 0
	}
}
