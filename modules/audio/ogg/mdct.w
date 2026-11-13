// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math

struct MDCT {
	n        int
	half     int
	quarter  int
	pre_cos  []f32
	pre_sin  []f32
	post_cos []f32
	post_sin []f32
	fft_cos  []f32
	fft_sin  []f32
	bitrev   []int
	re       []f32
	im       []f32
	folded   []f32
}

fn make_mdct(n int, a mem.Allocator) MDCT {
	half :: n / 2
	quarter :: n / 4
	m := MDCT{
		n:        n
		half:     half
		quarter:  quarter
		pre_cos:  []f32{len: quarter, @allocator: a}
		pre_sin:  []f32{len: quarter, @allocator: a}
		post_cos: []f32{len: quarter, @allocator: a}
		post_sin: []f32{len: quarter, @allocator: a}
		fft_cos:  []f32{len: quarter / 2 + 1, @allocator: a}
		fft_sin:  []f32{len: quarter / 2 + 1, @allocator: a}
		bitrev:   []int{len: quarter, @allocator: a}
		re:       []f32{len: quarter, @allocator: a}
		im:       []f32{len: quarter, @allocator: a}
		folded:   []f32{len: half, @allocator: a}
	}
	for k in 0..quarter {
		pre :: math.pi * f64(k) / f64(half)
		m.pre_cos[k] = f32(math.cos(pre))
		m.pre_sin[k] = f32(math.sin(pre))
		post :: math.pi * (f64(k) + 0.25) / f64(half)
		m.post_cos[k] = f32(math.cos(post))
		m.post_sin[k] = f32(math.sin(post))
	}
	for j in 0..quarter / 2 + 1 {
		angle :: 2.0 * math.pi * f64(j) / f64(quarter)
		m.fft_cos[j] = f32(math.cos(angle))
		m.fft_sin[j] = f32(math.sin(angle))
	}
	bits :: ilog(quarter) - 1
	for k in 0..quarter {
		r := 0
		for i in 0..bits {
			if k & (1 << i) != 0 {
				r |= 1 << (bits - 1 - i)
			}
		}
		m.bitrev[k] = r
	}
	return m
}

// dct4 writes the DCT-IV of the `half` values at `src` to `dst`. `dst` may be `src`.
fn (m &MDCT) dct4(src &f32, dst &f32) {
	half :: m.half
	quarter :: m.quarter
	// DCT-IV is a complex FFT of a quarter size between two twiddles
	for k in 0..quarter {
		a :: src[2 * k]
		b :: src[half - 1 - 2 * k]
		c :: m.pre_cos[k]
		s :: m.pre_sin[k]
		at :: m.bitrev[k]
		m.re[at] = a * c + b * s
		m.im[at] = b * c - a * s
	}
	size := 2
	for size <= quarter {
		span :: size / 2
		step :: quarter / size
		for start := 0; start < quarter; start += size {
			for j in 0..span {
				wr :: m.fft_cos[j * step]
				ws :: m.fft_sin[j * step]
				p :: start + j
				q :: p + span
				tr :: m.re[q] * wr + m.im[q] * ws
				ti :: m.im[q] * wr - m.re[q] * ws
				m.re[q] = m.re[p] - tr
				m.im[q] = m.im[p] - ti
				m.re[p] = m.re[p] + tr
				m.im[p] = m.im[p] + ti
			}
		}
		size *= 2
	}
	for k in 0..quarter {
		c :: m.post_cos[k]
		s :: m.post_sin[k]
		re :: m.re[k]
		im :: m.im[k]
		dst[2 * k] = re * c + im * s
		dst[half - 1 - 2 * k] = re * s - im * c
	}
}

// inverse writes the `n` samples of the `half` coefficients at `src` to `dst`.
fn (m &MDCT) inverse(src &f32, dst &f32) {
	half :: m.half
	v := &m.folded[0]
	m.dct4(src, v)
	h2 :: half / 2
	for i in 0..h2 {
		dst[i] = v[i + h2]
	}
	for i in h2..3 * h2 {
		dst[i] = -v[3 * h2 - 1 - i]
	}
	for i in 3 * h2..2 * half {
		dst[i] = -v[i - 3 * h2]
	}
}

// forward writes the `half` coefficients of the `n` samples at `src` to `dst` and scales them by `4 / n`.
fn (m &MDCT) forward(src &f32, dst &f32) {
	half :: m.half
	h2 :: half / 2
	u := &m.folded[0]
	for i in 0..h2 {
		u[i] = -src[3 * h2 - 1 - i] - src[3 * h2 + i]
	}
	for i in h2..half {
		u[i] = src[i - h2] - src[3 * h2 - 1 - i]
	}
	m.dct4(u, dst)
	scale :: f32(4.0) / f32(m.n)
	for i in 0..half {
		dst[i] = dst[i] * scale
	}
}
