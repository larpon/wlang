// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `mp3` module reads and writes MPEG-1, MPEG-2 and MPEG-2.5 Layer III audio.
//
// ```w
// m := io.new_reader_from_bytes(bytes)!
// d := mp3.new_decoder(m, context.@allocator)!
// n := d.read_f32(buf.data, 1152)
// d.free()
// ```

$load './tables.w'
$load './decoder.w'
$load './encoder.w'

// Info is the format and length of an MP3 stream.
pub struct Info {
	channels    int
	sample_rate int
	pcm_frames  i64 // `-1` if unknown
	bits        int // `0` because the samples are lossy
	bitrate     int // average bits per second
}

// is_mp3 returns `true` if the `n` bytes at `head` start an ID3v2 tag or MPEG Layer III frames.
pub fn is_mp3(head &u8, n int) bool {
	if n >= 3 && head[0] == `I` && head[1] == `D` && head[2] == `3` {
		return true
	}
	for i := 0; i + 4 <= n; i++ {
		h := head + isize(i)
		if !hdr_is_valid(h) {
			continue
		}
		if hdr_is_free_format(h) {
			if i == 0 {
				return true
			}
			continue
		}
		size := hdr_mp3_frame_bytes(h, 0) + hdr_padding(h)
		if i + size + 4 <= n {
			if is_hdr_same_stream(h, h + isize(size)) {
				return true
			}
		} else if i == 0 {
			return true
		}
	}
	return false
}
