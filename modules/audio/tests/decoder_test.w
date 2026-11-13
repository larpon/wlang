$import audio
$import io
$import audio.wav
$import audio.flac
$import math

fn tone(pcm_frames int, channels int) []f32 {
	buf := []f32{len: pcm_frames * channels}
	for f in 0..pcm_frames {
		for ch in 0..channels {
			buf[f * channels + ch] = f32(0.5 * math.sin(audio.c_tau * 440.0 * f64(f) / 44100.0 + f64(ch)))
		}
	}
	return buf
}

fn encoded_flac(src []f32, pcm_frames int) []u8 {
	m := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := flac.new_encoder(m, channels: 2, sample_rate: 44100) or { panic(err.msg()) }
	e.write_f32(src.data, pcm_frames) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	return m.bytes()
}

fn test_probe_and_convert() {
	src := tone(2000, 2)
	data := encoded_flac(src, 2000)
	d := audio.new_decoder_from_memory(data) or { panic(err.msg()) }
	assert d.encoding() == .flac
	assert d.length() == i64(2000)
	assert d.output_format().channels == 2
	dst := []f32{len: 4000}
	assert d.read_f32(dst.data, 2000) == 2000
	assert math.abs(f64(dst[1001] - src[1001])) < 0.0001
	d.seek(i64(1500)) or { panic(err.msg()) }
	assert d.read_f32(dst.data, 10) == 10
	assert math.abs(f64(dst[0] - src[3000])) < 0.0001
	d.free()
	// to mono 48 kHz s16
	d2 := audio.new_decoder_from_memory(data, format: .s16, channels: 1, sample_rate: 48000) or { panic(err.msg()) }
	assert d2.length() == i64(2176)
	pcm := []i16{len: 4000}
	got := 0
	for {
		n :: d2.read_pcm(&pcm[got], 256)
		got += n
		if n < 256 {
			break
		}
	}
	assert got >= 2170 && got <= 2177
	assert pcm[1000] != i16(0)
	d2.free()
	pcm.free()
	dst.free()
	src.free()
	data.free()
}

fn test_decode_buffer_and_source() {
	m := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := wav.new_encoder(m, channels: 1, sample_rate: 8000, bits: 16) or { panic(err.msg()) }
	ramp := []f32{len: 100}
	for i in 0..100 {
		ramp[i] = f32(i) / f32(200.0)
	}
	e.write_f32(ramp.data, 100) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	b := audio.decode_memory(m.bytes()) or { panic(err.msg()) }
	assert b.pcm_frames == i64(100) && b.sample_rate == 8000
	assert math.abs(f64(b.data[50] - ramp[50])) < 0.0001
	b.free()
	d := audio.new_decoder_from_memory(m.bytes()) or { panic(err.msg()) }
	ds := d.data_source()
	ds.set_looping(true)
	dst := []f32{len: 250}
	r := ds.read(dst.data, 250)
	assert r.pcm_frames == 250 && r.looped
	assert dst[100] == dst[0] && dst[249] == dst[49]
	d.free()
	junk := []u8{len: 100}
	audio.new_decoder_from_memory(junk) or {
		junk.free()
		ramp.free()
		dst.free()
		m.free()
		return
	}
	assert false
}
