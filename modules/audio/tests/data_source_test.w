$import audio

fn ramp(pcm_frames int) []f32 {
	data := []f32{len: pcm_frames}
	for i in 0..pcm_frames {
		data[i] = f32(i)
	}
	return data
}

fn test_buffer_range_loop_chain() {
	data := ramp(10)
	b := audio.new_audio_buffer(channels: 1, sample_rate: 100, data: data) or { panic(err.msg()) }
	ds := b.data_source()
	assert ds.length() == i64(10)
	dst := []f32{len: 32}
	r := ds.read(dst.data, 4)
	assert r.pcm_frames == 4 && !r.at_end && dst[3] == f32(3.0)
	ds.set_looping(true)
	ds.set_loop_points(i64(2), i64(6)) or { panic(err.msg()) }
	r2 := ds.read(dst.data, 6)
	assert r2.pcm_frames == 6 && r2.looped
	// 4 5 | 2 3 4 5
	assert dst[0] == f32(4.0) && dst[1] == f32(5.0) && dst[2] == f32(2.0) && dst[5] == f32(5.0)
	ds.set_looping(false)
	ds.set_range(i64(1), i64(8)) or { panic(err.msg()) }
	ds.seek(i64(1)) or { panic(err.msg()) }
	data2 := ramp(3)
	b2 := audio.new_audio_buffer(channels: 1, sample_rate: 100, data: data2) or { panic(err.msg()) }
	next := b2.data_source()
	ds.set_next(&next)
	r3 := ds.read(dst.data, 20)
	assert r3.pcm_frames == 10 && r3.at_end
	assert dst[0] == f32(1.0) && dst[6] == f32(7.0) && dst[7] == f32(0.0) && dst[9] == f32(2.0)
	b.free()
	b2.free()
	data.free()
	data2.free()
	dst.free()
}

fn test_generator_sources() {
	w := audio.make_waveform(channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	ds := w.data_source()
	dst := []f32{len: 64}
	assert ds.read(dst.data, 64).pcm_frames == 64
	assert ds.format().sample_rate == 48000
	n := audio.make_noise(channels: 1) or { panic(err.msg()) }
	nds := n.data_source(44100)
	assert nds.format().sample_rate == 44100
	assert nds.read(dst.data, 64).pcm_frames == 64
	dst.free()
}
