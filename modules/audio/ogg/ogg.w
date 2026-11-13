// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `ogg` module reads and writes Ogg Vorbis audio.
//
// ```w
// m := io.new_reader_from_bytes(bytes)!
// d := ogg.new_decoder(m, context.@allocator)!
// n := d.read_f32(dst, pcm_frames)
// d.free()
// ```
$import mem

$load './container.w'
$load './codebook.w'
$load './mdct.w'
$load './vorbis_decode.w'
$load './vorbis_encode.w'

pub struct Info {
	channels    int
	sample_rate int
	pcm_frames  i64 // `-1` if unknown
	bits        int // `0` because the samples are lossy
	bitrate     int // nominal bits/s
}

// is_ogg returns `true` if the `n` bytes at `head` start an Ogg page with a Vorbis identification header.
pub fn is_ogg(head &u8, n int) bool {
	if n < 28 || !is_capture(head) {
		return false
	}
	body :: 27 + int(head[26])
	if n < body + 7 || head[body] != 1 {
		return false
	}
	tag :: 'vorbis'
	for i in 0..6 {
		if head[body + 1 + i] != tag.at(i) {
			return false
		}
	}
	return true
}

// EncoderConfig configures an `Encoder`.
// `quality` goes from -0.1 for the smallest output to 1.0 for the best output.
// A `quality` of 0.4 gives about 50 kbit/s of stereo music.
@[params]
pub struct EncoderConfig {
	channels    int = 2
	sample_rate int = 44100
	quality     f32 = 0.4
	allocator   mem.Allocator
}
