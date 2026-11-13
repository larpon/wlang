// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math
$import math.bits
$import io
$import crypto.md5

c_kind_constant :: 0 // subframe coded as one value
c_kind_raw :: 1 // subframe coded as raw samples
c_kind_fixed :: 2 // subframe coded with a fixed predictor
c_kind_lpc :: 3 // subframe coded with a linear predictor
c_max_encoder_partition_order :: 8 // max Rice partition order of the encoder
c_stream_header_len :: 42 // size of `fLaC`, metadata block header and STREAMINFO

@[params]
pub struct EncoderConfig {
	channels    int = 2
	sample_rate int = 44100
	bits        int = 16 // bits per sample of 4..24
	level       int = 5 // compression level of 0..8
	allocator   mem.Allocator
}

struct SubframePlan {
	kind            int
	order           int
	precision       int
	shift           int
	wasted          int
	partition_order int
	is_rice2        bool
	cost            i64 // bits
	coefs           [c_max_lpc_order]i64
	params          [256]u8 // Rice parameter of each partition
}

pub struct Encoder {
	writer              &io.Writer
	allocator           mem.Allocator
	channels            int
	sample_rate         int
	bits                int
	block_size          int
	max_lpc_order       int
	max_partition_order int
	is_exhaustive       bool
	input               &i64 // `block_size` planar samples per channel
	input_len           int
	mid                 &i64
	side                &i64
	shifted             &i64
	residual            &i64
	window              &f64
	window_len          int
	windowed            &f64
	flac_frame          BitWriter
	plans               [4]SubframePlan
	candidate           SubframePlan
	md5_hasher          md5.Hasher
	md5_digest          [md5.size]u8
	flac_frame_number   i64
	total_pcm_frames    i64
	min_flac_frame_size int
	max_flac_frame_size int
	stream_start        i64
	is_finished         bool
}

// new_encoder writes the stream header to `w`. It returns a heap allocated `Encoder` of `w`.
pub fn new_encoder(w &io.Writer, cfg EncoderConfig) !&Encoder {
	if cfg.channels < 1 || cfg.channels > c_max_channels {
		return error('flac: ${cfg.channels} channels are not supported'@error)
	}
	if cfg.bits < 4 || cfg.bits > 24 {
		return error('flac: ${cfg.bits} bits per sample are not supported'@error)
	}
	if cfg.sample_rate < 1 || cfg.sample_rate >= 1 << 20 {
		return error('flac: sample rate ${cfg.sample_rate} is not supported'@error)
	}
	if cfg.level < 0 || cfg.level > 8 {
		return error('flac: compression level ${cfg.level} is not in 0..8'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	block_size :: if cfg.level < 3 { 1152 } else { 4096 }
	max_lpc_order :: match cfg.level {
		0, 1, 2 { 0 }
		3 { 6 }
		4, 5, 6 { 8 }
		else { 12 }
	}
	max_partition_order :: match cfg.level {
		0 { 3 }
		1, 3, 4 { 4 }
		2, 5 { 5 }
		6, 7 { 6 }
		else { c_max_encoder_partition_order }
	}
	samples_size :: u64(block_size) * 8
	e := &Encoder{
		writer:              w
		allocator:           alloc
		channels:            cfg.channels
		sample_rate:         cfg.sample_rate
		bits:                cfg.bits
		block_size:          block_size
		max_lpc_order:       max_lpc_order
		max_partition_order: max_partition_order
		is_exhaustive:       cfg.level >= 7
		input:               &i64(alloc.alloc(samples_size * u64(cfg.channels)))
		mid:                 &i64(alloc.alloc(samples_size))
		side:                &i64(alloc.alloc(samples_size))
		shifted:             &i64(alloc.alloc(samples_size))
		residual:            &i64(alloc.alloc(samples_size))
		window:              &f64(alloc.alloc(samples_size))
		windowed:            &f64(alloc.alloc(samples_size))
		flac_frame:          BitWriter{
			data: &u8(alloc.alloc(u64(cfg.channels * block_size * 4 + 256)))
		}
		md5_hasher:          md5.make_hasher()
		stream_start:        i64(w.tell())
		@allocator:          alloc
	}
	header := [c_stream_header_len]u8{}
	e.make_stream_header(&header[0])
	w.write(&header[0], c_stream_header_len) or {
		e.free()
		return err
	}
	return e
}

// free frees `e` and all its memory.
pub fn (e &Encoder) free() {
	a :: e.allocator
	a.free(e.input)
	a.free(e.mid)
	a.free(e.side)
	a.free(e.shifted)
	a.free(e.residual)
	a.free(e.window)
	a.free(e.windowed)
	a.free(e.flac_frame.data)
	a.free(e)
}

// write_s32 writes and encodes `pcm_frames` interleaved PCM frames of samples left justified to 32 bits at `src`.
pub fn (e &Encoder) write_s32(src &i32, pcm_frames int) ! {
	shift :: 32 - e.bits
	for f in 0..pcm_frames {
		for ch in 0..e.channels {
			e.input[ch * e.block_size + e.input_len] = i64(src[f * e.channels + ch] >> shift)
		}
		e.input_len++
		if e.input_len == e.block_size {
			e.encode_block()!
		}
	}
}

// write_f32 writes and encodes `pcm_frames` interleaved PCM frames of samples in -1.0..1.0 at `src`.
// It clamps samples that are out of range.
pub fn (e &Encoder) write_f32(src &f32, pcm_frames int) ! {
	full_scale :: i64(1) << (e.bits - 1)
	scale :: f64(full_scale)
	for f in 0..pcm_frames {
		for ch in 0..e.channels {
			v :: f64(src[f * e.channels + ch]) * scale
			sample := if v < 0.0 { i64(v - 0.5) } else { i64(v + 0.5) }
			if sample >= full_scale {
				sample = full_scale - 1
			} else if sample < -full_scale {
				sample = -full_scale
			}
			e.input[ch * e.block_size + e.input_len] = sample
		}
		e.input_len++
		if e.input_len == e.block_size {
			e.encode_block()!
		}
	}
}

// finish finishes the stream. It encodes the buffered PCM frames and writes the final STREAMINFO.
pub fn (e &Encoder) finish() ! {
	if e.is_finished {
		return
	}
	if e.input_len > 0 {
		e.encode_block()!
	}
	e.md5_digest = e.md5_hasher.digest()
	end :: i64(e.writer.tell())
	header := [c_stream_header_len]u8{}
	e.make_stream_header(&header[0])
	e.writer.seek(u64(e.stream_start))!
	e.writer.write(&header[0], c_stream_header_len)!
	e.writer.seek(u64(end))!
	e.is_finished = true
}

// make_stream_header writes `fLaC` and the STREAMINFO block to `dst`.
fn (e &Encoder) make_stream_header(dst &u8) {
	w := BitWriter{
		data: dst
	}
	w.put(0x664C6143, 32) // `fLaC`
	w.put(1, 1)
	w.put(0, 7)
	w.put(u64(c_streaminfo_len), 24)
	w.put(u64(e.block_size), 16)
	w.put(u64(e.block_size), 16)
	w.put(u64(e.min_flac_frame_size), 24)
	w.put(u64(e.max_flac_frame_size), 24)
	w.put(u64(e.sample_rate), 20)
	w.put(u64(e.channels - 1), 3)
	w.put(u64(e.bits - 1), 5)
	w.put(u64(e.total_pcm_frames >> 32), 4)
	w.put(u64(e.total_pcm_frames), 32)
	for b in e.md5_digest {
		w.put(u64(b), 8)
	}
}

// encode_block encodes and writes the buffered PCM frames as one FLAC frame.
fn (e &Encoder) encode_block() ! {
	n :: e.input_len
	bytes_per_sample :: (e.bits + 7) / 8
	for i in 0..n {
		for ch in 0..e.channels {
			v := u64(e.input[ch * e.block_size + i])
			for _ in 0..bytes_per_sample {
				e.md5_hasher.write_byte(u8(v & 0xFF))
				v >>= 8
			}
		}
	}
	// channel code `0..7` independent, `8` left/side, `9` right/side, `10` mid/side
	channel_code := e.channels - 1
	if e.channels == 2 {
		left :: e.input
		right :: &e.input[e.block_size]
		for i in 0..n {
			e.mid[i] = (left[i] + right[i]) >> 1
			e.side[i] = left[i] - right[i]
		}
		e.plan_subframe(left, n, e.bits, &e.plans[0])
		e.plan_subframe(right, n, e.bits, &e.plans[1])
		e.plan_subframe(e.mid, n, e.bits, &e.plans[2])
		e.plan_subframe(e.side, n, e.bits + 1, &e.plans[3])
		left_right :: e.plans[0].cost + e.plans[1].cost
		left_side :: e.plans[0].cost + e.plans[3].cost
		right_side :: e.plans[1].cost + e.plans[3].cost
		mid_side :: e.plans[2].cost + e.plans[3].cost
		channel_code = 1
		best := left_right
		if left_side < best {
			best = left_side
			channel_code = 8
		}
		if right_side < best {
			best = right_side
			channel_code = 9
		}
		if mid_side < best {
			channel_code = 10
		}
	}
	w := &e.flac_frame
	w.len = 0
	w.acc = 0
	w.acc_bits = 0
	w.put(0xFFF8, 16)
	size_code :: block_size_code(n)
	rate_code :: sample_rate_code(e.sample_rate)
	w.put(u64(size_code), 4)
	w.put(u64(rate_code), 4)
	w.put(u64(channel_code), 4)
	w.put(u64(sample_bits_code(e.bits)), 3)
	w.put(0, 1)
	w.put_coded_number(u64(e.flac_frame_number))
	if size_code == 6 {
		w.put(u64(n - 1), 8)
	} else if size_code == 7 {
		w.put(u64(n - 1), 16)
	}
	if rate_code == 12 {
		w.put(u64(e.sample_rate / 1000), 8)
	} else if rate_code == 13 {
		w.put(u64(e.sample_rate), 16)
	} else if rate_code == 14 {
		w.put(u64(e.sample_rate / 10), 16)
	}
	w.put(u64(crc8_update(u8(0), w.data, w.len)), 8)
	if e.channels == 2 {
		left :: e.input
		right :: &e.input[e.block_size]
		match channel_code {
			1 {
				e.write_subframe(left, n, e.bits, &e.plans[0])
				e.write_subframe(right, n, e.bits, &e.plans[1])
			}
			8 {
				e.write_subframe(left, n, e.bits, &e.plans[0])
				e.write_subframe(e.side, n, e.bits + 1, &e.plans[3])
			}
			9 {
				e.write_subframe(e.side, n, e.bits + 1, &e.plans[3])
				e.write_subframe(right, n, e.bits, &e.plans[1])
			}
			else {
				e.write_subframe(e.mid, n, e.bits, &e.plans[2])
				e.write_subframe(e.side, n, e.bits + 1, &e.plans[3])
			}
		}
	} else {
		for ch in 0..e.channels {
			samples :: &e.input[ch * e.block_size]
			e.plan_subframe(samples, n, e.bits, &e.plans[0])
			e.write_subframe(samples, n, e.bits, &e.plans[0])
		}
	}
	w.align_byte()
	w.put(u64(crc16_update(u16(0), w.data, w.len)), 16)
	e.writer.write(w.data, w.len)!
	if e.min_flac_frame_size == 0 || w.len < e.min_flac_frame_size {
		e.min_flac_frame_size = w.len
	}
	if w.len > e.max_flac_frame_size {
		e.max_flac_frame_size = w.len
	}
	e.flac_frame_number++
	e.total_pcm_frames += i64(n)
	e.input_len = 0
}

fn block_size_code(n int) int {
	for code in 1..16 {
		if c_block_sizes[code] == n {
			return code
		}
	}
	return if n <= 256 { 6 } else { 7 }
}

fn sample_rate_code(rate int) int {
	for code in 1..12 {
		if c_sample_rates[code] == rate {
			return code
		}
	}
	if rate % 1000 == 0 && rate <= 255000 {
		return 12
	}
	if rate <= 65535 {
		return 13
	}
	if rate % 10 == 0 && rate <= 655350 {
		return 14
	}
	return 0
}

fn sample_bits_code(sample_bits int) int {
	for code in 1..8 {
		if c_sample_bits[code] == sample_bits {
			return code
		}
	}
	return 0
}

// plan_subframe plans the smallest coding of the `n` samples of `sample_bits` bits at `x` and saves it in `plan`.
fn (e &Encoder) plan_subframe(x &i64, n int, sample_bits int, plan &SubframePlan) {
	is_constant := true
	all_bits := u64(0)
	for i in 0..n {
		if x[i] != x[0] {
			is_constant = false
		}
		all_bits |= u64(x[i])
	}
	plan.wasted = 0
	plan.order = 0
	if is_constant {
		plan.kind = c_kind_constant
		plan.cost = i64(8 + sample_bits)
		return
	}
	wasted := bits.trailing_zeros_64(all_bits)
	if wasted >= sample_bits {
		wasted = sample_bits - 1
	}
	src := x
	header_bits := i64(8)
	if wasted > 0 {
		for i in 0..n {
			e.shifted[i] = x[i] >> wasted
		}
		src = e.shifted
		header_bits += i64(wasted)
	}
	value_bits :: sample_bits - wasted
	plan.wasted = wasted
	plan.kind = c_kind_raw
	plan.cost = header_bits + i64(n) * i64(value_bits)
	// fixed predictor with the smallest sum of absolute residuals
	max_fixed :: if n - 1 < c_max_fixed_order { n - 1 } else { c_max_fixed_order }
	best_order := 0
	best_sum := u64(0)
	for order in 0..max_fixed + 1 {
		fixed_residual(src, n, order, e.residual)
		sum := u64(0)
		for i in max_fixed..n {
			value :: e.residual[i]
			sum += u64(if value < 0 { -value } else { value })
		}
		if order == 0 || sum < best_sum {
			best_sum = sum
			best_order = order
		}
	}
	fixed_residual(src, n, best_order, e.residual)
	candidate := &e.candidate
	rice_bits :: e.plan_rice(e.residual, n, best_order, candidate)
	cost :: header_bits + i64(best_order * value_bits) + rice_bits
	if cost < plan.cost {
		e.keep_candidate(plan, c_kind_fixed, best_order, cost)
	}
	if e.max_lpc_order > 0 && n > e.max_lpc_order * 2 {
		e.plan_lpc(src, n, value_bits, header_bits, plan)
	}
}

// keep_candidate copies the residual coding of `e.candidate` to `plan` and sets its predictor.
fn (e &Encoder) keep_candidate(plan &SubframePlan, kind int, order int, cost i64) {
	candidate :: &e.candidate
	plan.kind = kind
	plan.order = order
	plan.cost = cost
	plan.partition_order = candidate.partition_order
	plan.is_rice2 = candidate.is_rice2
	plan.precision = candidate.precision
	plan.shift = candidate.shift
	for i in 0..1 << candidate.partition_order {
		plan.params[i] = candidate.params[i]
	}
	for i in 0..order {
		plan.coefs[i] = candidate.coefs[i]
	}
}

// plan_lpc plans the linear predictor coding of `src` in `plan` if it is smaller than `plan.cost`.
fn (e &Encoder) plan_lpc(src &i64, n int, value_bits int, header_bits i64, plan &SubframePlan) {
	if n != e.window_len {
		make_tukey_window(e.window, n)
		e.window_len = n
	}
	for i in 0..n {
		e.windowed[i] = f64(src[i]) * e.window[i]
	}
	max_order :: e.max_lpc_order
	autocorrelation := [c_max_lpc_order + 1]f64{}
	for lag in 0..max_order + 1 {
		sum := 0.0
		for i in lag..n {
			sum += e.windowed[i] * e.windowed[i - lag]
		}
		autocorrelation[lag] = sum
	}
	if autocorrelation[0] <= 0.0 {
		return
	}
	lpc := [c_max_lpc_order * c_max_lpc_order]f64{}
	errors := [c_max_lpc_order]f64{}
	orders :: levinson_durbin(&autocorrelation[0], max_order, &lpc[0], &errors[0])
	if orders == 0 {
		return
	}
	precision :: lpc_precision(n)
	first_order := 1
	last_order := orders
	if !e.is_exhaustive {
		// order with the smallest expected size
		best_bits := 0.0
		for order in 1..orders + 1 {
			expected :: expected_residual_bits(errors[order - 1], n)
			total :: expected * f64(n - order) + f64(order * (value_bits + precision))
			if order == 1 || total < best_bits {
				best_bits = total
				first_order = order
			}
		}
		last_order = first_order
	}
	candidate := &e.candidate
	for order in first_order..last_order + 1 {
		if !quantize_lpc(&lpc[(order - 1) * c_max_lpc_order], order, precision, candidate) {
			continue
		}
		lpc_residual(src, n, &candidate.coefs[0], order, candidate.shift, e.residual)
		rice_bits :: e.plan_rice(e.residual, n, order, candidate)
		cost :: header_bits + i64(order * value_bits) + 9 + i64(order * precision) + rice_bits
		if cost < plan.cost {
			e.keep_candidate(plan, c_kind_lpc, order, cost)
		}
	}
}

// expected_residual_bits returns the expected bits per residual sample for prediction error `error_energy`.
fn expected_residual_bits(error_energy f64, n int) f64 {
	if error_energy <= 0.0 {
		return 0.0
	}
	bits_per_sample :: 0.5 * math.log2(0.5 * error_energy / f64(n))
	return if bits_per_sample < 0.0 { 0.0 } else { bits_per_sample }
}

// make_tukey_window writes a Tukey window of `n` samples to `window`. The window tapers over half of its length.
fn make_tukey_window(window &f64, n int) {
	taper :: n / 4
	for i in 0..n {
		window[i] = 1.0
		if taper > 0 {
			if i < taper {
				window[i] = 0.5 * (1.0 - math.cos(math.pi * f64(i) / f64(taper)))
			} else if i >= n - taper {
				window[i] = 0.5 * (1.0 - math.cos(math.pi * f64(n - 1 - i) / f64(taper)))
			}
		}
	}
}

// levinson_durbin solves predictors of orders 1..`max_order` of `autocorrelation` and returns number of orders solved.
// Coefficients of order `k` are at `lpc[(k - 1) * c_max_lpc_order]`. Its prediction error is at `errors[k - 1]`.
fn levinson_durbin(autocorrelation &f64, max_order int, lpc &f64, errors &f64) int {
	coefs := [c_max_lpc_order + 1]f64{}
	previous := [c_max_lpc_order + 1]f64{}
	error_energy := autocorrelation[0]
	for order in 1..max_order + 1 {
		acc := autocorrelation[order]
		for j in 1..order {
			acc -= coefs[j] * autocorrelation[order - j]
		}
		reflection :: acc / error_energy
		for j in 1..order {
			previous[j] = coefs[j]
		}
		coefs[order] = reflection
		for j in 1..order {
			coefs[j] = previous[j] - reflection * previous[order - j]
		}
		error_energy *= 1.0 - reflection * reflection
		for j in 0..order {
			lpc[(order - 1) * c_max_lpc_order + j] = coefs[j + 1]
		}
		errors[order - 1] = error_energy
		if error_energy <= 0.0 {
			return order
		}
	}
	return max_order
}

// lpc_precision returns the coefficient precision in bits for blocks of `n` samples.
fn lpc_precision(n int) int {
	if n <= 192 {
		return 7
	}
	if n <= 384 {
		return 8
	}
	if n <= 576 {
		return 9
	}
	if n <= 1152 {
		return 10
	}
	if n <= 2304 {
		return 11
	}
	if n <= 4608 {
		return 12
	}
	return 13
}

// quantize_lpc quantizes `order` coefficients at `lpc` to `precision` bits and saves them in `plan`.
// It returns `false` if they can not be quantized.
fn quantize_lpc(lpc &f64, order int, precision int, plan &SubframePlan) bool {
	max_abs := 0.0
	for i in 0..order {
		value :: if lpc[i] < 0.0 { -lpc[i] } else { lpc[i] }
		if value > max_abs {
			max_abs = value
		}
	}
	if max_abs <= 0.0 {
		return false
	}
	// `max_abs` is below `2^exponent`
	exponent :: int(math.floor(math.log2(max_abs))) + 1
	shift := precision - 1 - exponent
	if shift > 15 {
		shift = 15
	} else if shift < 0 {
		return false
	}
	max_coef :: (i64(1) << (precision - 1)) - 1
	min_coef :: -(i64(1) << (precision - 1))
	scale :: f64(i64(1) << shift)
	carry := 0.0
	for i in 0..order {
		carry += lpc[i] * scale
		rounded := i64(math.round(carry))
		if rounded > max_coef {
			rounded = max_coef
		} else if rounded < min_coef {
			rounded = min_coef
		}
		carry -= f64(rounded)
		plan.coefs[i] = rounded
	}
	plan.precision = precision
	plan.shift = shift
	return true
}

// fixed_residual writes the residual of the fixed predictor of `order` for the `n` samples at `x` to `out`.
fn fixed_residual(x &i64, n int, order int, out &i64) {
	for i in 0..order {
		out[i] = x[i]
	}
	match order {
		0 {
			for i in 0..n {
				out[i] = x[i]
			}
		}
		1 {
			for i in 1..n {
				out[i] = x[i] - x[i - 1]
			}
		}
		2 {
			for i in 2..n {
				out[i] = x[i] - 2 * x[i - 1] + x[i - 2]
			}
		}
		3 {
			for i in 3..n {
				out[i] = x[i] - 3 * x[i - 1] + 3 * x[i - 2] - x[i - 3]
			}
		}
		else {
			for i in 4..n {
				out[i] = x[i] - 4 * x[i - 1] + 6 * x[i - 2] - 4 * x[i - 3] + x[i - 4]
			}
		}
	}
}

// lpc_residual writes the residual of the linear predictor for the `n` samples at `x` to `out`.
fn lpc_residual(x &i64, n int, coefs &i64, order int, shift int, out &i64) {
	for i in 0..order {
		out[i] = x[i]
	}
	for i in order..n {
		sum := i64(0)
		for j in 0..order {
			sum += coefs[j] * x[i - 1 - j]
		}
		out[i] = x[i] - (sum >> shift)
	}
}

// plan_rice plans the partitioned Rice coding of `residual` samples `order`..`n` in `plan`.
// It returns size of the coding in bits.
fn (e &Encoder) plan_rice(residual &i64, n int, order int, plan &SubframePlan) i64 {
	max_order := e.max_partition_order
	for max_order > 0 && ((n >> max_order) << max_order != n || (n >> max_order) < order) {
		max_order--
	}
	// sums of the unsigned mapped residuals of all partitions of `max_order` and the merged sums of each lower order
	sums := [256]u64{}
	partition_len :: n >> max_order
	for p in 0..1 << max_order {
		start :: if p == 0 { order } else { p * partition_len }
		sum := u64(0)
		for i in start..(p + 1) * partition_len {
			value :: residual[i]
			sum += if value < 0 { u64(-(value + 1)) * 2 + 1 } else { u64(value) * 2 }
		}
		sums[p] = sum
	}
	params := [256]u8{}
	best_bits := i64(-1)
	for partition_order := max_order; partition_order >= 0; partition_order-- {
		partitions :: 1 << partition_order
		size :: n >> partition_order
		total := i64(0)
		max_param := 0
		for p in 0..partitions {
			count :: if p == 0 { size - order } else { size }
			param := 0
			param_bits := rice_cost(sums[p], count, 0)
			for k in 1..31 {
				k_bits :: rice_cost(sums[p], count, k)
				if k_bits > param_bits {
					break
				}
				param = k
				param_bits = k_bits
			}
			params[p] = u8(param)
			if param > max_param {
				max_param = param
			}
			total += param_bits
		}
		total += i64(partitions * (if max_param > 14 { 5 } else { 4 }))
		if best_bits < 0 || total < best_bits {
			best_bits = total
			plan.partition_order = partition_order
			plan.is_rice2 = max_param > 14
			for p in 0..partitions {
				plan.params[p] = params[p]
			}
		}
		for p in 0..partitions / 2 {
			sums[p] = sums[2 * p] + sums[2 * p + 1]
		}
	}
	return best_bits + 6
}

// rice_cost returns the size of `count` Rice coded values with parameter `k` whose unsigned mapped sum is `sum`.
@[inline]
fn rice_cost(sum u64, count int, k int) i64 {
	return i64(count) * i64(k + 1) + i64(sum >> u64(k))
}

// write_subframe writes the `n` samples of `sample_bits` bits at `x` coded as `plan`.
fn (e &Encoder) write_subframe(x &i64, n int, sample_bits int, plan &SubframePlan) {
	w := &e.flac_frame
	type_code :: match plan.kind {
		c_kind_constant { 0 }
		c_kind_raw { 1 }
		c_kind_fixed { 8 + plan.order }
		else { 31 + plan.order }
	}
	w.put(u64(type_code), 7)
	if plan.wasted > 0 {
		w.put(1, 1)
		w.put_unary(u64(plan.wasted - 1))
	} else {
		w.put(0, 1)
	}
	value_bits :: sample_bits - plan.wasted
	src := x
	if plan.wasted > 0 {
		for i in 0..n {
			e.shifted[i] = x[i] >> plan.wasted
		}
		src = e.shifted
	}
	if plan.kind == c_kind_constant {
		w.put_signed(src[0], value_bits)
		return
	}
	if plan.kind == c_kind_raw {
		for i in 0..n {
			w.put_signed(src[i], value_bits)
		}
		return
	}
	for i in 0..plan.order {
		w.put_signed(src[i], value_bits)
	}
	if plan.kind == c_kind_fixed {
		fixed_residual(src, n, plan.order, e.residual)
	} else {
		w.put(u64(plan.precision - 1), 4)
		w.put_signed(i64(plan.shift), 5)
		for i in 0..plan.order {
			w.put_signed(plan.coefs[i], plan.precision)
		}
		lpc_residual(src, n, &plan.coefs[0], plan.order, plan.shift, e.residual)
	}
	param_bits :: if plan.is_rice2 { 5 } else { 4 }
	w.put(if plan.is_rice2 { u64(1) } else { u64(0) }, 2)
	w.put(u64(plan.partition_order), 4)
	partition_len :: n >> plan.partition_order
	pos := plan.order
	for p in 0..1 << plan.partition_order {
		k :: int(plan.params[p])
		w.put(u64(k), param_bits)
		for pos < (p + 1) * partition_len {
			w.put_rice(e.residual[pos], k)
			pos++
		}
	}
}
