$import audio
$import math

// tone_gain returns the output RMS / input RMS of `flt` for a sine of `freq` Hz at 48 kHz.
fn tone_gain(flt &audio.Filter, freq f64) f64 {
	pcm_frames :: 4800
	src := []f32{len: pcm_frames}
	for i in 0..pcm_frames {
		src[i] = f32(math.sin(audio.c_tau * freq * f64(i) / 48000.0))
	}
	dst := []f32{len: pcm_frames}
	flt.process(dst.data, src.data, pcm_frames)
	// skip settling of first half
	gain :: f64(audio.rms_f32(&dst[pcm_frames / 2], pcm_frames / 2, 1, 0)) / f64(audio.rms_f32(&src[pcm_frames / 2], pcm_frames / 2, 1, 0))
	src.free()
	dst.free()
	return gain
}

fn test_lowpass_highpass() {
	lpf := audio.make_filter(filter_type: .lowpass, channels: 1, sample_rate: 48000, cutoff: 1000.0, order: 4) or {
		panic(err.msg())
	}
	assert tone_gain(&lpf, 100.0) > 0.95
	assert tone_gain(&lpf, 8000.0) < 0.01
	r :: lpf.response_db(1000.0)
	assert r > -3.2 && r < -2.8
	hpf := audio.make_filter(filter_type: .highpass, channels: 1, sample_rate: 48000, cutoff: 1000.0, order: 3) or {
		panic(err.msg())
	}
	assert tone_gain(&hpf, 100.0) < 0.01
	assert tone_gain(&hpf, 8000.0) > 0.95
}

fn test_eq_shapes() {
	notch := audio.make_filter(filter_type: .notch, channels: 1, sample_rate: 48000, cutoff: 1000.0, q: 2.0) or {
		panic(err.msg())
	}
	assert tone_gain(&notch, 1000.0) < 0.05
	assert tone_gain(&notch, 100.0) > 0.95
	peak := audio.make_filter(filter_type: .peaking, channels: 1, sample_rate: 48000, cutoff: 1000.0, gain_db: 6.0) or {
		panic(err.msg())
	}
	assert math.abs(peak.response_db(1000.0) - 6.0) < 0.01
	low := audio.make_filter(filter_type: .lowshelf, channels: 1, sample_rate: 48000, cutoff: 200.0, gain_db: -12.0) or {
		panic(err.msg())
	}
	assert math.abs(low.response_db(10.0) + 12.0) < 0.1
	assert math.abs(low.response_db(10000.0)) < 0.1
	high := audio.make_filter(filter_type: .highshelf, channels: 1, sample_rate: 48000, cutoff: 5000.0, gain_db: 9.0) or {
		panic(err.msg())
	}
	assert math.abs(high.response_db(20000.0) - 9.0) < 0.3
	bpf := audio.make_filter(filter_type: .bandpass, channels: 1, sample_rate: 48000, cutoff: 2000.0, q: 4.0, order: 4) or {
		panic(err.msg())
	}
	assert math.abs(bpf.response_db(2000.0)) < 0.1
	assert bpf.response_db(200.0) < -30.0
	audio.make_filter(filter_type: .notch, order: 4) or { return }
	assert false
}

fn test_waveforms() {
	w := audio.make_waveform(waveform_type: .square, channels: 2, sample_rate: 8, frequency: 2.0) or { panic(err.msg()) }
	dst := []f32{len: 8}
	assert w.read(dst.data, 4) == 4
	assert dst[0] == f32(1.0) && dst[1] == f32(1.0) && dst[2] == f32(1.0) && dst[4] == f32(-1.0)
	w.set_type(.sawtooth)
	w.seek(i64(0))
	w.read(dst.data, 2)
	assert dst[0] == f32(-1.0) && dst[2] == f32(-0.5)
	s := audio.make_waveform(channels: 1, sample_rate: 48000, frequency: 1000.0) or { panic(err.msg()) }
	buf := []f32{len: 48}
	s.read(buf.data, 48)
	assert buf[12] > f32(0.999)
	rms :: audio.rms_f32(buf.data, 48, 1, 0)
	assert rms > f32(0.70) && rms < f32(0.71)
	buf.free()
	dst.free()
}

fn test_noise() {
	for t in [audio.NoiseType.white, .pink, .brownian] {
		n := audio.make_noise(noise_type: t, channels: 2) or { panic(err.msg()) }
		buf := []f32{len: 2000}
		n.read(buf.data, 1000)
		assert audio.peak_f32(buf.data, 1000, 2, 0) <= f32(1.0)
		assert audio.rms_f32(buf.data, 1000, 2, 1) > f32(0.01)
		assert buf[0] != buf[1]
		buf.free()
	}
}

fn test_gainer_fader_panner() {
	g := audio.make_gainer(1, 4)
	g.set_gain(f32(0.0))
	buf := [f32(1.0), 1.0, 1.0, 1.0, 1.0, 1.0]
	g.process(buf.data, buf.data, 6)
	assert buf[0] == f32(0.75) && buf[3] == f32(0.0) && buf[5] == f32(0.0)
	fd := audio.Fader{
		channels: 1
	}
	fd.set_fade(f32(1.0), f32(0.0), i64(4))
	ones := [f32(1.0), 1.0, 1.0, 1.0, 1.0]
	fd.process(ones.data, ones.data, 5)
	assert ones[0] == f32(1.0) && ones[2] == f32(0.5) && ones[4] == f32(0.0)
	assert !fd.is_fading()
	p := audio.Panner{
		pan: f32(1.0)
	}
	lr := [f32(1.0), 0.5]
	p.process(lr.data, lr.data, 1)
	assert lr[0] == f32(0.0) && lr[1] == f32(0.5)
	p.mode = .pan
	lr2 := [f32(1.0), 0.5]
	p.process(lr2.data, lr2.data, 1)
	assert lr2[0] == f32(0.0) && lr2[1] == f32(1.5)
	gains :: audio.pan_gains(f32(0.0))
	assert math.abs(f64(gains[0] - gains[1])) < 1e-6
}

fn test_delay_echo() {
	d := audio.new_delay(channels: 1, delay_pcm_frames: 3, decay: 0.5, dry: 0.0) or { panic(err.msg()) }
	buf := []f32{len: 10}
	buf[0] = f32(1.0)
	d.process(buf.data, buf.data, 10)
	assert buf[3] == f32(1.0) && buf[6] == f32(0.5) && buf[9] == f32(0.25)
	assert buf[0] == f32(0.0)
	d.free()
	buf.free()
}

fn test_effects_run() {
	pcm_frames :: 2000
	src := []f32{len: pcm_frames * 2}
	w := audio.make_waveform(channels: 2, sample_rate: 48000, frequency: 440.0, amplitude: 0.5) or { panic(err.msg()) }
	w.read(src.data, pcm_frames)
	dst := []f32{len: pcm_frames * 2}
	r := audio.new_reverb(sample_rate: 48000) or { panic(err.msg()) }
	r.process(dst.data, src.data, pcm_frames)
	assert audio.rms_f32(dst.data, pcm_frames, 2, 0) > f32(0.3)
	r.free()
	c := audio.new_chorus() or { panic(err.msg()) }
	c.process(dst.data, src.data, pcm_frames)
	c.free()
	ph := audio.make_phaser() or { panic(err.msg()) }
	ph.process(dst.data, src.data, pcm_frames)
	t := audio.Tremolo{}
	t.process(dst.data, src.data, pcm_frames)
	dist := audio.Distortion{
		distortion_type: .hard_clip
		drive:           f32(4.0)
	}
	dist.process(dst.data, src.data, pcm_frames)
	assert audio.peak_f32(dst.data, pcm_frames, 2, 0) <= f32(1.0)
	crush := audio.Distortion{
		distortion_type: .bitcrush
		bits:            2
		downsample:      4
	}
	crush.process(dst.data, src.data, pcm_frames)
	assert dst[0] == dst[2] && dst[2] == dst[4]
	// after its attack, a limiter keeps a +6 dB sine below -1 dB
	lim := audio.make_limiter(2, 48000, f32(-1.0)) or { panic(err.msg()) }
	for i in 0..pcm_frames * 2 {
		src[i] *= f32(4.0)
	}
	lim.process(dst.data, src.data, pcm_frames)
	assert audio.peak_f32(&dst[pcm_frames], pcm_frames / 2, 2, 0) < f32(0.92)
	assert lim.gain_reduction_db > f32(5.0)
	ps := audio.new_pitch_shifter(channels: 2, semitones: 12.0) or { panic(err.msg()) }
	ps.process(dst.data, src.data, pcm_frames)
	ps.free()
	src.free()
	dst.free()
}
