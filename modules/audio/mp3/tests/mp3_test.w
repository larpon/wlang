$import math
$import io
$import audio.mp3

c_tiny_mp3 :: [2088]u8{
	// 3000 PCM frames of 44.1 kHz joint stereo from `lame -b 128 -m j`
	255, 251, 144, 68, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 73, 110, 102, 111, 0, 0, 0, 15, 0, 0, 0, 4, 0, 0, 8, 40, 0, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64,
	64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 64, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128,
	128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 128, 192, 192, 192, 192, 192, 192, 192, 192,
	192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 192, 255, 255, 255, 255, 255,
	255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 0, 0, 0,
	56, 76, 65, 77, 69, 52, 46, 48, 32, 0, 1, 170, 0, 0, 0, 0, 0, 0, 0, 0, 20, 128, 36, 4, 8, 78, 0, 0, 128, 0, 0,
	8, 40, 37, 62, 249, 206, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 251, 144, 68, 0, 0, 2, 164, 20, 193, 133, 113, 224, 2, 64, 1, 154,
	179, 166, 60, 0, 11, 248, 51, 18, 25, 243, 0, 1, 161, 149, 108, 119, 53, 48, 2, 51, 73, 220, 209, 106, 19, 85,
	169, 205, 18, 77, 48, 1, 224, 218, 145, 195, 165, 85, 142, 116, 240, 5, 60, 77, 56, 206, 54, 130, 192, 209, 6,
	3, 32, 10, 12, 44, 6, 46, 194, 130, 38, 34, 68, 2, 172, 53, 98, 230, 66, 203, 153, 166, 135, 161, 234, 52, 49,
	64, 172, 86, 43, 30, 60, 120, 241, 251, 247, 239, 227, 135, 135, 128, 0, 0, 0, 1, 135, 135, 135, 135, 128, 25,
	255, 176, 175, 219, 127, 215, 175, 94, 189, 122, 251, 222, 236, 44, 56, 48, 60, 114, 164, 176, 38, 26, 129,
	12, 33, 7, 67, 36, 74, 2, 3, 193, 240, 127, 80, 33, 196, 224, 255, 4, 29, 57, 211, 238, 233, 247, 116, 251,
	157, 40, 9, 135, 240, 248, 32, 234, 128, 97, 252, 152, 32, 236, 185, 254, 238, 147, 2, 228, 10, 227, 23, 64,
	211, 131, 2, 244, 40, 99, 5, 177, 108, 131, 2, 80, 37, 131, 23, 28, 239, 35, 41, 160, 36, 227, 0, 16, 13, 19,
	84, 224, 60, 225, 8, 28, 39, 3, 208, 142, 67, 0, 133, 141, 0, 28, 133, 193, 192, 19, 50, 243, 1, 104, 1, 133,
	222, 152, 7, 29, 250, 32, 108, 131, 198, 37, 22, 40, 252, 12, 41, 221, 126, 138, 180, 231, 255, 87, 83, 111,
	213, 251, 111, 255, 118, 175, 237, 167, 255, 255, 255, 255, 251, 107, 77, 2, 1, 1, 166, 192, 128, 48, 32, 16,
	8, 5, 0, 193, 152, 48, 117, 43, 18, 16, 210, 242, 29, 12, 128, 148, 160, 170, 230, 109, 85, 76, 96, 26, 1, 18,
	40, 129, 113, 128, 15, 34, 149, 11, 54, 108, 4, 140, 152, 55, 8, 179, 133, 4, 107, 161, 138, 8, 134, 142, 104,
	230, 255, 144, 225, 115, 11, 152, 153, 32, 191, 249, 116, 200, 188, 94, 69, 31, 255, 38, 76, 139, 197, 228,
	75, 165, 223, 224, 208, 84, 21, 17, 30, 255, 88, 42, 34, 60, 26, 255, 240, 168, 104, 178, 64, 0, 29, 219, 239,
	252, 141, 176, 137, 176, 219, 17, 74, 162, 160, 8, 226, 253, 243, 67, 12, 204, 20, 3, 64, 106, 230, 107, 204,
	73, 30, 190, 255, 251, 146, 68, 16, 0, 3, 99, 33, 209, 111, 113, 128, 12, 84, 68, 10, 10, 238, 208, 1, 138,
	44, 37, 22, 206, 127, 130, 65, 127, 135, 100, 77, 143, 112, 104, 204, 93, 236, 121, 192, 248, 28, 6, 227, 128,
	246, 39, 23, 74, 192, 212, 14, 139, 135, 209, 185, 16, 127, 38, 19, 201, 5, 64, 124, 104, 20, 137, 194, 73,
	56, 117, 35, 17, 200, 131, 185, 48, 204, 192, 123, 41, 37, 74, 116, 114, 100, 165, 82, 37, 103, 148, 94, 112,
	216, 168, 168, 136, 202, 76, 172, 88, 89, 55, 63, 176, 175, 27, 95, 251, 127, 253, 122, 8, 1, 221, 176, 141,
	176, 195, 101, 110, 235, 74, 124, 12, 91, 41, 204, 34, 0, 216, 139, 5, 118, 165, 80, 245, 4, 6, 201, 82, 156,
	192, 130, 184, 224, 34, 132, 14, 138, 32, 14, 180, 41, 97, 72, 142, 19, 83, 35, 103, 89, 116, 245, 147, 100,
	208, 82, 212, 137, 113, 105, 51, 186, 11, 65, 108, 83, 82, 214, 146, 247, 108, 240, 19, 253, 151, 250, 251,
	162, 79, 254, 191, 71, 255, 120, 11, 190, 173, 131, 8, 132, 204, 168, 92, 53, 91, 12, 233, 89, 131, 12, 36,
	79, 83, 80, 2, 98, 115, 78, 28, 79, 147, 12, 88, 28, 99, 183, 203, 205, 130, 221, 53, 147, 16, 214, 53, 19,
	52, 152, 64, 193, 134, 38, 236, 70, 229, 142, 64, 20, 84, 81, 182, 242, 98, 99, 174, 113, 75, 171, 171, 174,
	255, 247, 215, 186, 139, 236, 83, 89, 254, 239, 237, 253, 95, 255, 235, 23, 89, 20, 182, 54, 169, 0, 33, 58,
	120, 193, 68, 37, 76, 169, 20, 140, 202, 84, 37, 76, 20, 128, 144, 192, 92, 4, 192, 160, 22, 4, 0, 192, 40,
	17, 151, 88, 112, 6, 68, 96, 140, 96, 40, 26, 230, 26, 237, 196, 114, 142, 200, 38, 74, 126, 159, 77, 40, 103,
	129, 169, 140, 66, 70, 18, 1, 131, 128, 201, 90, 211, 164, 215, 41, 79, 120, 175, 82, 131, 47, 219, 119, 175,
	253, 223, 238, 255, 255, 10, 255, 191, 234, 47, 255, 246, 87, 0, 0, 49, 152, 210, 1, 35, 3, 124, 8, 83, 1, 68,
	5, 51, 1, 152, 27, 195, 10, 240, 52, 131, 19, 96, 144, 163, 59, 82, 95, 131, 73, 60, 14, 115, 0, 196, 15, 176,
	168, 10, 65, 128, 34, 255, 251, 146, 68, 22, 0, 2, 178, 9, 70, 85, 124, 64, 0, 101, 195, 89, 35, 175, 84, 1,
	13, 93, 61, 91, 185, 169, 0, 17, 172, 51, 45, 55, 37, 0, 2, 131, 128, 183, 48, 2, 193, 55, 48, 27, 0, 65, 48,
	12, 64, 13, 5, 0, 6, 231, 203, 39, 1, 6, 171, 102, 157, 249, 242, 101, 149, 163, 85, 63, 255, 103, 255, 255,
	255, 254, 207, 255, 250, 173, 213, 196, 91, 7, 0, 90, 167, 11, 1, 17, 130, 48, 45, 24, 72, 9, 33, 143, 114,
	141, 25, 53, 128, 72, 140, 2, 85, 65, 173, 169, 176, 240, 8, 150, 180, 116, 6, 76, 28, 66, 124, 194, 60, 59,
	204, 143, 75, 12, 244, 101, 29, 0, 225, 192, 32, 53, 164, 40, 13, 124, 126, 3, 47, 14, 0, 40, 10, 6, 5, 1,
	128, 80, 12, 131, 30, 56, 137, 187, 245, 123, 159, 212, 166, 93, 107, 99, 47, 172, 127, 175, 232, 255, 213,
	255, 255, 109, 90, 254, 175, 255, 234, 0, 0, 45, 192, 112, 56, 20, 12, 6, 2, 129, 128, 160, 72, 48, 87, 164,
	160, 27, 42, 241, 101, 131, 30, 108, 60, 133, 209, 182, 150, 72, 165, 91, 26, 77, 109, 88, 208, 175, 192, 220,
	67, 33, 126, 3, 0, 1, 96, 31, 255, 242, 38, 50, 101, 198, 255, 197, 176, 159, 39, 10, 196, 239, 255, 144, 114,
	46, 82, 34, 3, 32, 83, 255, 253, 50, 186, 11, 60, 230, 159, 255, 249, 129, 137, 62, 68, 206, 26, 17, 3, 63,
	255, 255, 231, 217, 53, 164, 104, 130, 211, 55, 103, 255, 247, 83, 0, 94, 1, 32, 16, 8, 59, 96, 48, 24, 12, 6,
	3, 1, 128, 209, 46, 141, 105, 22, 26, 8, 13, 133, 140, 9, 23, 5, 20, 224, 65, 198, 2, 46, 3, 42, 131, 158,
	108, 3, 50, 199, 206, 29, 156, 86, 130, 116, 37, 127, 200, 152, 201, 147, 7, 191, 241, 216, 110, 129, 243, 95,
	255, 47, 151, 204, 141, 9, 195, 191, 255, 166, 87, 66, 121, 208, 255, 255, 212, 137, 185, 186, 144, 52, 79,
	255, 255, 249, 246, 78, 146, 8, 45, 51, 117, 127, 255, 255, 254, 198, 142, 206, 201, 166, 164, 13, 22, 230,
	236, 0, 15, 60, 243, 207, 60, 243, 15, 48, 80, 7, 220, 43, 254, 13, 87, 88, 183, 226, 78, 170, 71, 41, 127,
	255, 251, 146, 68, 12, 0, 2, 211, 50, 91, 206, 61, 96, 4, 94, 230, 202, 208, 202, 52, 0, 0, 0, 1, 164, 28, 0,
	0, 32, 0, 0, 52, 131, 128, 0, 4, 9, 130, 34, 43, 121, 88, 250, 63, 164, 233, 252, 118, 18, 139, 73, 245, 186,
	127, 211, 72, 225, 196, 230, 157, 23, 255, 185, 115, 71, 157, 93, 179, 255, 255, 230, 138, 52, 251, 212, 175,
	231, 227, 255, 245, 130, 192, 192, 58, 12, 127, 197, 77, 132, 64, 96, 147, 151, 255, 46, 44, 0, 62, 4, 7, 64,
	130, 163, 48, 25, 217, 146, 120, 94, 209, 210, 138, 56, 161, 128, 196, 65, 81, 71, 4, 156, 19, 129, 218, 81,
	201, 162, 114, 48, 100, 145, 146, 124, 122, 15, 98, 193, 238, 141, 75, 242, 179, 34, 129, 112, 205, 104, 169,
	79, 247, 62, 92, 51, 53, 62, 138, 239, 254, 92, 50, 68, 221, 51, 141, 215, 171, 249, 228, 212, 108, 104, 154,
	41, 26, 51, 179, 197, 64, 225, 16, 24, 36, 229, 255, 203, 139, 0, 15, 129, 1, 208, 32, 134, 175, 255, 131,
	228, 42, 76, 65, 77, 69, 52, 46, 48, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170, 170,
	170,
}
c_expected_at :: [5]int{0, 500, 1234, 2000, 2999} // PCM frames to check against `mpg123 -e f32`
c_expected :: [10]f32{
	// left and right of the PCM frames of `c_expected_at`
	0.000012, 0.012779, -0.019423, -0.058470, 0.439379, -0.023162, -0.133453, -0.241515, -0.192346, -0.281476,
}
c_expected_energy :: 406.28906 // sum of all squared samples that `mpg123` decodes

fn tiny_bytes() []u8 {
	b := []u8{len: c_tiny_mp3.len}
	for i in 0..c_tiny_mp3.len {
		b[i] = c_tiny_mp3[i]
	}
	return b
}

fn is_near(a f32, b f32, tolerance f32) bool {
	return a - b <= tolerance && b - a <= tolerance
}

fn test_probe() {
	b := tiny_bytes()
	assert mp3.is_mp3(b.data, b.len)
	id3 := [10]u8{`I`, `D`, `3`, 4, 0, 0, 0, 0, 0, 0}
	assert mp3.is_mp3(&id3[0], 10)
	riff := [12]u8{`R`, `I`, `F`, `F`, 0, 0, 0, 0, `W`, `A`, `V`, `E`}
	assert !mp3.is_mp3(&riff[0], 12)
	b.free()
}

fn test_decode() {
	b := tiny_bytes()
	m := io.new_reader_from_bytes(b) or { panic(err.msg()) }
	d := mp3.new_decoder(m, context.@allocator) or { panic(err.msg()) }
	info := d.info()
	assert info.channels == 2
	assert info.sample_rate == 44100
	assert info.pcm_frames == i64(3000)
	assert info.bits == 0
	pcm := []f32{len: 2 * 3000}
	total := 0
	for total < 3000 {
		n := d.read_f32(&pcm[2 * total], if 3000 - total < 700 { 3000 - total } else { 700 })
		if n == 0 {
			break
		}
		total += n
	}
	assert total == 3000
	assert d.cursor() == i64(3000)
	assert d.read_f32(&pcm[0], 10) == 0
	for i, at in c_expected_at {
		assert is_near(pcm[2 * at], c_expected[2 * i], f32(0.0001))
		assert is_near(pcm[2 * at + 1], c_expected[2 * i + 1], f32(0.0001))
	}
	energy := f64(0)
	for v in pcm {
		energy += f64(v) * f64(v)
	}
	assert math.abs(energy - c_expected_energy) < 0.01
	d.free()
	pcm.free()
	b.free()
}

fn test_seek() {
	b := tiny_bytes()
	m := io.new_reader_from_bytes(b) or { panic(err.msg()) }
	d := mp3.new_decoder(m, context.@allocator) or { panic(err.msg()) }
	pcm := [8]f32{}
	// seek backwards, past an MP3 frame boundary and to the last PCM frame
	for i in [3]int{2, 1, 4} {
		at := c_expected_at[i]
		d.seek(i64(at)) or { panic(err.msg()) }
		assert d.cursor() == i64(at)
		assert d.read_f32(&pcm[0], 1) == 1
		assert is_near(pcm[0], c_expected[2 * i], f32(0.0001))
		assert is_near(pcm[1], c_expected[2 * i + 1], f32(0.0001))
	}
	assert d.read_f32(&pcm[0], 4) == 0
	d.seek(i64(1234)) or { panic(err.msg()) }
	d.seek(i64(0)) or { panic(err.msg()) }
	assert d.read_f32(&pcm[0], 1) == 1
	assert is_near(pcm[1], c_expected[1], f32(0.0001))
	out_of_range := false
	d.seek(i64(3001)) or { out_of_range = true }
	assert out_of_range
	d.free()
	b.free()
}

// encode_decode encodes `pcm_frames` PCM frames of a sine of `hz` Hz and checks the decoded length, frequency and energy.
fn encode_decode(rate int, channels int, kbps int, hz f64, pcm_frames int) {
	src := []f32{len: pcm_frames * channels}
	for f in 0..pcm_frames {
		for c in 0..channels {
			src[f * channels + c] = f32(0.5 * math.sin(2.0 * math.pi * hz * f64(f) / f64(rate)))
		}
	}
	mw := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := mp3.new_encoder(mw, channels: channels, sample_rate: rate, bitrate: kbps, quality: 9) or {
		panic(err.msg())
	}
	e.write_f32(&src[0], pcm_frames / 2) or { panic(err.msg()) }
	e.write_f32(&src[channels * (pcm_frames / 2)], pcm_frames - pcm_frames / 2) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	bytes := mw.bytes()
	assert mp3.is_mp3(bytes.data, bytes.len)
	m := io.new_reader_from_bytes(bytes) or { panic(err.msg()) }
	d := mp3.new_decoder(m, context.@allocator) or { panic(err.msg()) }
	info := d.info()
	assert info.channels == channels
	assert info.sample_rate == rate
	assert info.pcm_frames == i64(pcm_frames)
	out := []f32{len: (pcm_frames + 10) * channels}
	assert d.read_f32(&out[0], pcm_frames + 10) == pcm_frames
	// zero crossings and energy of the middle part away from the edges
	crossings := 0
	energy_in := f64(0)
	energy_out := f64(0)
	for f in pcm_frames / 4..pcm_frames * 3 / 4 {
		a := out[f * channels]
		if f > pcm_frames / 4 && (a < 0) != (out[(f - 1) * channels] < 0) {
			crossings++
		}
		energy_in += f64(src[f * channels]) * f64(src[f * channels])
		energy_out += f64(a) * f64(a)
	}
	expected := int(hz * f64(pcm_frames / 2) * 2.0 / f64(rate))
	assert crossings >= expected - 2 && crossings <= expected + 2
	assert energy_out > energy_in * 0.9 && energy_out < energy_in * 1.1
	d.free()
	out.free()
	mw.free()
	src.free()
}

fn test_encode_decode_mpeg25_mono() {
	encode_decode(8000, 1, 16, 440.0, 600)
}

fn test_encode_decode_mpeg1_stereo() {
	encode_decode(32000, 2, 64, 1000.0, 1100)
}

c_kbps :: [15]int{0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320} // MPEG-1 Layer III bitrates

fn bits(p &u8, pos int, n int) int {
	v := 0
	for i in pos..pos + n {
		v = v * 2 + int((p[i >> 3] >> (7 - (i & 7))) & 1)
	}
	return v
}

// block_types returns the block types of all granules in `b` as bits. `b` contains MPEG-1 frames at 44.1 kHz.
fn block_types(b []u8) int {
	types := 0
	at := 0
	for at + 36 <= b.len {
		h := &b[at]
		if h[0] != 0xFF || (h[1] & 0xE0) != 0xE0 {
			at++
			continue
		}
		mono := (h[3] >> 6) == 3
		pos := if mono { 18 } else { 20 }
		for _ in 0..(if mono { 2 } else { 4 }) {
			pos += 33
			if bits(&h[4], pos, 1) == 1 {
				types |= 1 << bits(&h[4], pos + 1, 2)
				pos += 1 + 2 + 1 + 10 + 9
			} else {
				types |= 1
				pos += 1 + 15 + 7
			}
			pos += 3
		}
		at += 144000 * c_kbps[int(h[2] >> 4)] / 44100 + int((h[2] >> 1) & 1)
	}
	return types
}

// encode_burst encodes a tone and a castanet like burst of decaying noise after silence. It returns the stream.
fn encode_burst(src &[]f32, pcm_frames int, vbr bool) []u8 {
	for f in 0..pcm_frames {
		v := f32(0)
		if f >= pcm_frames / 2 {
			t := f64(f - pcm_frames / 2)
			v = f32((0.5 * math.sin(t * 1.3) + 0.3 * math.sin(t * t * 0.0007) + 0.2 * math.sin(t * 2.9)) * math.exp(-t / 400.0))
		}
		src[2 * f] = v + f32(0.05 * math.sin(f64(f) * 0.03))
		src[2 * f + 1] = v
	}
	mw := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := mp3.new_encoder(mw, quality: 9, vbr: vbr) or { panic(err.msg()) }
	e.write_f32(&src[0], pcm_frames) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	return mw.bytes()
}

// check_length checks the length and the energy of the burst of decoded `bytes` against `src`.
fn check_length(bytes []u8, src []f32, pcm_frames int) {
	m := io.new_reader_from_bytes(bytes) or { panic(err.msg()) }
	d := mp3.new_decoder(m, context.@allocator) or { panic(err.msg()) }
	assert d.info().pcm_frames == i64(pcm_frames)
	out := []f32{len: (pcm_frames + 10) * 2}
	assert d.read_f32(&out[0], pcm_frames + 10) == pcm_frames
	energy_in := f64(0)
	energy_out := f64(0)
	for i in pcm_frames..pcm_frames * 2 {
		energy_in += f64(src[i]) * f64(src[i])
		energy_out += f64(out[i]) * f64(out[i])
	}
	assert energy_out > energy_in * 0.8 && energy_out < energy_in * 1.2
	d.free()
	out.free()
}

fn test_transient_short_blocks() {
	pcm_frames := 3000
	src := []f32{len: pcm_frames * 2}
	bytes := encode_burst(&src, pcm_frames, false)
	types := block_types(bytes)
	// long, start, short and stop blocks
	assert types == 15
	check_length(bytes, src, pcm_frames)
	bytes.free()
	src.free()
}

fn test_vbr() {
	pcm_frames := 3000
	src := []f32{len: pcm_frames * 2}
	bytes := encode_burst(&src, pcm_frames, true)
	// the `Xing` tag after the side info of the first MP3 frame
	assert bytes[36] == `X` && bytes[37] == `i` && bytes[38] == `n` && bytes[39] == `g`
	check_length(bytes, src, pcm_frames)
	bytes.free()
	src.free()
}

// test_encode_decode_noise_mpeg2 checks loud noise at few bits. This codes many values in the count1 region.
fn test_encode_decode_noise_mpeg2() {
	rate :: 22050
	pcm_frames :: 1500
	src := []f32{len: pcm_frames * 2}
	seed := u32(12345)
	for i in 0..pcm_frames * 2 {
		seed = seed * u32(1103515245) + u32(12345)
		src[i] = f32(int((seed >> 9) & 0xFFFF) - 32768) / f32(32768) * f32(0.3)
	}
	mw := io.new_writer_to_memory(u64(0)) or { panic(err.msg()) }
	e := mp3.new_encoder(mw, sample_rate: rate, bitrate: 64, quality: 9) or { panic(err.msg()) }
	e.write_f32(&src[0], pcm_frames) or { panic(err.msg()) }
	e.finish() or { panic(err.msg()) }
	e.free()
	m := io.new_reader_from_bytes(mw.bytes()) or { panic(err.msg()) }
	d := mp3.new_decoder(m, context.@allocator) or { panic(err.msg()) }
	out := []f32{len: (pcm_frames + 10) * 2}
	assert d.read_f32(&out[0], pcm_frames + 10) == pcm_frames
	signal := f64(0)
	noise := f64(0)
	for i in 0..pcm_frames * 2 {
		signal += f64(src[i]) * f64(src[i])
		noise += f64(out[i] - src[i]) * f64(out[i] - src[i])
	}
	// a 64 kbit/s stereo stream of white noise reaches about 6 dB and a desynchronized one is below 0 dB
	assert signal > noise * 2.0, 'SNR ${10.0 * math.log10(signal / noise)} dB'
	d.free()
	out.free()
	mw.free()
	src.free()
}
