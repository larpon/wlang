$import audio
$import math

fn sine(pcm_frames int, freq f64, rate int) []f32 {
	buf := []f32{len: pcm_frames}
	for i in 0..pcm_frames {
		buf[i] = f32(math.sin(audio.c_tau * freq * f64(i) / f64(rate)))
	}
	return buf
}

// max_error returns the largest difference of `dst` to a 1 kHz sine at 48 kHz delayed by `delay` frames.
fn max_error(dst []f32, delay f64) f64 {
	err := 0.0
	for i in 200..800 {
		ref :: math.sin(audio.c_tau * 1000.0 * (f64(i) - delay) / 48000.0)
		d :: math.abs(f64(dst[i]) - ref)
		if d > err {
			err = d
		}
	}
	return err
}

fn check_resampler(algorithm audio.ResampleAlgorithm) {
	r := audio.new_resampler(channels: 1, sample_rate_in: 44100, sample_rate_out: 48000, algorithm: algorithm) or {
		panic(err.msg())
	}
	src := sine(4410, 1000.0, 44100)
	dst := []f32{len: 6000}
	res := r.process(src.data, 4410, dst.data, 6000)
	assert res.pcm_frames_in == 4410
	expected :: 4800
	assert res.pcm_frames_out >= expected - 20 && res.pcm_frames_out <= expected + 2
	// compare against a 1 kHz sine at 48 kHz at the delay that fits best, first in whole and then in 1/100 frames
	coarse := 0.0
	best := max_error(dst, 0.0)
	for step in 1..40 {
		e :: max_error(dst, f64(step))
		if e < best {
			best = e
			coarse = f64(step)
		}
	}
	for step in -100..100 {
		e :: max_error(dst, coarse + f64(step) * 0.01)
		if e < best {
			best = e
		}
	}
	limit :: if algorithm == .sinc { 0.002 } else { 0.02 }
	assert best < limit, 'max error ${best}'
	r.free()
	src.free()
	dst.free()
}

fn test_linear_and_sinc() {
	check_resampler(.linear)
	check_resampler(.sinc)
}

fn test_chunked_equals_whole() {
	src := sine(1000, 440.0, 48000)
	whole := audio.new_resampler(channels: 1, sample_rate_in: 48000, sample_rate_out: 22050, algorithm: .sinc) or {
		panic(err.msg())
	}
	a := []f32{len: 600}
	ra := whole.process(src.data, 1000, a.data, 600)
	parts := audio.new_resampler(channels: 1, sample_rate_in: 48000, sample_rate_out: 22050, algorithm: .sinc) or {
		panic(err.msg())
	}
	b := []f32{len: 600}
	consumed := 0
	produced := 0
	for consumed < 1000 {
		n := 1000 - consumed
		if n > 37 {
			n = 37
		}
		rb := parts.process(&src[consumed], n, &b[produced], 600 - produced)
		consumed += rb.pcm_frames_in
		produced += rb.pcm_frames_out
	}
	assert produced == ra.pcm_frames_out
	for i in 0..produced {
		assert a[i] == b[i]
	}
	assert whole.required_input_pcm_frames(100) <= whole.expected_output_pcm_frames(1000)
	whole.free()
	parts.free()
	src.free()
	a.free()
	b.free()
}

fn test_data_converter() {
	dc := audio.new_data_converter(
		format_in:       .s16
		format_out:      .f32
		channels_in:     1
		channels_out:    2
		sample_rate_in:  24000
		sample_rate_out: 48000
	) or { panic(err.msg()) }
	src := []i16{len: 240}
	for i in 0..240 {
		src[i] = i16(10000)
	}
	dst := []f32{len: 1000}
	res := dc.process(src.data, 240, dst.data, 500)
	assert res.pcm_frames_in == 240
	assert res.pcm_frames_out >= 478 && res.pcm_frames_out <= 481
	v :: dst[200 * 2]
	assert v > f32(0.30) && v < f32(0.31)
	assert dst[200 * 2] == dst[200 * 2 + 1]
	dc.free()
	pass := audio.new_data_converter() or { panic(err.msg()) }
	assert pass.is_passthrough()
	pass.free()
	src.free()
	dst.free()
}

fn test_ring_buffer() {
	rb := audio.new_ring_buffer(4, 2) or { panic(err.msg()) }
	src := [f32(1), 2, 3, 4, 5, 6, 7, 8, 9, 10]
	assert rb.write(src.data, 3) == 3
	dst := []f32{len: 10}
	assert rb.read(dst.data, 2) == 2
	assert dst[3] == f32(4.0)
	assert rb.write(src.data, 5) == 3
	assert rb.available_read() == 4
	assert rb.read(dst.data, 10) == 4
	assert dst[0] == f32(5.0) && dst[2] == f32(1.0) && dst[7] == f32(6.0)
	rb.free()
	dst.free()
}
