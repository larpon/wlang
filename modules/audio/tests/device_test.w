$import audio

struct Recorded {
	calls      int
	pcm_frames int
	sum        f32
}

fn tone_callback(d &audio.Device, output &void, input &void, pcm_frames int) {
	rec := &Recorded(d.user_data)
	rec.calls++
	rec.pcm_frames += pcm_frames
	out := &i16(output)
	channels :: d.playback.channels
	for f in 0..pcm_frames {
		for ch in 0..channels {
			out[f * channels + ch] = i16(16384)
		}
	}
	if input != nil {
		inp := &f32(input)
		for i in 0..pcm_frames * d.capture.channels {
			rec.sum += inp[i]
		}
	}
}

fn test_null_playback_converted() {
	rec := Recorded{}
	ctx := audio.new_context(backends: [audio.BackendKind.null]) or { panic(err.msg()) }
	d := ctx.new_device(
		device_type:       .playback
		sample_rate:       24000
		period_pcm_frames: 100
		manual_processing: true
		playback:          audio.DeviceStreamConfig{
			format:   .s16
			channels: 1
		}
		data_callback:     tone_callback
		user_data:         &rec
	) or { panic(err.msg()) }
	assert d.backend() == .null
	assert d.playback.internal_sample_rate == 24000
	// the backend plays f32 and the client s16
	assert d.playback_format().channels == 1 && d.playback.internal_format == .f32
	d.start() or { panic(err.msg()) }
	assert d.is_started()
	out := []f32{len: 2 * 250}
	d.process(out.data, nil, 250)
	assert rec.calls == 3 && rec.pcm_frames == 300
	assert out[0] > f32(0.49) && out[0] < f32(0.51) && out[1] == out[0] && out[249] == out[0]
	d.set_master_volume(f32(0.5))
	d.process(out.data, nil, 150)
	// cache contains 50 frames at full volume
	assert out[49] == out[0]
	assert out[149] < f32(0.26)
	d.stop() or { panic(err.msg()) }
	assert d.get_state() == .stopped
	d.free()
	ctx.free()
}

fn test_null_duplex() {
	rec := Recorded{}
	ctx := audio.new_context(backends: [audio.BackendKind.null]) or { panic(err.msg()) }
	assert ctx.devices(.playback).len == 1
	d := ctx.new_device(
		device_type:       .duplex
		sample_rate:       48000
		period_pcm_frames: 64
		manual_processing: true
		playback:          audio.DeviceStreamConfig{
			format: .s16
		}
		capture:           audio.DeviceStreamConfig{
			format: .f32
		}
		data_callback:     tone_callback
		user_data:         &rec
	) or { panic(err.msg()) }
	d.start() or { panic(err.msg()) }
	input := []f32{len: 128 * 2}
	for i in 0..input.len {
		input[i] = f32(0.25)
	}
	output := []f32{len: 128 * 2}
	d.process(nil, input.data, 128)
	d.process(output.data, nil, 128)
	assert rec.calls == 2
	assert rec.sum == f32(0.25 * 128 * 2)
	d.free()
	ctx.free()
}
