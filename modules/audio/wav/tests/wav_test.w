$import audio.wav
$import io

fn make_file(format wav.Format, channels int, bits int, pcm_frames int) []u8 {
	n :: int(wav.file_len(format, channels, bits, i64(pcm_frames)))
	b := []u8{len: n}
	wav.write_header(b.data, format, channels, 44100, bits, i64(pcm_frames)) or { panic(err.msg()) }
	return b
}

fn test_header_to_from_pcm16() {
	b := make_file(.pcm, 2, 16, 10)
	info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
	assert info.format == .pcm
	assert info.channels == 2
	assert info.sample_rate == 44100
	assert info.bits == 16
	assert info.block_align == 4
	assert info.data_off == i64(44)
	assert info.pcm_frames == i64(10)
	b.free()
}

fn test_header_to_from_float() {
	b := make_file(.float, 1, 32, 7)
	info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
	assert info.format == .float
	assert info.channels == 1
	assert info.data_off == i64(58)
	assert info.pcm_frames == i64(7)
	b.free()
}

fn to_from(format wav.Format, bits int, vals []f32, tolerance f32) {
	b := make_file(format, 1, bits, vals.len)
	info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
	assert info.format == format && info.bits == bits
	for i, v in vals {
		wav.put_sample(b.data + isize(info.data_off + i64(i * bits / 8)), format, bits, v)
	}
	for i, v in vals {
		d :: wav.sample_at(b.data, info, i64(i), 0) - v
		assert d <= tolerance && d >= -tolerance
	}
	b.free()
}

fn test_samples_to_from() {
	vals :: [f32(0.0), 0.5, -0.5, 0.999, -1.0, 0.123456]
	to_from(.pcm, 8, vals, f32(0.01))
	to_from(.pcm, 16, vals, f32(0.0002))
	to_from(.pcm, 24, vals, f32(0.000002))
	to_from(.pcm, 32, vals, f32(0.0000001))
	to_from(.float, 32, vals, f32(0.0))
	to_from(.float, 64, vals, f32(0.0))

	b := make_file(.pcm, 1, 8, 1)
	wav.put_sample(b.data + isize(44), .pcm, 8, f32(0.0))
	assert b[44] == u8(128)
	b.free()
}

fn test_clamps_out_of_range_samples() {
	b := make_file(.pcm, 1, 32, 2)
	info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
	wav.put_sample(b.data + isize(info.data_off), .pcm, 32, f32(2.0))
	wav.put_sample(b.data + isize(info.data_off + 4), .pcm, 32, f32(-2.0))
	assert wav.sample_at(b.data, info, i64(0), 0) > f32(0.9999)
	assert wav.sample_at(b.data, info, i64(1), 0) < f32(-0.9999)
	b.free()
}

fn test_many_channels() {
	for format in [wav.Format.pcm, .float] {
		b := make_file(format, 6, 32, 3)
		info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
		assert info.format == format
		assert info.channels == 6
		assert info.block_align == 24
		assert info.data_off == i64(wav.header_len(format, 6))
		assert info.pcm_frames == i64(3)
		wav.put_sample(b.data + isize(info.data_off + 5 * 4), format, 32, f32(0.25))
		d :: wav.sample_at(b.data, info, i64(0), 5) - f32(0.25)
		assert d < 0.000001 && d > -0.000001
		b.free()
	}
	assert wav.header_len(.pcm, 6) == 68
	assert wav.header_len(.float, 6) == 80
}

fn header_error(format wav.Format, channels int, bits int, pcm_frames i64) string {
	b := []u8{len: 128}
	defer {
		b.free()
	}
	wav.write_header(b.data, format, channels, 44100, bits, pcm_frames) or { return err.msg() }
	return ''
}

fn test_write_header_rejects() {
	// 4 GB limit - data does not fit 32 bit RIFF
	max_pcm_frames :: (i64(0xFFFFFFFF) - 36) / 4
	assert header_error(.pcm, 2, 16, max_pcm_frames) == ''
	assert header_error(.pcm, 2, 16, max_pcm_frames + 1) == '${max_pcm_frames + 1} frames do not fit a WAV file'
	assert header_error(.pcm, 2, 12, 1) == 'unsupported PCM sample size 12'
	assert header_error(.float, 2, 16, 1) == 'unsupported float sample size 16'
	assert header_error(.pcm, 0, 16, 1) == '0 channels'
	assert header_error(.pcm, 40000, 16, 1) == '40000 channels of 16 bits do not fit a WAV frame'
}

fn test_clamps_a_cut_off_recording() {
	b := make_file(.pcm, 2, 16, 100)
	// check interuption. Header says 100 frames but file only contains 10 and a half
	info :: wav.parse(b.data, b.len, i64(44 + 42)) or { panic(err.msg()) }
	assert info.pcm_frames == i64(10)
	assert info.data_len == i64(40)
	b.free()
}

fn parse_error(b []u8) string {
	wav.parse(b.data, b.len, i64(b.len)) or { return err.msg() }
	return ''
}

fn test_rejects() {
	junk := []u8{len: 64}
	assert parse_error(junk) == 'not a WAV file'
	junk.free()
	b := make_file(.pcm, 2, 16, 4)
	b[22] = u8(6) // six channels
	assert parse_error(b) == 'block align 4 does not match 6 x 16 bits'
	b.free()
}

fn test_integer_samples_to_from_exactly() {
	for bits in [8, 16, 24] {
		full_scale :: i64(1) << u32(bits - 1)
		for s in [-full_scale, -full_scale + 1, i64(-1), i64(0), i64(1), full_scale - 2, full_scale - 1] {
			b := make_file(.pcm, 1, bits, 2)
			info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
			v :: f32(f64(s) / f64(full_scale))
			wav.put_sample(b.data + isize(info.data_off), .pcm, bits, v)
			wav.put_sample(b.data + isize(info.data_off + i64(bits / 8)), .pcm, bits, wav.sample_at(b.data, info, i64(0), 0))
			assert wav.sample_at(b.data, info, i64(1), 0) == v
			b.free()
		}
	}
	b := make_file(.pcm, 1, 16, 1)
	wav.put_sample(b.data + isize(44), .pcm, 16, f32(1.0))
	assert b[44] == u8(0xFF) && b[45] == u8(0x7F)
	b.free()
}

fn test_any_positive_sample_rate() {
	b := []u8{len: 64}
	wav.write_header(b.data, .pcm, 1, 768000, 16, 1) or { panic(err.msg()) }
	info :: wav.parse(b.data, b.len, i64(b.len)) or { panic(err.msg()) }
	assert info.sample_rate == 768000
	wav.write_header(b.data, .pcm, 1, 0, 16, 1) or {
		assert err.msg() == 'unsupported sample rate 0'
		b.free()
		return
	}
	assert false
}

fn test_stream_encode_decode() {
	m := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := wav.new_encoder(m, channels: 2, sample_rate: 22050, bits: 24) or { panic(err.msg()) }
	src := []f32{len: 200}
	for i in 0..200 {
		src[i] = f32(i - 100) / f32(128.0)
	}
	e.write_f32(src.data, 60) or { panic(err.msg()) }
	e.write_f32(&src[120], 40) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	assert wav.is_wav(m.bytes().data, m.bytes().len)
	mr := io.new_reader_from_bytes(m.bytes()) or { panic(err.msg()) }
	d := wav.new_decoder(mr) or { panic(err.msg()) }
	assert d.info().pcm_frames == i64(100) && d.info().sample_rate == 22050 && d.info().bits == 24
	dst := []f32{len: 200}
	assert d.read_f32(dst.data, 100) == 100
	assert d.read_f32(dst.data, 10) == 0
	d.seek(i64(5)) or { panic(err.msg()) }
	assert d.read_f32(dst.data, 1) == 1
	assert dst[0] == src[10] && dst[1] == src[11]
	d.free()
	src.free()
	dst.free()
	m.free()
}
