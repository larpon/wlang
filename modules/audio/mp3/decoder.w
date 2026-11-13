// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import io

// The Layer III decoding is a port of minimp3 (CC0) by lieff.

c_max_mp3_frame_bytes :: 4096 // max bytes of one MP3 frame including free format MP3 frames
c_max_reservoir :: 511 // largest `main_data_begin`
c_main_data_len :: c_max_reservoir + c_max_mp3_frame_bytes + 8 // with 8 bytes for the Huffman lookahead past the end
c_decoder_delay :: 529 // delay of the synthesis filterbank in samples as LAME counts it
c_max_scf :: 255 - 4 - 210 // largest exponent of a scalefactor gain
c_max_scfi :: (c_max_scf + 3) & ~3 // `c_max_scf` rounded up to whole powers of 2
c_seek_reservoir_bytes :: 600 // MP3 frame bytes decoded before a seek target to fill the bit reservoir

struct BitStream {
	buf   &u8
	pos   int
	limit int
}

struct GranuleInfo {
	sfb               [40]u8
	part_23_length    int
	big_values        int
	scalefac_compress int
	global_gain       int
	block_type        int
	mixed_block_flag  int
	n_long_sfb        int
	n_short_sfb       int
	table_select      [3]int
	region_count      [3]int
	subblock_gain     [3]int
	preflag           int
	scalefac_scale    int
	count1_table      int
	scfsi             int
}

// Decoder decodes MPEG Layer III audio from an `io.Reader`.
pub struct Decoder {
	r                        &io.Reader
	alloc                    mem.Allocator
	stream_info              Info
	ref_header               [4]u8
	free_format_bytes        int
	mpeg1                    bool
	pcm_frames_per_mp3_frame int
	// file layout
	file_pos                 i64 // position of `r`
	data_start               i64 // first audio MP3 frame
	data_end                 i64 // end of audio MP3 frames or `-1` if unknown
	mp3_frame_pos            i64 // next MP3 frame to read
	offsets                  []i64
	has_index                bool
	// gapless trimming and position
	start_skip_pcm_frames    i64 // decoded PCM frames before the first output PCM frame
	skip_pcm_frames          i64 // decoded PCM frames left to drop
	remaining_pcm_frames     i64 // output PCM frames left or `-1` if unknown
	out_pos                  i64
	mp3_frame_number         int // index of the next MP3 frame to decode
	// decoder state
	header                   [4]u8
	mdct_overlap             [576]f32
	qmf_state                [960]f32
	reserv                   int
	reserv_buf               [c_max_reservoir]u8
	// scratch of one MP3 frame
	mp3_frame                [c_max_mp3_frame_bytes + 8]u8
	maindata                 [c_main_data_len]u8
	bs                       BitStream
	gr_info                  [4]GranuleInfo
	grbuf                    [1152]f32
	scf                      [40]f32
	syn                      [2112]f32
	ist_pos                  [78]u8
	pcm                      [2304]f32
	pcm_len                  int
	pcm_pos                  int
	pcm_ch                   int
}

fn (bs &BitStream) get_bits(n int) u32 {
	s := bs.pos & 7
	shl := n + s
	p := bs.buf
	i := bs.pos >> 3
	bs.pos += n
	if bs.pos > bs.limit {
		return 0
	}
	cache := u32(0)
	next := u32(p[i]) & (u32(255) >> s)
	i++
	shl -= 8
	for shl > 0 {
		cache |= next << shl
		next = u32(p[i])
		i++
		shl -= 8
	}
	return cache | (next >> -shl)
}

fn hdr_is_mono(h &u8) bool {
	return (h[3] & 0xC0) == 0xC0
}

fn hdr_is_ms_stereo(h &u8) bool {
	return (h[3] & 0xE0) == 0x60
}

fn hdr_is_free_format(h &u8) bool {
	return (h[2] & 0xF0) == 0
}

fn hdr_is_crc(h &u8) bool {
	return (h[1] & 1) == 0
}

fn hdr_has_padding(h &u8) bool {
	return (h[2] & 2) != 0
}

fn hdr_is_mpeg1(h &u8) bool {
	return (h[1] & 8) != 0
}

fn hdr_is_not_mpeg25(h &u8) bool {
	return (h[1] & 0x10) != 0
}

fn hdr_has_i_stereo(h &u8) bool {
	return (h[3] & 0x10) != 0
}

fn hdr_has_ms_stereo(h &u8) bool {
	return (h[3] & 0x20) != 0
}

fn hdr_layer(h &u8) int {
	return int(h[1] >> 1) & 3
}

fn hdr_bitrate_index(h &u8) int {
	return int(h[2] >> 4)
}

fn hdr_sample_rate_index(h &u8) int {
	return int(h[2] >> 2) & 3
}

fn hdr_is_8khz(h &u8) bool {
	return hdr_sample_rate_index(h) == 2 && (h[1] & 0x18) == 0
}

// hdr_rate_table returns sample rate index `0..7` of the scalefactor band tables.
fn hdr_rate_table(h &u8) int {
	i := hdr_sample_rate_index(h) + ((int(h[1] >> 3) & 1) + (int(h[1] >> 4) & 1)) * 3
	return if i != 0 { i - 1 } else { 0 }
}

fn hdr_is_valid(h &u8) bool {
	return h[0] == 0xFF && ((h[1] & 0xF0) == 0xF0 || (h[1] & 0xFE) == 0xE2) && hdr_layer(h) == 1 && hdr_bitrate_index(h) != 15 && hdr_sample_rate_index(h) != 3
}

// is_hdr_same_stream returns `true` if `h2` is a valid MP3 frame header of the same stream as `h1`.
fn is_hdr_same_stream(h1 &u8, h2 &u8) bool {
	return hdr_is_valid(h2) && ((h1[1] ^ h2[1]) & 0xFE) == 0 && ((h1[2] ^ h2[2]) & 0x0C) == 0 && hdr_is_free_format(h1) == hdr_is_free_format(h2)
}

fn hdr_bitrate_kbps(h &u8) int {
	mpeg1 := if hdr_is_mpeg1(h) { 1 } else { 0 }
	return 2 * int(c_half_rate[(mpeg1 * 3 + hdr_layer(h) - 1) * 15 + hdr_bitrate_index(h)])
}

fn hdr_sample_rate(h &u8) int {
	hz := match hdr_sample_rate_index(h) {
		0 { 44100 }
		1 { 48000 }
		else { 32000 }
	}
	if !hdr_is_mpeg1(h) {
		hz >>= 1
	}
	if !hdr_is_not_mpeg25(h) {
		hz >>= 1
	}
	return hz
}

fn hdr_mp3_frame_samples(h &u8) int {
	return if (h[1] & 14) == 2 && !hdr_is_mpeg1(h) { 576 } else { 1152 }
}

fn hdr_mp3_frame_bytes(h &u8, free_format_size int) int {
	mp3_frame_bytes := hdr_mp3_frame_samples(h) * hdr_bitrate_kbps(h) * 125 / hdr_sample_rate(h)
	return if mp3_frame_bytes != 0 { mp3_frame_bytes } else { free_format_size }
}

fn hdr_padding(h &u8) int {
	return if hdr_has_padding(h) { 1 } else { 0 }
}

fn hdr_side_info_len(h &u8) int {
	if hdr_is_mpeg1(h) {
		return if hdr_is_mono(h) { 17 } else { 32 }
	}
	return if hdr_is_mono(h) { 9 } else { 17 }
}

// read_side_info reads the side info of all granules and returns `main_data_begin`, or `-1` if invalid.
fn (d &Decoder) read_side_info(bs &BitStream, h &u8) int {
	scfsi := 0
	main_data_begin := 0
	part_23_sum := 0
	sr_idx := hdr_rate_table(h)
	mono := hdr_is_mono(h)
	gr_count := if mono { 1 } else { 2 }
	mpeg1 := hdr_is_mpeg1(h)
	if mpeg1 {
		gr_count *= 2
		main_data_begin = int(bs.get_bits(9))
		scfsi = int(bs.get_bits(7 + gr_count))
	} else {
		main_data_begin = int(bs.get_bits(8 + gr_count) >> gr_count)
	}
	for g in 0..gr_count {
		gr := &d.gr_info[g]
		if mono {
			scfsi <<= 4
		}
		gr.part_23_length = int(bs.get_bits(12))
		part_23_sum += gr.part_23_length
		gr.big_values = int(bs.get_bits(9))
		if gr.big_values > 288 {
			return -1
		}
		gr.global_gain = int(bs.get_bits(8))
		gr.scalefac_compress = int(bs.get_bits(if mpeg1 { 4 } else { 9 }))
		sfb_kind := 0
		gr.n_long_sfb = 22
		gr.n_short_sfb = 0
		tables := 0
		if bs.get_bits(1) != 0 {
			gr.block_type = int(bs.get_bits(2))
			if gr.block_type == 0 {
				return -1
			}
			gr.mixed_block_flag = int(bs.get_bits(1))
			gr.region_count[0] = 7
			gr.region_count[1] = 255
			if gr.block_type == 2 {
				scfsi &= 0x0F0F
				if gr.mixed_block_flag == 0 {
					gr.region_count[0] = 8
					sfb_kind = 1
					gr.n_long_sfb = 0
					gr.n_short_sfb = 39
				} else {
					sfb_kind = 2
					gr.n_long_sfb = if mpeg1 { 8 } else { 6 }
					gr.n_short_sfb = 30
				}
			}
			tables = int(bs.get_bits(10)) << 5
			gr.subblock_gain[0] = int(bs.get_bits(3))
			gr.subblock_gain[1] = int(bs.get_bits(3))
			gr.subblock_gain[2] = int(bs.get_bits(3))
		} else {
			gr.block_type = 0
			gr.mixed_block_flag = 0
			tables = int(bs.get_bits(15))
			gr.region_count[0] = int(bs.get_bits(4))
			gr.region_count[1] = int(bs.get_bits(3))
			gr.region_count[2] = 255
		}
		for i in 0..40 {
			gr.sfb[i] = match sfb_kind {
				0 {
					if i < 23 {
						c_scf_long[sr_idx * 23 + i]
					} else {
						u8(0)
					}
				}
				1 { c_scf_short[sr_idx * 40 + i] }
				else { c_scf_mixed[sr_idx * 40 + i] }
			}
		}
		gr.table_select[0] = tables >> 10
		gr.table_select[1] = (tables >> 5) & 31
		gr.table_select[2] = tables & 31
		gr.preflag = if mpeg1 {
			int(bs.get_bits(1))
		} else if gr.scalefac_compress >= 500 {
			1
		} else {
			0
		}
		gr.scalefac_scale = int(bs.get_bits(1))
		gr.count1_table = int(bs.get_bits(1))
		gr.scfsi = (scfsi >> 12) & 15
		scfsi <<= 4
	}
	if part_23_sum + bs.pos > bs.limit + main_data_begin * 8 {
		return -1
	}
	return main_data_begin
}

fn read_scalefactors(scf &u8, ist_pos &u8, scf_size &int, scf_count &u8, bs &BitStream, scfsi_bits int) {
	scfsi := scfsi_bits
	at := 0
	for i := 0; i < 4 && scf_count[i] != 0; i++ {
		cnt := int(scf_count[i])
		if (scfsi & 8) != 0 {
			for k in 0..cnt {
				scf[at + k] = ist_pos[at + k]
			}
		} else {
			bits := scf_size[i]
			if bits == 0 {
				for k in 0..cnt {
					scf[at + k] = 0
					ist_pos[at + k] = 0
				}
			} else {
				max_scf := if scfsi < 0 { (1 << bits) - 1 } else { -1 }
				for k in 0..cnt {
					s := int(bs.get_bits(bits))
					ist_pos[at + k] = if s == max_scf { u8(255) } else { u8(s) }
					scf[at + k] = u8(s)
				}
			}
		}
		at += cnt
		scfsi *= 2
	}
	scf[at] = 0
	scf[at + 1] = 0
	scf[at + 2] = 0
}

// ldexp_q2 returns `y` times 2^(-`exp_q2` / 4).
fn ldexp_q2(y f32, exp_q2 int) f32 {
	v := y
	left := exp_q2
	for {
		e := if left < 120 { left } else { 120 }
		// NOTE: the shift is a separate `int`, `f32(a >> b)` is wrong on `jit`
		scale := (1 << 30) >> (e >> 2)
		v *= c_expfrac[e & 3] * f32(scale)
		left -= e
		if left <= 0 {
			break
		}
	}
	return v
}

fn decode_scalefactors(h &u8, ist_pos &u8, bs &BitStream, gr &GranuleInfo, scf &f32, ch int) {
	part_at := 0
	if gr.n_short_sfb != 0 {
		part_at += 28
	}
	if gr.n_long_sfb == 0 {
		part_at += 28
	}
	scf_size := [4]int{}
	iscf := [40]u8{}
	scf_shift := gr.scalefac_scale + 1
	scfsi := gr.scfsi
	if hdr_is_mpeg1(h) {
		slens := int(c_scfc_decode[gr.scalefac_compress])
		scf_size[0] = slens >> 2
		scf_size[1] = slens >> 2
		scf_size[2] = slens & 3
		scf_size[3] = slens & 3
	} else {
		ist := if hdr_has_i_stereo(h) && ch != 0 { 1 } else { 0 }
		sfc := gr.scalefac_compress >> ist
		k := ist * 3 * 4
		for sfc >= 0 {
			modprod := 1
			for i := 3; i >= 0; i-- {
				scf_size[i] = sfc / modprod % int(c_lsf_mod[k + i])
				modprod *= int(c_lsf_mod[k + i])
			}
			sfc -= modprod
			k += 4
		}
		part_at += k
		scfsi = -16
	}
	counts := [4]u8{}
	for i in 0..4 {
		counts[i] = c_scf_partitions[part_at + i]
	}
	read_scalefactors(&iscf[0], ist_pos, &scf_size[0], &counts[0], bs, scfsi)
	if gr.n_short_sfb != 0 {
		sh := 3 - scf_shift
		for i := 0; i < gr.n_short_sfb; i += 3 {
			for w in 0..3 {
				iscf[gr.n_long_sfb + i + w] += u8(gr.subblock_gain[w] << sh)
			}
		}
	} else if gr.preflag != 0 {
		for i in 0..10 {
			iscf[11 + i] += c_preamp[i]
		}
	}
	gain_exp := gr.global_gain - 4 - 210 - if hdr_is_ms_stereo(h) { 2 } else { 0 }
	gain_base := 1 << (c_max_scfi / 4)
	gain := ldexp_q2(f32(gain_base), c_max_scfi - gain_exp)
	for i in 0..gr.n_long_sfb + gr.n_short_sfb {
		scf[i] = ldexp_q2(gain, int(iscf[i]) << scf_shift)
	}
}

fn pow_43(value int) f32 {
	if value < 129 {
		return c_pow43[16 + value]
	}
	x := value
	mult := f32(256)
	if x < 1024 {
		mult = 16
		x <<= 3
	}
	sign := (2 * x) & 64
	frac := f32((x & 63) - sign) / f32((x & ~63) + sign)
	return c_pow43[16 + ((x + sign) >> 6)] * (f32(1) + frac * (f32(4.0 / 3.0) + frac * f32(2.0 / 9.0))) * mult
}

// huffman decodes the spectral values of one granule into `dst` and scales them by the band factors of `scf`.
fn huffman(dst &f32, bs &BitStream, gr &GranuleInfo, scf &f32, layer3gr_limit int) {
	buf := bs.buf
	one := f32(0)
	ireg := 0
	big_val_cnt := gr.big_values
	si := 0
	ci := 0
	di := 0
	ni := bs.pos / 8
	cache := (((u32(buf[ni]) * 256 + u32(buf[ni + 1])) * 256 + u32(buf[ni + 2])) * 256 + u32(buf[ni + 3])) << (bs.pos & 7)
	sh := (bs.pos & 7) - 8
	ni += 4
	np := 0
	for big_val_cnt > 0 {
		tab_num := gr.table_select[ireg]
		sfb_cnt := gr.region_count[ireg]
		ireg++
		cb := int(c_huff_tab_index[tab_num])
		linbits := int(c_linbits[tab_num])
		for {
			np = int(gr.sfb[si]) / 2
			si++
			pairs := if big_val_cnt < np { big_val_cnt } else { np }
			one = scf[ci]
			ci++
			for {
				w := 5
				leaf := int(c_huff_tabs[cb + int(cache >> 27)])
				for leaf < 0 {
					cache <<= w
					sh += w
					w = leaf & 7
					leaf = int(c_huff_tabs[cb + int(cache >> (32 - w)) - (leaf >> 3)])
				}
				cache <<= leaf >> 8
				sh += leaf >> 8
				for _ in 0..2 {
					lsb := leaf & 0x0F
					if lsb == 15 && linbits != 0 {
						lsb += int(cache >> (32 - linbits))
						cache <<= linbits
						sh += linbits
						for sh >= 0 {
							cache |= u32(buf[ni]) << sh
							ni++
							sh -= 8
						}
						v := one * pow_43(lsb)
						dst[di] = if i32(cache) < 0 { -v } else { v }
					} else {
						dst[di] = c_pow43[16 + lsb - 16 * int(cache >> 31)] * one
					}
					if lsb != 0 {
						cache <<= 1
						sh++
					}
					di++
					leaf >>= 4
				}
				for sh >= 0 {
					cache |= u32(buf[ni]) << sh
					ni++
					sh -= 8
				}
				pairs--
				if pairs <= 0 {
					break
				}
			}
			big_val_cnt -= np
			sfb_cnt--
			if big_val_cnt <= 0 || sfb_cnt < 0 {
				break
			}
		}
	}
	np = 1 - big_val_cnt
	tab33 := gr.count1_table != 0
	for {
		idx := int(cache >> 28)
		leaf := int(if tab33 { c_huff_tab33[idx] } else { c_huff_tab32[idx] })
		if (leaf & 8) == 0 {
			idx2 := (leaf >> 3) + int((cache << 4) >> (32 - (leaf & 3)))
			leaf = int(if tab33 { c_huff_tab33[idx2] } else { c_huff_tab32[idx2] })
		}
		cache <<= leaf & 7
		sh += leaf & 7
		if ni * 8 - 24 + sh > layer3gr_limit {
			break
		}
		np--
		if np == 0 {
			np = int(gr.sfb[si]) / 2
			si++
			if np == 0 {
				break
			}
			one = scf[ci]
			ci++
		}
		if (leaf & 128) != 0 {
			dst[di] = if i32(cache) < 0 { -one } else { one }
			cache <<= 1
			sh++
		}
		if (leaf & 64) != 0 {
			dst[di + 1] = if i32(cache) < 0 { -one } else { one }
			cache <<= 1
			sh++
		}
		np--
		if np == 0 {
			np = int(gr.sfb[si]) / 2
			si++
			if np == 0 {
				break
			}
			one = scf[ci]
			ci++
		}
		if (leaf & 32) != 0 {
			dst[di + 2] = if i32(cache) < 0 { -one } else { one }
			cache <<= 1
			sh++
		}
		if (leaf & 16) != 0 {
			dst[di + 3] = if i32(cache) < 0 { -one } else { one }
			cache <<= 1
			sh++
		}
		for sh >= 0 {
			cache |= u32(buf[ni]) << sh
			ni++
			sh -= 8
		}
		di += 4
	}
	bs.pos = layer3gr_limit
}

fn midside_stereo(grbuf &f32, at int, n int) {
	for i in at..at + n {
		a := grbuf[i]
		b := grbuf[i + 576]
		grbuf[i] = a + b
		grbuf[i + 576] = a - b
	}
}

fn stereo_top_band(grbuf &f32, sfb &u8, nbands int, max_band &int) {
	max_band[0] = -1
	max_band[1] = -1
	max_band[2] = -1
	at := 576
	for i in 0..nbands {
		for k := 0; k < int(sfb[i]); k += 2 {
			if grbuf[at + k] != 0 || grbuf[at + k + 1] != 0 {
				max_band[i % 3] = i
				break
			}
		}
		at += int(sfb[i])
	}
}

fn stereo_process(grbuf &f32, ist_pos &u8, sfb &u8, h &u8, max_band &int, mpeg2_sh int) {
	mpeg1 := hdr_is_mpeg1(h)
	ms := hdr_has_ms_stereo(h)
	max_pos := if mpeg1 { 7 } else { 64 }
	at := 0
	for i := 0; sfb[i] != 0; i++ {
		ipos := int(ist_pos[i])
		n := int(sfb[i])
		if i > max_band[i % 3] && ipos < max_pos {
			s := if ms { f32(1.41421356) } else { f32(1) }
			kl := f32(1)
			kr := f32(1)
			if mpeg1 {
				kl = c_pan[2 * ipos]
				kr = c_pan[2 * ipos + 1]
			} else {
				kr = ldexp_q2(1, ((ipos + 1) >> 1) << mpeg2_sh)
				if (ipos & 1) != 0 {
					kl = kr
					kr = 1
				}
			}
			for k in at..at + n {
				grbuf[k + 576] = grbuf[k] * kr * s
				grbuf[k] = grbuf[k] * kl * s
			}
		} else if ms {
			midside_stereo(grbuf, at, n)
		}
		at += n
	}
}

fn intensity_stereo(grbuf &f32, ist_pos &u8, gr &GranuleInfo, gr_right &GranuleInfo, h &u8) {
	max_band := [3]int{}
	n_sfb := gr.n_long_sfb + gr.n_short_sfb
	max_blocks := if gr.n_short_sfb != 0 { 3 } else { 1 }
	stereo_top_band(grbuf, &gr.sfb[0], n_sfb, &max_band[0])
	if gr.n_long_sfb != 0 {
		top := max_band[0]
		if max_band[1] > top {
			top = max_band[1]
		}
		if max_band[2] > top {
			top = max_band[2]
		}
		max_band[0] = top
		max_band[1] = top
		max_band[2] = top
	}
	default_pos := if hdr_is_mpeg1(h) { u8(3) } else { u8(0) }
	for i in 0..max_blocks {
		itop := n_sfb - max_blocks + i
		prev := itop - max_blocks
		ist_pos[itop] = if max_band[i] >= prev { default_pos } else { ist_pos[prev] }
	}
	stereo_process(grbuf, ist_pos, &gr.sfb[0], h, &max_band[0], gr_right.scalefac_compress & 1)
}

fn reorder(grbuf &f32, at int, scratch &f32, sfb &u8) {
	src := at
	dst := 0
	for b := 0; sfb[b] != 0; b += 3 {
		n := int(sfb[b])
		for i in 0..n {
			scratch[dst] = grbuf[src + i]
			scratch[dst + 1] = grbuf[src + i + n]
			scratch[dst + 2] = grbuf[src + i + 2 * n]
			dst += 3
		}
		src += 3 * n
	}
	for i in 0..dst {
		grbuf[at + i] = scratch[i]
	}
}

fn antialias(grbuf &f32, nbands int) {
	at := 0
	for _ in 0..nbands {
		for i in 0..8 {
			u := grbuf[at + 18 + i]
			d := grbuf[at + 17 - i]
			grbuf[at + 18 + i] = u * c_aa[i] - d * c_aa[8 + i]
			grbuf[at + 17 - i] = u * c_aa[8 + i] + d * c_aa[i]
		}
		at += 18
	}
}

fn dct3_9(y &f32) {
	s0 := y[0]
	s2 := y[2]
	s4 := y[4]
	s6 := y[6]
	s8 := y[8]
	t0 := s0 + s6 * f32(0.5)
	s0 -= s6
	t4 := (s4 + s2) * f32(0.93969262)
	t2 := (s8 + s2) * f32(0.76604444)
	s6 = (s4 - s8) * f32(0.17364818)
	s4 += s8 - s2
	s2 = s0 - s4 * f32(0.5)
	y[4] = s4 + s0
	s8 = t0 - t2 + s6
	s0 = t0 - t4 + t2
	s4 = t0 + t4 - s6
	s1 := y[1]
	s3 := y[3]
	s5 := y[5]
	s7 := y[7]
	s3 *= f32(0.86602540)
	t0 = (s5 + s1) * f32(0.98480775)
	t4 = (s5 - s7) * f32(0.34202014)
	t2 = (s1 + s7) * f32(0.64278761)
	s1 = (s1 - s5 - s7) * f32(0.86602540)
	s5 = t0 - s3 - t2
	s7 = t4 - s3 - t0
	s3 = t4 + s3 - t2
	y[0] = s4 - s7
	y[1] = s2 + s1
	y[2] = s0 - s3
	y[3] = s8 + s5
	y[5] = s8 - s5
	y[6] = s0 + s3
	y[7] = s2 - s1
	y[8] = s4 + s7
}

fn imdct36(grbuf &f32, at int, overlap &f32, overlap_at int, window_at int, nbands int) {
	co := [9]f32{}
	si := [9]f32{}
	g := at
	o := overlap_at
	for _ in 0..nbands {
		co[0] = -grbuf[g]
		si[0] = grbuf[g + 17]
		for i in 0..4 {
			si[8 - 2 * i] = grbuf[g + 4 * i + 1] - grbuf[g + 4 * i + 2]
			co[1 + 2 * i] = grbuf[g + 4 * i + 1] + grbuf[g + 4 * i + 2]
			si[7 - 2 * i] = grbuf[g + 4 * i + 4] - grbuf[g + 4 * i + 3]
			co[2 + 2 * i] = -(grbuf[g + 4 * i + 3] + grbuf[g + 4 * i + 4])
		}
		dct3_9(&co[0])
		dct3_9(&si[0])
		si[1] = -si[1]
		si[3] = -si[3]
		si[5] = -si[5]
		si[7] = -si[7]
		for i in 0..9 {
			ovl := overlap[o + i]
			sum := co[i] * c_twid9[9 + i] + si[i] * c_twid9[i]
			overlap[o + i] = co[i] * c_twid9[i] - si[i] * c_twid9[9 + i]
			grbuf[g + i] = ovl * c_mdct_window[window_at + i] - sum * c_mdct_window[window_at + 9 + i]
			grbuf[g + 17 - i] = ovl * c_mdct_window[window_at + 9 + i] + sum * c_mdct_window[window_at + i]
		}
		g += 18
		o += 9
	}
}

fn idct3(x0 f32, x1 f32, x2 f32, dst &f32) {
	m1 := x1 * f32(0.86602540)
	a1 := x0 - x2 * f32(0.5)
	dst[1] = x0 + x2
	dst[0] = a1 + m1
	dst[2] = a1 - m1
}

// imdct12 transforms the short window of `x` at stride 3 into `dst` and `overlap`.
fn imdct12(x &f32, dst &f32, overlap &f32) {
	co := [3]f32{}
	si := [3]f32{}
	idct3(-x[0], x[6] + x[3], x[12] + x[9], &co[0])
	idct3(x[15], x[12] - x[9], x[6] - x[3], &si[0])
	si[1] = -si[1]
	for i in 0..3 {
		ovl := overlap[i]
		sum := co[i] * c_twid3[3 + i] + si[i] * c_twid3[i]
		overlap[i] = co[i] * c_twid3[i] - si[i] * c_twid3[3 + i]
		dst[i] = ovl * c_twid3[2 - i] - sum * c_twid3[5 - i]
		dst[5 - i] = ovl * c_twid3[5 - i] + sum * c_twid3[2 - i]
	}
}

fn imdct_short(grbuf &f32, at int, overlap &f32, overlap_at int, nbands int) {
	tmp := [18]f32{}
	g := at
	o := overlap_at
	for _ in 0..nbands {
		for i in 0..18 {
			tmp[i] = grbuf[g + i]
		}
		for i in 0..6 {
			grbuf[g + i] = overlap[o + i]
		}
		gp := grbuf + isize(g * 4)
		op := overlap + isize(o * 4)
		imdct12(&tmp[0], gp + isize(6 * 4), op + isize(6 * 4))
		imdct12(&tmp[1], gp + isize(12 * 4), op + isize(6 * 4))
		imdct12(&tmp[2], op, op + isize(6 * 4))
		g += 18
		o += 9
	}
}

fn change_sign(grbuf &f32) {
	for at := 18; at < 576; at += 36 {
		for i := 1; i < 18; i += 2 {
			grbuf[at + i] = -grbuf[at + i]
		}
	}
}

fn imdct_granule(grbuf &f32, overlap &f32, overlap_at int, block_type int, n_long_bands int) {
	if n_long_bands != 0 {
		imdct36(grbuf, 0, overlap, overlap_at, 0, n_long_bands)
	}
	g := 18 * n_long_bands
	o := overlap_at + 9 * n_long_bands
	if block_type == 2 {
		imdct_short(grbuf, g, overlap, o, 32 - n_long_bands)
	} else {
		imdct36(grbuf, g, overlap, o, if block_type == 3 { 18 } else { 0 }, 32 - n_long_bands)
	}
}

fn (d &Decoder) save_reservoir() {
	pos := (d.bs.pos + 7) / 8
	remains := d.bs.limit / 8 - pos
	if remains > c_max_reservoir {
		pos += remains - c_max_reservoir
		remains = c_max_reservoir
	}
	for i in 0..remains {
		d.reserv_buf[i] = d.maindata[pos + i]
	}
	d.reserv = if remains > 0 { remains } else { 0 }
}

// restore_reservoir restores the reservoir bytes into `maindata` with the main data of the MP3 frame and
// returns `true` if the reservoir has `main_data_begin` bytes.
fn (d &Decoder) restore_reservoir(mp3_frame_bs &BitStream, main_data_begin int) bool {
	mp3_frame_bytes := (mp3_frame_bs.limit - mp3_frame_bs.pos) / 8
	bytes_have := if d.reserv < main_data_begin { d.reserv } else { main_data_begin }
	from := if d.reserv > main_data_begin { d.reserv - main_data_begin } else { 0 }
	for i in 0..bytes_have {
		d.maindata[i] = d.reserv_buf[from + i]
	}
	src := mp3_frame_bs.pos / 8
	for i in 0..mp3_frame_bytes {
		d.maindata[bytes_have + i] = mp3_frame_bs.buf[src + i]
	}
	for i in 0..8 {
		d.maindata[bytes_have + mp3_frame_bytes + i] = 0
	}
	d.bs = BitStream{
		buf:   &d.maindata[0]
		pos:   0
		limit: (bytes_have + mp3_frame_bytes) * 8
	}
	return d.reserv >= main_data_begin
}

fn (d &Decoder) decode_granule(gr_at int, nch int) {
	h := &d.header[0]
	grbuf := &d.grbuf[0]
	for ch in 0..nch {
		gr := &d.gr_info[gr_at + ch]
		layer3gr_limit := d.bs.pos + gr.part_23_length
		decode_scalefactors(h, &d.ist_pos[ch * 39], &d.bs, gr, &d.scf[0], ch)
		huffman(grbuf + isize(ch * 576 * 4), &d.bs, gr, &d.scf[0], layer3gr_limit)
	}
	if hdr_has_i_stereo(h) {
		intensity_stereo(grbuf, &d.ist_pos[39], &d.gr_info[gr_at], &d.gr_info[gr_at + 1], h)
	} else if hdr_is_ms_stereo(h) {
		midside_stereo(grbuf, 0, 576)
	}
	for ch in 0..nch {
		gr := &d.gr_info[gr_at + ch]
		chbuf := grbuf + isize(ch * 576 * 4)
		aa_bands := 31
		n_long_bands := if gr.mixed_block_flag != 0 { 2 } else { 0 }
		if hdr_is_8khz(h) {
			n_long_bands <<= 1
		}
		if gr.n_short_sfb != 0 {
			aa_bands = n_long_bands - 1
			reorder(chbuf, n_long_bands * 18, &d.syn[0], &gr.sfb[gr.n_long_sfb])
		}
		antialias(chbuf, aa_bands)
		imdct_granule(chbuf, &d.mdct_overlap[0], ch * 288, gr.block_type, n_long_bands)
		change_sign(chbuf)
	}
}

fn dct_ii(grbuf &f32, n int) {
	t := [32]f32{}
	for k in 0..n {
		for i in 0..8 {
			x0 := grbuf[k + i * 18]
			x1 := grbuf[k + (15 - i) * 18]
			x2 := grbuf[k + (16 + i) * 18]
			x3 := grbuf[k + (31 - i) * 18]
			t0 := x0 + x3
			t1 := x1 + x2
			t2 := (x1 - x2) * c_sec[3 * i]
			t3 := (x0 - x3) * c_sec[3 * i + 1]
			t[i] = t0 + t1
			t[8 + i] = (t0 - t1) * c_sec[3 * i + 2]
			t[16 + i] = t3 + t2
			t[24 + i] = (t3 - t2) * c_sec[3 * i + 2]
		}
		for b := 0; b < 32; b += 8 {
			x0 := t[b]
			x1 := t[b + 1]
			x2 := t[b + 2]
			x3 := t[b + 3]
			x4 := t[b + 4]
			x5 := t[b + 5]
			x6 := t[b + 6]
			x7 := t[b + 7]
			xt := x0 - x7
			x0 += x7
			x7 = x1 - x6
			x1 += x6
			x6 = x2 - x5
			x2 += x5
			x5 = x3 - x4
			x3 += x4
			x4 = x0 - x3
			x0 += x3
			x3 = x1 - x2
			x1 += x2
			t[b] = x0 + x1
			t[b + 4] = (x0 - x1) * f32(0.70710677)
			x5 = x5 + x6
			x6 = (x6 + x7) * f32(0.70710677)
			x7 = x7 + xt
			x3 = (x3 + x4) * f32(0.70710677)
			// rotate by PI/8
			x5 -= x7 * f32(0.198912367)
			x7 += x5 * f32(0.382683432)
			x5 -= x7 * f32(0.198912367)
			x0 = xt - x6
			xt += x6
			t[b + 1] = (xt + x7) * f32(0.50979561)
			t[b + 2] = (x4 + x3) * f32(0.54119611)
			t[b + 3] = (x0 - x5) * f32(0.60134488)
			t[b + 5] = (x0 + x5) * f32(0.89997619)
			t[b + 6] = (x4 - x3) * f32(1.30656302)
			t[b + 7] = (xt - x7) * f32(2.56291556)
		}
		y := k
		for i in 0..7 {
			grbuf[y] = t[i]
			grbuf[y + 18] = t[16 + i] + t[24 + i] + t[24 + i + 1]
			grbuf[y + 2 * 18] = t[8 + i] + t[8 + i + 1]
			grbuf[y + 3 * 18] = t[16 + i + 1] + t[24 + i] + t[24 + i + 1]
			y += 4 * 18
		}
		grbuf[y] = t[7]
		grbuf[y + 18] = t[16 + 7] + t[24 + 7]
		grbuf[y + 2 * 18] = t[8 + 7]
		grbuf[y + 3 * 18] = t[24 + 7]
	}
}

fn synth_pair(pcm &f32, pcm_at int, nch int, z &f32, z_at int) {
	a := (z[z_at + 14 * 64] - z[z_at]) * 29
	a += (z[z_at + 1 * 64] + z[z_at + 13 * 64]) * 213
	a += (z[z_at + 12 * 64] - z[z_at + 2 * 64]) * 459
	a += (z[z_at + 3 * 64] + z[z_at + 11 * 64]) * 2037
	a += (z[z_at + 10 * 64] - z[z_at + 4 * 64]) * 5153
	a += (z[z_at + 5 * 64] + z[z_at + 9 * 64]) * 6574
	a += (z[z_at + 8 * 64] - z[z_at + 6 * 64]) * 37489
	a += z[z_at + 7 * 64] * 75038
	pcm[pcm_at] = a * f32(1.0 / 32768.0)
	zz := z_at + 2
	a = z[zz + 14 * 64] * 104
	a += z[zz + 12 * 64] * 1567
	a += z[zz + 10 * 64] * 9727
	a += z[zz + 8 * 64] * 64019
	a += z[zz + 6 * 64] * -9975
	a += z[zz + 4 * 64] * -45
	a += z[zz + 2 * 64] * 146
	a += z[zz] * -5
	pcm[pcm_at + 16 * nch] = a * f32(1.0 / 32768.0)
}

// synth runs the synthesis filterbank on two time slots of `grbuf` starting at `x_at`.
fn synth(grbuf &f32, x_at int, nch int, pcm &f32, pcm_at int, lins &f32, lins_at int) {
	xl := x_at
	xr := x_at + 576 * (nch - 1)
	dstl := pcm_at
	dstr := pcm_at + nch - 1
	zlin := lins_at + 15 * 64
	scale := f32(1.0 / 32768.0)
	lins[zlin + 4 * 15] = grbuf[xl + 18 * 16]
	lins[zlin + 4 * 15 + 1] = grbuf[xr + 18 * 16]
	lins[zlin + 4 * 15 + 2] = grbuf[xl]
	lins[zlin + 4 * 15 + 3] = grbuf[xr]
	lins[zlin + 4 * 31] = grbuf[xl + 1 + 18 * 16]
	lins[zlin + 4 * 31 + 1] = grbuf[xr + 1 + 18 * 16]
	lins[zlin + 4 * 31 + 2] = grbuf[xl + 1]
	lins[zlin + 4 * 31 + 3] = grbuf[xr + 1]
	synth_pair(pcm, dstr, nch, lins, lins_at + 4 * 15 + 1)
	synth_pair(pcm, dstr + 32 * nch, nch, lins, lins_at + 4 * 15 + 64 + 1)
	synth_pair(pcm, dstl, nch, lins, lins_at + 4 * 15)
	synth_pair(pcm, dstl + 32 * nch, nch, lins, lins_at + 4 * 15 + 64)
	a := [4]f32{}
	b := [4]f32{}
	wi := 0
	for i := 14; i >= 0; i-- {
		lins[zlin + 4 * i] = grbuf[xl + 18 * (31 - i)]
		lins[zlin + 4 * i + 1] = grbuf[xr + 18 * (31 - i)]
		lins[zlin + 4 * i + 2] = grbuf[xl + 1 + 18 * (31 - i)]
		lins[zlin + 4 * i + 3] = grbuf[xr + 1 + 18 * (31 - i)]
		lins[zlin + 4 * (i + 16)] = grbuf[xl + 1 + 18 * (1 + i)]
		lins[zlin + 4 * (i + 16) + 1] = grbuf[xr + 1 + 18 * (1 + i)]
		lins[zlin + 4 * (i - 16) + 2] = grbuf[xl + 18 * (1 + i)]
		lins[zlin + 4 * (i - 16) + 3] = grbuf[xr + 18 * (1 + i)]
		for k in 0..8 {
			w0 := c_syn_win[wi]
			w1 := c_syn_win[wi + 1]
			wi += 2
			vz := zlin + 4 * i - k * 64
			vy := zlin + 4 * i - (15 - k) * 64
			for j in 0..4 {
				bz := lins[vz + j] * w1 + lins[vy + j] * w0
				if k == 0 {
					b[j] = bz
					a[j] = lins[vz + j] * w0 - lins[vy + j] * w1
				} else if (k & 1) == 0 {
					b[j] += bz
					a[j] += lins[vz + j] * w0 - lins[vy + j] * w1
				} else {
					b[j] += bz
					a[j] += lins[vy + j] * w1 - lins[vz + j] * w0
				}
			}
		}
		pcm[dstr + (15 - i) * nch] = a[1] * scale
		pcm[dstr + (17 + i) * nch] = b[1] * scale
		pcm[dstl + (15 - i) * nch] = a[0] * scale
		pcm[dstl + (17 + i) * nch] = b[0] * scale
		pcm[dstr + (47 - i) * nch] = a[3] * scale
		pcm[dstr + (49 + i) * nch] = b[3] * scale
		pcm[dstl + (47 - i) * nch] = a[2] * scale
		pcm[dstl + (49 + i) * nch] = b[2] * scale
	}
}

fn (d &Decoder) synth_granule(pcm_at int, nch int) {
	grbuf := &d.grbuf[0]
	for ch in 0..nch {
		dct_ii(grbuf + isize(ch * 576 * 4), 18)
	}
	for i in 0..960 {
		d.syn[i] = d.qmf_state[i]
	}
	for i := 0; i < 18; i += 2 {
		synth(grbuf, i, nch, &d.pcm[0], pcm_at + 32 * nch * i, &d.syn[0], i * 64)
	}
	for i in 0..960 {
		d.qmf_state[i] = d.syn[18 * 64 + i]
	}
}

// decode_mp3_frame decodes the MP3 frame in `mp3_frame` into `pcm` and returns `false` if its bit reservoir is missing.
fn (d &Decoder) decode_mp3_frame(mp3_frame_len int) bool {
	h := &d.mp3_frame[0]
	for i in 0..4 {
		d.header[i] = d.mp3_frame[i]
	}
	nch := if hdr_is_mono(h) { 1 } else { 2 }
	mp3_frame_bs := BitStream{
		buf:   h + isize(4)
		pos:   0
		limit: (mp3_frame_len - 4) * 8
	}
	if hdr_is_crc(h) {
		mp3_frame_bs.get_bits(16)
	}
	main_data_begin := d.read_side_info(&mp3_frame_bs, h)
	if main_data_begin < 0 || mp3_frame_bs.pos > mp3_frame_bs.limit {
		d.reserv = 0
		return false
	}
	ok := d.restore_reservoir(&mp3_frame_bs, main_data_begin)
	if ok {
		granules := if hdr_is_mpeg1(h) { 2 } else { 1 }
		for igr in 0..granules {
			for i in 0..1152 {
				d.grbuf[i] = 0
			}
			d.decode_granule(igr * nch, nch)
			d.synth_granule(igr * 576 * nch, nch)
		}
	}
	d.save_reservoir()
	return ok
}

// read_at reads up to `n` bytes at file offset `off` into `dst` and returns the count read.
fn (d &Decoder) read_at(off i64, dst &u8, n int) int {
	if off != d.file_pos {
		d.r.seek(u64(off)) or { return 0 }
		d.file_pos = off
	}
	got := d.r.read(dst, n) or { 0 }
	d.file_pos += i64(got)
	return got
}

// mp3_frame_len_at returns the size of the MP3 frame at `off`, or `0` if no MP3 frame of the stream starts there.
fn (d &Decoder) mp3_frame_len_at(off i64) int {
	hdr := [4]u8{}
	if d.data_end >= 0 && off + 4 > d.data_end {
		return 0
	}
	if d.read_at(off, &hdr[0], 4) < 4 || !is_hdr_same_stream(&d.ref_header[0], &hdr[0]) {
		return 0
	}
	n := hdr_mp3_frame_bytes(&hdr[0], d.free_format_bytes) + hdr_padding(&hdr[0])
	return if n > 4 && n <= c_max_mp3_frame_bytes { n } else { 0 }
}

// read_mp3_frame reads the next MP3 frame into `mp3_frame` and returns its size, or `0` at end.
fn (d &Decoder) read_mp3_frame() int {
	for {
		if d.data_end >= 0 && d.mp3_frame_pos + 4 > d.data_end {
			return 0
		}
		n := d.mp3_frame_len_at(d.mp3_frame_pos)
		if n > 0 {
			got := d.read_at(d.mp3_frame_pos, &d.mp3_frame[0], n)
			if got < n {
				return 0
			}
			d.mp3_frame_pos += i64(n)
			return n
		}
		// skip junk byte by byte until the next MP3 frame header
		if d.data_end < 0 {
			probe := [1]u8{}
			if d.read_at(d.mp3_frame_pos, &probe[0], 1) < 1 {
				return 0
			}
		}
		d.mp3_frame_pos++
	}
	return 0
}

// decode_next decodes the next MP3 frame into `pcm` and returns `false` at end.
fn (d &Decoder) decode_next() bool {
	n := d.read_mp3_frame()
	if n == 0 {
		return false
	}
	nch := if hdr_is_mono(&d.mp3_frame[0]) { 1 } else { 2 }
	spf := hdr_mp3_frame_samples(&d.mp3_frame[0])
	if !d.decode_mp3_frame(n) {
		for i in 0..spf * nch {
			d.pcm[i] = 0
		}
	}
	d.pcm_ch = nch
	d.pcm_len = spf
	d.pcm_pos = 0
	d.mp3_frame_number++
	return true
}

fn read_be32(p &u8, at int) i64 {
	return i64(p[at]) << 24 | i64(p[at + 1]) << 16 | i64(p[at + 2]) << 8 | i64(p[at + 3])
}

fn syncsafe32(p &u8, at int) i64 {
	return i64(p[at] & 0x7F) << 21 | i64(p[at + 1] & 0x7F) << 14 | i64(p[at + 2] & 0x7F) << 7 | i64(p[at + 3] & 0x7F)
}

// skip_tags skips ID3v2, ID3v1 and APE tags. It sets `data_start` after ID3v2 tags and `data_end` before ID3v1 and
// APE tags.
fn (d &Decoder) skip_tags() {
	buf := [32]u8{}
	for {
		if d.read_at(d.data_start, &buf[0], 10) < 10 || buf[0] != `I` || buf[1] != `D` || buf[2] != `3` {
			break
		}
		footer := if (buf[5] & 0x10) != 0 { i64(10) } else { i64(0) }
		d.data_start += 10 + syncsafe32(&buf[0], 6) + footer
	}
	if d.data_end < 0 {
		return
	}
	if d.data_end - 128 >= d.data_start && d.read_at(d.data_end - 128, &buf[0], 3) == 3 && buf[0] == `T` && buf[1] == `A`
		&& buf[2] == `G` {
		d.data_end -= 128
	}
	if d.data_end - 32 >= d.data_start && d.read_at(d.data_end - 32, &buf[0], 32) == 32 && buf[0] == `A` && buf[1] == `P`
		&& buf[2] == `E` && buf[3] == `T` && buf[4] == `A` && buf[5] == `G` && buf[6] == `E` && buf[7] == `X` {
		size := i64(buf[12]) | i64(buf[13]) << 8 | i64(buf[14]) << 16 | i64(buf[15]) << 24
		header := if (buf[23] & 0x80) != 0 { i64(32) } else { i64(0) }
		if d.data_end - size - header >= d.data_start {
			d.data_end -= size + header
		}
	}
}

// find_first_mp3_frame finds the first MP3 frame followed by an MP3 frame of the same stream and returns its offset.
fn (d &Decoder) find_first_mp3_frame() !i64 {
	window := c_max_mp3_frame_bytes
	off := d.data_start
	buf := &d.maindata[0]
	for {
		got := d.read_at(off, buf, window)
		if got < 4 {
			break
		}
		for i := 0; i + 4 <= got; i++ {
			h := buf + isize(i)
			if !hdr_is_valid(h) {
				continue
			}
			for k in 0..4 {
				d.ref_header[k] = h[k]
			}
			pos := off + i64(i)
			d.free_format_bytes = 0
			if hdr_is_free_format(h) {
				d.free_format_bytes = d.find_free_format_bytes(pos)
				if d.free_format_bytes == 0 {
					continue
				}
			}
			n := d.mp3_frame_len_at(pos)
			if n > 0 {
				next := d.mp3_frame_len_at(pos + i64(n))
				at_end := d.data_end >= 0 && pos + i64(n) >= d.data_end
				if next > 0 || at_end {
					return pos
				}
			}
		}
		if got < window {
			break
		}
		off += i64(got - 3)
	}
	return error('mp3: no MPEG Layer III frame found')
}

// find_free_format_bytes returns the size of the free format MP3 frame at `pos` without padding, or `0`.
fn (d &Decoder) find_free_format_bytes(pos i64) int {
	buf := &d.mp3_frame[0]
	got := d.read_at(pos, buf, c_max_mp3_frame_bytes)
	h := buf
	pad := hdr_padding(h)
	for k := 5; k + 4 <= got; k++ {
		if is_hdr_same_stream(h, buf + isize(k)) {
			return k - pad
		}
	}
	return 0
}

// parse_xing parses the Xing/Info and LAME tags of the MP3 frame in `mp3_frame` and returns `false` if there are none.
fn (d &Decoder) parse_xing(mp3_frame_len int, xing &XingTag) bool {
	h := &d.mp3_frame[0]
	p := h
	// LAME puts the tag right after the side info even if the MP3 frame has a CRC
	at := 4 + hdr_side_info_len(h)
	if !is_xing_tag_at(p, at, mp3_frame_len) {
		at += 2
		if !hdr_is_crc(h) || !is_xing_tag_at(p, at, mp3_frame_len) {
			return false
		}
	}
	flags := read_be32(p, at + 4)
	at += 8
	if (flags & 1) != 0 && at + 4 <= mp3_frame_len {
		xing.mp3_frame_count = read_be32(p, at)
		at += 4
	}
	if (flags & 2) != 0 {
		at += 4
	}
	if (flags & 4) != 0 {
		at += 100
	}
	if (flags & 8) != 0 {
		at += 4
	}
	if at + 24 <= mp3_frame_len && p[at] != 0 {
		xing.has_lame = true
		xing.delay = int(p[at + 21]) << 4 | int(p[at + 22]) >> 4
		xing.padding = (int(p[at + 22]) & 15) << 8 | int(p[at + 23])
	}
	return true
}

fn is_xing_tag_at(p &u8, at int, mp3_frame_len int) bool {
	if at + 8 > mp3_frame_len {
		return false
	}
	is_xing := p[at] == `X` && p[at + 1] == `i` && p[at + 2] == `n` && p[at + 3] == `g`
	is_info := p[at] == `I` && p[at + 1] == `n` && p[at + 2] == `f` && p[at + 3] == `o`
	return is_xing || is_info
}

struct XingTag {
	mp3_frame_count i64 = -1
	has_lame        bool
	delay           int
	padding         int
}

// new_decoder returns a `Decoder` of the MP3 stream of `r` that `a` allocates on the heap.
pub fn new_decoder(r &io.Reader, a mem.Allocator) !&Decoder {
	alloc := __pick_allocator(a, context.@allocator)
	d := &Decoder{
		r:                    r
		alloc:                alloc
		file_pos:             -1
		data_end:             (if r.has_size() { i64(r.size()) } else { i64(-1) })
		remaining_pcm_frames: -1
		offsets:              []i64{@allocator: alloc}
		@allocator:           alloc
	}
	d.skip_tags()
	first := d.find_first_mp3_frame() or {
		d.free()
		return err
	}
	h := &d.ref_header[0]
	d.mpeg1 = hdr_is_mpeg1(h)
	d.pcm_frames_per_mp3_frame = hdr_mp3_frame_samples(h)
	channels := if hdr_is_mono(h) { 1 } else { 2 }
	d.data_start = first
	xing := XingTag{}
	first_len := d.mp3_frame_len_at(first)
	d.read_at(first, &d.mp3_frame[0], first_len)
	if d.parse_xing(first_len, &xing) {
		d.data_start += i64(first_len)
	}
	// index all MP3 frame offsets
	if d.data_end >= 0 {
		pos := d.data_start
		for pos + 4 <= d.data_end {
			n := d.mp3_frame_len_at(pos)
			if n == 0 {
				pos++
				continue
			}
			d.offsets << pos
			pos += i64(n)
		}
		d.has_index = true
	}
	mp3_frame_count := if xing.mp3_frame_count >= 0 {
		xing.mp3_frame_count
	} else if d.has_index {
		i64(d.offsets.len)
	} else {
		i64(-1)
	}
	pcm_frames := i64(-1)
	if mp3_frame_count >= 0 {
		pcm_frames = mp3_frame_count * i64(d.pcm_frames_per_mp3_frame)
		if xing.has_lame {
			d.start_skip_pcm_frames = i64(xing.delay + c_decoder_delay)
			pcm_frames -= i64(xing.delay + xing.padding)
			if pcm_frames < 0 {
				pcm_frames = 0
			}
		}
	}
	rate := hdr_sample_rate(h)
	bitrate := hdr_bitrate_kbps(h) * 1000
	if pcm_frames > 0 && d.data_end > d.data_start {
		bitrate = int((d.data_end - d.data_start) * 8 * i64(rate) / (mp3_frame_count * i64(d.pcm_frames_per_mp3_frame)))
	}
	d.stream_info = Info{
		channels:    channels
		sample_rate: rate
		pcm_frames:  pcm_frames
		bits:        0
		bitrate:     bitrate
	}
	d.rewind()
	return d
}

fn (d &Decoder) rewind() {
	d.mp3_frame_pos = d.data_start
	d.mp3_frame_number = 0
	d.reset_state()
	d.skip_pcm_frames = d.start_skip_pcm_frames
	d.remaining_pcm_frames = d.stream_info.pcm_frames
	d.out_pos = 0
}

fn (d &Decoder) reset_state() {
	for i in 0..576 {
		d.mdct_overlap[i] = 0
	}
	for i in 0..960 {
		d.qmf_state[i] = 0
	}
	d.reserv = 0
	d.pcm_len = 0
	d.pcm_pos = 0
}

// info returns the stream format and length.
pub fn (d &Decoder) info() Info {
	return d.stream_info
}

// cursor returns the index of the next PCM frame `read_f32` returns.
pub fn (d &Decoder) cursor() i64 {
	return d.out_pos
}

// read_f32 reads up to `pcm_frames` decoded interleaved PCM frames into `dst` and returns the decoded PCM frame count,
// or `0` at end.
pub fn (d &Decoder) read_f32(dst &f32, pcm_frames int) int {
	channels := d.stream_info.channels
	done := 0
	for done < pcm_frames && d.remaining_pcm_frames != 0 {
		if d.pcm_pos >= d.pcm_len {
			if !d.decode_next() {
				break
			}
			continue
		}
		avail := d.pcm_len - d.pcm_pos
		if d.skip_pcm_frames > 0 {
			drop := if i64(avail) < d.skip_pcm_frames { avail } else { int(d.skip_pcm_frames) }
			d.pcm_pos += drop
			d.skip_pcm_frames -= i64(drop)
			continue
		}
		n := if avail < pcm_frames - done { avail } else { pcm_frames - done }
		if d.remaining_pcm_frames > 0 && i64(n) > d.remaining_pcm_frames {
			n = int(d.remaining_pcm_frames)
		}
		src_ch := d.pcm_ch
		for f in 0..n {
			src := (d.pcm_pos + f) * src_ch
			out := (done + f) * channels
			for c in 0..channels {
				dst[out + c] = d.pcm[src + if c < src_ch { c } else { 0 }]
			}
		}
		d.pcm_pos += n
		done += n
		d.out_pos += i64(n)
		if d.remaining_pcm_frames > 0 {
			d.remaining_pcm_frames -= i64(n)
		}
	}
	return done
}

// seek seeks the decoder to output PCM frame `pcm_frame`.
pub fn (d &Decoder) seek(pcm_frame i64) ! {
	info := d.stream_info
	if pcm_frame < 0 || (info.pcm_frames >= 0 && pcm_frame > info.pcm_frames) {
		return error('mp3: seek to PCM frame ${pcm_frame} out of range'@error)
	}
	if pcm_frame == 0 {
		d.rewind()
		return
	}
	if !d.has_index {
		return error('mp3: seek needs a stream of known size')
	}
	spf := i64(d.pcm_frames_per_mp3_frame)
	target := pcm_frame + d.start_skip_pcm_frames
	k := int(target / spf)
	// MP3 frames k - 2 and k - 1 are decoded for the overlap of the transforms,
	// and earlier MP3 frames fill the bit reservoir
	start := k - 2
	bytes := 0
	for start > 0 && bytes < c_seek_reservoir_bytes {
		start--
		bytes += int(d.offsets[start + 1] - d.offsets[start])
	}
	if start < 0 {
		start = 0
	}
	d.reset_state()
	d.mp3_frame_number = start
	d.out_pos = pcm_frame
	d.remaining_pcm_frames = if info.pcm_frames >= 0 { info.pcm_frames - pcm_frame } else { i64(-1) }
	if k >= d.offsets.len {
		d.mp3_frame_pos = if d.data_end >= 0 { d.data_end } else { d.data_start }
		d.skip_pcm_frames = 0
		d.remaining_pcm_frames = 0
		return
	}
	d.mp3_frame_pos = d.offsets[start]
	for d.mp3_frame_number < k {
		if !d.decode_next() {
			break
		}
	}
	d.pcm_len = 0
	d.pcm_pos = 0
	d.skip_pcm_frames = target - i64(k) * spf
}

// free frees the decoder.
pub fn (d &Decoder) free() {
	d.offsets.free()
	d.alloc.free(d)
}
