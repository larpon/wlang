$import audio
$import os

struct Events {
	started   int
	stopped   int
	ended     int
	looped    int
	fade_done int
	seeked    int
}

fn on_event(user_data &void, s &audio.Sound, event audio.SoundEvent) {
	ev := &Events(user_data)
	match event {
		.started { ev.started++ }
		.stopped { ev.stopped++ }
		.ended { ev.ended++ }
		.looped { ev.looped++ }
		.fade_done { ev.fade_done++ }
		.seeked { ev.seeked++ }
		.loaded {}
	}
}

fn constant_source(pcm_frames int, v f32) &audio.AudioBuffer {
	data := []f32{len: pcm_frames}
	for i in 0..pcm_frames {
		data[i] = v
	}
	return audio.new_audio_buffer(channels: 1, sample_rate: 48000, data: data, copy: true) or { panic(err.msg()) }
}

fn test_sound_lifecycle_and_events() {
	e := audio.new_engine(no_device: true, channels: 2, sample_rate: 48000) or { panic(err.msg()) }
	buf := constant_source(1000, f32(0.5))
	ds := buf.data_source()
	ev := Events{}
	s := e.new_sound_from_data_source(&ds, callback: on_event, user_data: &ev, no_spatialization: true) or {
		panic(err.msg())
	}
	out := []f32{len: 2 * 2048}
	e.read(out.data, 256)
	assert out[0] == f32(0.0) && ev.started == 0
	s.start()
	e.read(out.data, 512)
	assert ev.started == 1
	assert out[0] == f32(0.5) && out[1] == f32(0.5)
	s.set_volume(f32(0.5))
	e.read(out.data, 512)
	assert out[2 * 400 + 1] == f32(0.25)
	e.read(out.data, 512)
	assert ev.ended == 1 && s.has_ended() && ev.stopped == 1
	s.set_looping(true)
	s.start()
	assert s.get_cursor() == i64(0)
	e.read(out.data, 1500)
	assert ev.looped == 1 && ev.started == 2
	s.stop_with_fade(i64(100))
	e.read(out.data, 200)
	assert ev.fade_done == 1 && !s.is_playing()
	s.seek(i64(10)) or { panic(err.msg()) }
	// restart after end seek
	assert ev.seeked == 2 && s.get_cursor() == i64(10)
	s.free()
	buf.free()
	e.free()
}

fn test_groups_pitch_schedule_and_spatial() {
	e := audio.new_engine(no_device: true, channels: 2, sample_rate: 48000) or { panic(err.msg()) }
	group := e.new_sound_group() or { panic(err.msg()) }
	group.set_volume(f32(0.5))
	group.set_pan(f32(-1.0))
	buf := constant_source(48000, f32(1.0))
	ds := buf.data_source()
	s := e.new_sound_from_data_source(&ds, group: group, no_spatialization: true) or { panic(err.msg()) }
	s.set_pitch(f32(2.0))
	s.set_start_time(i64(100))
	s.start()
	out := []f32{len: 2 * 1024}
	e.read(out.data, 1024)

	assert out[2 * 99] == f32(0.0) && out[2 * 100] > f32(0.0) && out[2 * 900 + 1] == f32(0.0)
	assert out[2 * 900] > f32(0.499) && out[2 * 900] < f32(0.501)
	assert s.get_cursor() > i64(1800)
	// spatialized sound to the right is louder on the right
	w := audio.make_waveform(channels: 1, sample_rate: 48000, waveform_type: .square) or { panic(err.msg()) }
	wds := w.data_source()
	sp := e.new_sound_from_data_source(&wds) or { panic(err.msg()) }
	sp.set_position(audio.vec3(5.0, 0.0, 0.0))
	sp.start()
	group.stop()
	e.read(out.data, 1024)
	right :: audio.peak_f32(&out[1000], 500, 2, 1)
	left :: audio.peak_f32(&out[1000], 500, 2, 0)
	assert right > left * f32(1.5) && right < f32(0.25)
	assert sp.distance_to_listener() == f32(5.0)
	sp.free()
	s.free()
	group.free()
	buf.free()
	e.free()
}

fn test_files_and_streams() {
	dir := os.w_tmp_dir()
	path := os.join_path(dir, 'w_audio_engine_test_${os.getpid()}.wav')
	b := constant_source(5000, f32(0.25))
	audio.encode_file(path, b, encoding: .wav, format: .f32) or { panic(err.msg()) }
	b.free()
	e := audio.new_engine(no_device: true, channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	out := []f32{len: 4096}
	for cfg in [
		audio.SoundConfig{},
		audio.SoundConfig{decode: true},
		audio.SoundConfig{decode: true, async: true},
		audio.SoundConfig{stream: true},
	] {
		s := e.new_sound_from_file(path, cfg) or { panic(err.msg()) }
		assert s.get_length() == i64(5000)
		s.set_spatialization_enabled(false)
		s.wait_loaded() or { panic(err.msg()) }
		s.start()
		e.read(out.data, 1000)
		assert out[999] == f32(0.25), 'config ${cfg.stream} ${cfg.decode} ${cfg.async}'
		e.read(out.data, 4096)
		e.read(out.data, 100)
		assert s.has_ended()
		s.free()
	}
	e.play_sound(path, nil) or { panic(err.msg()) }
	e.read(out.data, 10)
	assert out[5] == f32(0.25)
	e.free()
	check_memory_sounds(path)
	os.rm(path) or {}
	out.free()
}

fn check_memory_sounds(path string) {
	data := os.read_bytes(path) or { panic(err.msg()) }
	e := audio.new_engine(no_device: true, channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	out := []f32{len: 4096}
	for cfg in [
		audio.SoundConfig{},
		audio.SoundConfig{decode: true},
		audio.SoundConfig{decode: true, async: true},
		audio.SoundConfig{stream: true},
	] {
		s := e.new_sound_from_memory('constant.wav', data, cfg) or { panic(err.msg()) }
		copy := e.new_sound_from_memory('constant.wav', data, cfg) or { panic(err.msg()) }
		assert s.get_length() == i64(5000)
		assert copy.get_length() == i64(5000)
		s.set_spatialization_enabled(false)
		s.wait_loaded() or { panic(err.msg()) }
		s.start()
		e.read(out.data, 1000)
		assert out[999] == f32(0.25), 'config ${cfg.stream} ${cfg.decode} ${cfg.async}'
		e.read(out.data, 4096)
		e.read(out.data, 100)
		assert s.has_ended()
		copy.free()
		s.free()
	}
	e.play_sound_from_memory('constant.wav', data, nil) or { panic(err.msg()) }
	e.read(out.data, 10)
	assert out[5] == f32(0.25)
	e.new_sound_from_memory('broken.wav', [u8(1), 2, 3], audio.SoundConfig{}) or {
		e.free()
		data.free()
		out.free()
		return
	}
	assert false, 'broken data must not load'
}
