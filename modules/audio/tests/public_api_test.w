$import audio
$import io

fn test_public_api_is_stable() {
	api := audio.public_api(context.@allocator)
	names := []string{}
	for line in api {
		names << line.all_before(' ')
	}
	for expected in [
		'Device.start',
		'Device.stop',
		'Device.process',
		'Engine.new_sound_from_file',
		'Engine.read',
		'Engine.play_sound',
		'Engine.new_sound_group',
		'Sound.set_pitch',
		'Sound.seek',
		'Sound.set_position',
		'Sound.stop_with_fade',
		'NodeGraph.new_node',
		'NodeGraph.read',
		'NodeGraph.new_filter_node',
	] {
		assert expected in names, expected
	}
	assert api.len > 100
}

fn test_recording_to_encoder() {
	g := audio.new_node_graph(channels: 1, sample_rate: 8000) or { panic(err.msg()) }
	w := audio.make_waveform(channels: 1, sample_rate: 8000, frequency: 100.0) or { panic(err.msg()) }
	ds := w.data_source()
	src := g.new_data_source_node(&ds) or { panic(err.msg()) }
	rec := g.new_recorder_node(0, 8000) or { panic(err.msg()) }
	src.node.attach(rec.node) or { panic(err.msg()) }
	m := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := audio.new_encoder(m, encoding: .flac, channels: 1, sample_rate: 8000) or { panic(err.msg()) }
	out := []f32{len: 1024}
	scratch := []f32{len: 256}
	total := 0
	for _ in 0..4 {
		g.read(out.data, 1000)
		total += rec.flush_to(e, scratch) or { panic(err.msg()) }
	}
	e.finish() or { panic(err.msg()) }
	e.free()
	assert total == 4000
	b := audio.decode_memory(m.bytes()) or { panic(err.msg()) }
	assert b.pcm_frames == i64(4000)
	b.free()
	m.free()
	g.free()
	out.free()
	scratch.free()
}
