$import audio

fn constant_buffer(pcm_frames int, channels int, v f32) &audio.AudioBuffer {
	data := []f32{len: pcm_frames * channels}
	for i in 0..data.len {
		data[i] = v
	}
	return audio.new_audio_buffer(channels: channels, sample_rate: 48000, data: data, copy: true) or { panic(err.msg()) }
}

fn test_mix_and_volume() {
	g := audio.new_node_graph(channels: 2, sample_rate: 48000) or { panic(err.msg()) }
	b1 := constant_buffer(1000, 2, f32(0.25))
	b2 := constant_buffer(1000, 1, f32(0.5))
	ds1 := b1.data_source()
	ds2 := b2.data_source()
	n1 := g.new_data_source_node(&ds1) or { panic(err.msg()) }
	n2 := g.new_data_source_node(&ds2) or { panic(err.msg()) }
	n1.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	n2.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	n2.node.set_output_bus_volume(0, f32(0.5))
	out := []f32{len: 2000}
	g.read(out.data, 1000)
	// 0.25 + mono 0.5 on both channels * 0.5
	assert out[0] == f32(0.5) && out[1] == f32(0.5) && out[1999] == f32(0.5)
	g.read(out.data, 10)
	assert n1.is_at_end && n1.node.get_state() == .stopped
	assert out[0] == f32(0.0)
	g.free()
	b1.free()
	b2.free()
}

fn test_schedule_and_filters() {
	g := audio.new_node_graph(channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	b := constant_buffer(48000, 1, f32(1.0))
	ds := b.data_source()
	n := g.new_data_source_node(&ds) or { panic(err.msg()) }
	lpf := g.new_filter_node(filter_type: .lowpass, cutoff: 100.0, order: 1) or { panic(err.msg()) }
	n.node.attach(lpf.node) or { panic(err.msg()) }
	lpf.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	n.node.set_start_time(i64(10))
	n.node.set_stop_time(i64(600))
	out := []f32{len: 1000}
	g.read(out.data, 1000)
	assert out[9] == f32(0.0)
	assert out[10] > f32(0.0)
	assert out[599] > out[100]
	assert n.node.get_state() == .stopped
	assert n.node.get_time() == i64(590)
	// the filter tail decays after the stop
	assert out[700] < out[599] && out[700] > f32(0.0)
	g.free()
	b.free()
}

fn test_splitter_effects_recorder() {
	g := audio.new_node_graph(channels: 2, sample_rate: 48000) or { panic(err.msg()) }
	w := audio.make_waveform(channels: 2, sample_rate: 48000, frequency: 220.0, amplitude: 0.5) or {
		panic(err.msg())
	}
	ds := w.data_source()
	src := g.new_data_source_node(&ds) or { panic(err.msg()) }
	split := g.new_splitter_node(0, 2) or { panic(err.msg()) }
	src.node.attach(split.node) or { panic(err.msg()) }
	rev := g.new_reverb_node() or { panic(err.msg()) }
	comp := g.new_compressor_node() or { panic(err.msg()) }
	gp := g.new_gain_pan_node() or { panic(err.msg()) }
	split.node.attach_output_bus(0, rev.node, 0) or { panic(err.msg()) }
	split.node.attach_output_bus(1, comp.node, 0) or { panic(err.msg()) }
	rev.node.attach(gp.node) or { panic(err.msg()) }
	comp.node.attach(gp.node) or { panic(err.msg()) }
	gp.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	rec := g.new_recorder_node(0, 4096) or { panic(err.msg()) }
	split2 := g.new_splitter_node(0, 1) or { panic(err.msg()) }
	gp.node.detach_all_output_buses()
	gp.node.attach(split2.node) or { panic(err.msg()) }
	split2.node.attach(g.get_endpoint()) or { panic(err.msg()) }
	// the graph processes a fan out of one node once per block
	tap := g.new_splitter_node(0, 1) or { panic(err.msg()) }
	gp.node.attach(tap.node) or { panic(err.msg()) }
	tap.node.attach(rec.node) or { panic(err.msg()) }
	out := []f32{len: 2048 * 2}
	g.read(out.data, 2048)
	assert rec.ring.available_read() == 2048
	assert gp.node.peak(0) > f32(0.1)
	gp.set_muted(true)
	g.read(out.data, 2048)
	assert audio.peak_f32(&out[1024 * 2], 1024, 2, 0) == f32(0.0)
	assert rec.dropped == i64(0)
	g.free()
}
