$import audio

fn test_pcm_to_from_f32() {
	vals := [f32(0.0), 0.5, -0.5, -1.0, 0.25]
	for format in [audio.Format.u8, .s16, .s24, .s32, .f32] {
		buf := []u8{len: vals.len * format.bytes()}
		rng := audio.LCG{}
		audio.f32_to_pcm(buf.data, format, vals.data, i64(vals.len), .none, &rng)
		back := []f32{len: vals.len}
		audio.pcm_to_f32(back.data, buf.data, format, i64(vals.len))
		for i, v in vals {
			d :: back[i] - v
			assert d < f32(0.01) && d > f32(-0.01)
		}
		buf.free()
		back.free()
	}
}

fn test_convert_pcm_clamps() {
	src := [f32(2.0), -2.0]
	dst := []i16{len: 2}
	rng := audio.LCG{}
	audio.convert_pcm(dst.data, .s16, src.data, .f32, i64(2), .triangle, &rng)
	assert dst[0] == i16(32767)
	assert dst[1] == i16(-32768)
	dst.free()
}

fn test_channel_converter() {
	src := [f32(1.0), 0.5]
	dst := []f32{len: 4}
	mono_to_stereo := audio.make_channel_converter(map_in: audio.default_channel_map(1), map_out: audio.default_channel_map(2)) or {
		panic(err.msg())
	}
	mono_to_stereo.process(dst.data, src.data, 2)
	assert dst[0] == f32(1.0) && dst[1] == f32(1.0) && dst[3] == f32(0.5)
	to_mono := audio.make_channel_converter(map_in: audio.default_channel_map(2), map_out: audio.default_channel_map(1)) or {
		panic(err.msg())
	}
	to_mono.process(dst.data, dst.data, 2)
	assert dst[0] == f32(1.0) && dst[1] == f32(0.5)
	// 5.1 to stereo keeps front left in left
	surround := [f32(1.0), 0.0, 0.0, 0.0, 0.0, 0.0]
	down := audio.make_channel_converter(map_in: audio.default_channel_map(6), map_out: audio.default_channel_map(2)) or {
		panic(err.msg())
	}
	down.process(dst.data, surround.data, 1)
	assert dst[0] == f32(1.0) && dst[1] == f32(0.0)
	// swapped stereo
	swap := audio.make_channel_converter(map_in: audio.make_channel_map(.front_right, .front_left), map_out: audio.default_channel_map(2)) or {
		panic(err.msg())
	}
	pair := [f32(0.25), 0.75]
	swap.process(dst.data, pair.data, 1)
	assert dst[0] == f32(0.75) && dst[1] == f32(0.25)
	dst.free()
}

fn test_db() {
	assert audio.db_to_linear(f32(0.0)) == f32(1.0)
	g :: audio.db_to_linear(f32(-6.0206))
	assert g > f32(0.4999) && g < f32(0.5001)
}
