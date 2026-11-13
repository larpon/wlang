$import audio
$import io
$import math

fn sine(pcm_frames int, channels int, rate int) []f32 {
	buf := []f32{len: pcm_frames * channels}
	for f in 0..pcm_frames {
		for ch in 0..channels {
			buf[f * channels + ch] = f32(0.5 * math.sin(audio.c_tau * 440.0 * f64(f) / f64(rate)))
		}
	}
	return buf
}

fn encode_decode(encoding audio.EncodingFormat, pcm_frames int, tolerance f64) {
	rate :: 16000
	src := sine(pcm_frames, 2, rate)
	m := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := audio.new_encoder(m, encoding: encoding, channels: 2, sample_rate: rate, bitrate: 64) or {
		panic(err.msg())
	}
	e.write_f32(src.data, pcm_frames / 2) or { panic(err.msg()) }
	e.write_f32(&src[pcm_frames], pcm_frames - pcm_frames / 2) or { panic(err.msg()) }
	assert e.pcm_frames_written() == i64(pcm_frames)
	e.finish() or { panic(err.msg()) }
	e.free()
	b := audio.decode_memory(m.bytes()) or { panic(err.msg()) }
	assert b.pcm_frames == i64(pcm_frames), '${encoding}: ${b.pcm_frames} frames'
	in_rms :: audio.rms_f32(src.data, pcm_frames, 2, 0)
	out_rms :: audio.rms_f32(b.data.data, pcm_frames, 2, 1)
	assert math.abs(f64(out_rms - in_rms)) < tolerance, '${encoding}: rms ${out_rms} vs ${in_rms}'
	b.free()
	src.free()
	m.free()
}

fn test_encode_decode_all() {
	encode_decode(.wav, 1000, 0.001)
	encode_decode(.flac, 1000, 0.001)
	encode_decode(.mp3, 4000, 0.05)
	encode_decode(.vorbis, 4000, 0.05)
}

fn test_encoding_from_path() {
	assert audio.encoding_from_path('a/B.FLAC') == .flac
	assert audio.encoding_from_path('x.ogg') == .vorbis
	assert audio.encoding_from_path('x.mp3') == .mp3
	assert audio.encoding_from_path('x.wav') == .wav
	assert audio.encoding_from_path('x.aiff') == .unknown
}
