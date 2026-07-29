// wav writes mono 8 bit PCM WAV files

fn put_le32(out []u8, v int) []u8 {
	res := out
	res << u8(v & 0xff)
	res << u8((v >> 8) & 0xff)
	res << u8((v >> 16) & 0xff)
	res << u8((v >> 24) & 0xff)
	return res
}

fn put_le16(out []u8, v int) []u8 {
	res := out
	res << u8(v & 0xff)
	res << u8((v >> 8) & 0xff)
	return res
}

fn put_tag(out []u8, s string) []u8 {
	res := out
	for i := 0; i < 4; i++ {
		res << s[i]
	}
	return res
}

// wav_mono8 returns a complete WAV containing `n` signed samples of `src` from `at`.
fn wav_mono8(src []u8, at int, n int, rate int) []u8 {
	out := []u8{}
	res := put_tag(out, 'RIFF')
	res = put_le32(res, 36 + n)
	res = put_tag(res, 'WAVE')
	res = put_tag(res, 'fmt ')
	res = put_le32(res, 16)
	res = put_le16(res, 1) // PCM
	res = put_le16(res, 1) // mono
	res = put_le32(res, rate)
	res = put_le32(res, rate) // one byte per sample per second
	res = put_le16(res, 1) // block align
	res = put_le16(res, 8) // bits per sample
	res = put_tag(res, 'data')
	res = put_le32(res, n)
	for i := 0; i < n; i++ {
		res << u8((int(src[at + i]) + 128) & 0xff)
	}
	return res
}
