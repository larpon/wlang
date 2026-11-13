// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

struct BitWriter {
	data     &u8
	len      int
	acc      u64
	acc_bits int
}

// put puts the low `n` bits of `value`. `n` is at most 32.
@[inline]
fn (w &BitWriter) put(value u64, n int) {
	if n == 0 {
		return
	}
	w.acc = (w.acc << u64(n)) | (value & ((u64(1) << u64(n)) - 1))
	w.acc_bits += n
	for w.acc_bits >= 8 {
		w.acc_bits -= 8
		w.data[w.len] = u8((w.acc >> u64(w.acc_bits)) & 0xFF)
		w.len++
	}
}

// put_signed puts `value` as `n` bit two's complement. `n` is at most 64.
fn (w &BitWriter) put_signed(value i64, n int) {
	if n > 32 {
		w.put(u64(value >> (n - 32)), 32)
		w.put(u64(value), n - 32)
		return
	}
	w.put(u64(value), n)
}

// put_unary puts `count` zero bits and a one bit.
fn (w &BitWriter) put_unary(count u64) {
	left := count
	for left >= 32 {
		w.put(0, 32)
		left -= 32
	}
	w.put(1, int(left) + 1)
}

// put_rice puts `value` as a Rice code with parameter `k`.
@[inline]
fn (w &BitWriter) put_rice(value i64, k int) {
	unsigned_value :: if value < 0 { (u64(-(value + 1)) << 1) | 1 } else { u64(value) << 1 }
	high :: unsigned_value >> u64(k)
	if high + u64(k) < 31 {
		// common case in one `put`
		w.put((u64(1) << u64(k)) | (unsigned_value & ((u64(1) << u64(k)) - 1)), int(high) + 1 + k)
		return
	}
	w.put_unary(high)
	w.put(unsigned_value, k)
}

fn (w &BitWriter) align_byte() {
	if w.acc_bits > 0 {
		w.put(0, 8 - w.acc_bits)
	}
}

// put_coded_number puts `number` in the UTF-8 like code of FLAC frame headers.
fn (w &BitWriter) put_coded_number(number u64) {
	if number < 0x80 {
		w.put(number, 8)
		return
	}
	extra := 1
	for extra < 6 && number >= u64(1) << u64(5 * extra + 6) {
		extra++
	}
	marker :: (u64(0xFF) << u64(7 - extra)) & 0xFF
	w.put(marker | (number >> u64(6 * extra)), 8)
	for i := extra - 1; i >= 0; i-- {
		w.put(0x80 | ((number >> u64(6 * i)) & 0x3F), 8)
	}
}
