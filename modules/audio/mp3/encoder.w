// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math
$import io

c_encoder_delay :: 1104 // delay of the analysis filterbank, MDCT and block type lookahead in samples as LAME count
c_max_quant :: 8206 // largest quantized value of 15 plus 13 escape bits
c_pending_len :: 32768 // output bytes kept for the bit reservoir
c_max_regions :: 24 // MP3 frames kept for the bit reservoir
c_main_buf_len :: 4096 // bytes of main data of one MP3 frame or of the `Info` frame
c_info_tag_len :: 156 // `Info` tag with all fields and the LAME tag
c_slen1 :: [16]int{0, 0, 0, 0, 3, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4} // MPEG-1 bits of scalefactors of bands 0..10
c_slen2 :: [16]int{0, 1, 2, 3, 0, 1, 2, 3, 1, 2, 3, 1, 2, 3, 2, 3} // MPEG-1 bits of scalefactors of bands 11..20
c_code_tables :: [15]int{1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 16, 24} // distinct Huffman code tables
c_max_bands :: 39 // coding bands of a granule with 13 short bands of 3 windows
c_max_parts :: 128 // partitions of the psychoacoustic model of long blocks
c_attack_ratio :: f32(5.0) // energy rise of a segment over its 3 previous segments that makes an attack
c_attack_floor :: f32(1.0e-4) // subband energy of a segment of 192 samples below which there is no attack
c_short_mask :: f32(0.2) // allowed noise of short blocks of 7 dB below the spread energy
c_toc_len :: 256 // MP3 frame positions kept for the seek table

@[params]
pub struct EncoderConfig {
	channels    int = 2
	sample_rate int = 44100
	bitrate     int = 128 // constant bitrate in kbit/s, or the bitrate of the `Xing` frame with `vbr`
	quality     int = 5 // `0` for best and slowest to `9` for fastest
	vbr         bool // a bitrate per MP3 frame as `vbr_quality` needs it
	vbr_quality int = 4 // `0` for best and largest to `9` for smallest like `lame -V`
	allocator   mem.Allocator
}

struct BitWriter {
	buf &u8
	pos int
}

// put puts the low `n` bits of `value` with the most significant bit first.
fn (bw &BitWriter) put(value u32, n int) {
	left := n
	for left > 0 {
		free := 8 - (bw.pos & 7)
		take := if free < left { free } else { left }
		bits := (value >> (left - take)) & ((u32(1) << take) - 1)
		bw.buf[bw.pos >> 3] |= u8(bits << (free - take))
		bw.pos += take
		left -= take
	}
}

struct EncGranule {
	part2_3_length    int
	part2_length      int
	big_values        int
	count1            int // quadruples
	global_gain       int
	scalefac_compress int
	block_type        int // `0` long, `1` start, `2` short, `3` stop
	table_select      [3]int
	region0_count     int
	region1_count     int
	preflag           int
	scalefac_scale    int
	count1_table      int
	sf                [c_max_bands]int // by long band or by short band and window
}

// amp returns the amplification of coding band `j` by its scalefactor. The unit is a quarter step of the global gain.
fn (gi &EncGranule) amp(j int) int {
	s := gi.sf[j]
	if gi.preflag != 0 && j >= 11 && j < 21 {
		s += int(c_preamp[j - 11])
	}
	return s << (gi.scalefac_scale + 1)
}

// Encoder encodes MPEG Layer III audio to an `io.Writer`.
pub struct Encoder {
	w                        &io.Writer
	alloc                    mem.Allocator
	channels                 int
	sample_rate              int
	bitrate                  int
	quality                  int
	vbr                      bool
	vbr_scale                f32 // allowed noise of `vbr_quality` relative to the masking threshold
	tmn_max                  f32 // largest masking offset of tones in dB with a lower value for CBR noise shaping
	vbr_snr                  f32 // allowed noise of a band of VBR at most this times its energy
	mpeg1                    bool
	version_bits             int
	sr_index                 int
	bitrate_index            int
	granules                 int
	pcm_frames_per_mp3_frame int
	side_info_len            int
	max_reservoir            int
	sfb                      [23]int // long block band boundaries
	sfb_short                [14]int // short block band boundaries of one window
	cb_short                 [40]int // short block coding band boundaries with 3 windows per band
	ath                      [22]f32 // allowed noise energy per band
	ath_short                [13]f32
	pow43                    [c_max_quant + 1]f32
	analysis_matrix          [2048]f32
	mdct_cos                 [648]f32
	short_cos                [72]f32
	win                      [108]f32 // windows of block types 0, 1 and 3
	// psychoacoustic model
	nparts                   int
	part_start               [c_max_parts + 1]int
	part_z                   [c_max_parts]f32 // bark of the center
	part_w                   [c_max_parts]f32 // width in bark up to 1
	spread                   [c_max_parts * c_max_parts]f32 // [masker][maskee]
	spread_from              [c_max_parts]int // first and after last masker of a maskee
	spread_to                [c_max_parts]int
	line_band                [576]u8
	short_z                  [13]f32
	short_w                  [13]f32
	spread_short             [169]f32
	cum_e                    [577]f64
	cum_l                    [577]f64
	part_e                   [c_max_parts]f32
	allowed                  [4 * c_max_bands]f32 // [granule][channel][band]
	pe                       [4]f32 // perceptual entropy of [granule][channel]
	pe_avg                   [2]f32
	// input
	input                    [2304]f32 // planar
	input_len                int
	samples                  i64
	mp3_frames               int
	pad_acc                  int
	// filterbank state
	fifo                     [1024]f32
	fifo_off                 [2]int
	sb                       [3456]f32 // subband samples of 3 granules by [slot][channel][576]
	sb_ring                  int // slot of the oldest granule
	seg_energy               [6]f32 // energies of the last 3 segments of each channel
	attack_prev              int // attack segments of the granules of the slots
	attack_cur               int
	attack_next              int
	prev_type                int
	gr_type                  [2]int
	short_tmp                [576]f32
	// granule data
	xr                       [2304]f32 // [granule][channel][576]
	xr34                     [576]f32
	ix                       [2304]int
	try_ix                   [576]int
	gi                       [4]EncGranule
	band_bits                [15 * c_max_bands]int // [15 code tables][bands]
	band_max                 [c_max_bands]int
	band_esc                 [c_max_bands]int
	ms                       bool
	// output
	main_buf                 [c_main_buf_len]u8
	pending                  [c_pending_len]u8
	pending_len              int
	region_mp3_frame         [c_max_regions]int // pending offset of the MP3 frame header
	region_pending           [c_max_regions]int // pending offset of the main data slot
	region_slot              [c_max_regions]i64 // slot stream position of the main data slot
	region_len               [c_max_regions]int
	regions                  int
	slot_end                 i64
	data_end                 i64
	info_pos                 i64
	info_len                 int
	bytes_written            i64
	stream_pos               i64 // stream position of the next MP3 frame
	toc_pos                  [c_toc_len]i64 // stream positions at intervals of `toc_step` MP3 frames
	toc_n                    int
	toc_step                 int
	finished                 bool
}

// new_encoder returns a heap allocated `Encoder` that writes to `w`.
pub fn new_encoder(w &io.Writer, cfg EncoderConfig) !&Encoder {
	alloc := __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.channels != 1 && cfg.channels != 2 {
		return error('mp3: ${cfg.channels} channels, only 1 or 2 are encoded'@error)
	}
	rates := [9]int{44100, 48000, 32000, 22050, 24000, 16000, 11025, 12000, 8000}
	rate_at := -1
	for i, r in rates {
		if r == cfg.sample_rate {
			rate_at = i
		}
	}
	if rate_at < 0 {
		return error('mp3: unsupported sample rate ${cfg.sample_rate}'@error)
	}
	mpeg1 := rate_at < 3
	row := if mpeg1 { 3 * 15 } else { 0 }
	bitrate_index := -1
	for i in 1..15 {
		if 2 * int(c_half_rate[row + i]) == cfg.bitrate {
			bitrate_index = i
		}
	}
	if bitrate_index < 0 {
		return error('mp3: unsupported bitrate ${cfg.bitrate} kbit/s at ${cfg.sample_rate} Hz'@error)
	}
	vq := if cfg.vbr_quality < 0 { 0 } else if cfg.vbr_quality > 9 { 9 } else { cfg.vbr_quality }
	e := &Encoder{
		w:             w
		alloc:         alloc
		channels:      cfg.channels
		sample_rate:   cfg.sample_rate
		bitrate:       cfg.bitrate
		quality:       if cfg.quality < 0 { 0 } else if cfg.quality > 9 { 9 } else { cfg.quality }
		vbr:           cfg.vbr
		vbr_scale:     if cfg.vbr { math.powf(10, f32(vq - 4) * f32(0.25) - f32(0.9)) } else { f32(1) }
		tmn_max:       if cfg.vbr { f32(30) } else { f32(24) }
		vbr_snr:       if cfg.vbr { math.powf(10, -f32(36 - 3 * vq) / 10) } else { f32(0) }
		mpeg1:         mpeg1
		version_bits:  if mpeg1 { 3 } else if rate_at < 6 { 2 } else { 0 }
		sr_index:      rate_at % 3
		bitrate_index: bitrate_index
		toc_step:      1
		@allocator:    alloc
	}
	e.granules = if mpeg1 { 2 } else { 1 }
	e.pcm_frames_per_mp3_frame = 576 * e.granules
	e.side_info_len = if mpeg1 {
		if e.channels == 1 {
			17
		} else {
			32
		}
	} else {
		if e.channels == 1 {
			9
		} else {
			17
		}
	}
	e.max_reservoir = if mpeg1 { 511 } else { 255 }
	e.init_tables(rate_at)
	e.init_psy()
	e.write_info_mp3_frame() or {
		alloc.free(e)
		return err
	}
	return e
}

// ath_db returns the absolute threshold of hearing at `khz` in dB SPL.
fn ath_db(khz f64) f64 {
	return 3.64 * math.pow(khz, -0.8) - 6.5 * math.exp(-0.6 * (khz - 3.3) * (khz - 3.3)) + 0.001 * math.pow(khz, 4.0)
}

// bark returns the critical band rate of `hz`.
fn bark(hz f64) f64 {
	r := hz / 7500.0
	return 13.0 * math.atan(0.00076 * hz) + 3.5 * math.atan(r * r)
}

// spreading returns the energy that a masker spreads `dz` bark above it.
// The spreading function is from ISO 11172-3 model 2.
fn spreading(dz f64) f32 {
	x := dz + 0.474
	db := 15.811389 + 7.5 * x - 17.5 * math.sqrt(1.0 + x * x)
	if db < -60.0 {
		return 0
	}
	return f32(math.pow(10.0, db / 10.0))
}

fn (e &Encoder) init_tables(rate_at int) {
	// band boundaries of the scalefactor band table of this rate as in `hdr_rate_table`
	table := if rate_at < 3 { 5 + rate_at } else if rate_at < 6 { rate_at - 1 } else if rate_at == 8 { 1 } else { 0 }
	at := 0
	for b in 0..22 {
		e.sfb[b] = at
		at += int(c_scf_long[table * 23 + b])
	}
	e.sfb[22] = 576
	at = 0
	for b in 0..13 {
		e.sfb_short[b] = at
		width := int(c_scf_short[table * 40 + b * 3])
		for w in 0..3 {
			e.cb_short[b * 3 + w] = 3 * at + w * width
		}
		at += width
	}
	e.sfb_short[13] = at
	e.cb_short[39] = 576
	for i in 0..c_max_quant + 1 {
		e.pow43[i] = math.powf(f32(i), f32(4.0 / 3.0))
	}
	for i in 0..32 {
		for k in 0..64 {
			e.analysis_matrix[i * 64 + k] = f32(math.cos(f64((2 * i + 1) * (16 - k)) * math.pi / 64.0))
		}
	}
	for m in 0..18 {
		for k in 0..36 {
			e.mdct_cos[m * 36 + k] = f32(1.0 / 9.0 * math.cos(math.pi / 72.0 * f64((2 * k + 19) * (2 * m + 1))))
		}
	}
	for m in 0..6 {
		for k in 0..12 {
			e.short_cos[m * 12 + k] = f32(1.0 / 3.0 * math.sin(math.pi / 12.0 * (f64(k) + 0.5)) * math.cos(math.pi / 24.0 * f64((2 * k + 7) * (2 * m + 1))))
		}
	}
	for k in 0..36 {
		long := math.sin(math.pi / 36.0 * (f64(k) + 0.5))
		e.win[k] = f32(long)
		e.win[36 + k] = f32(if k < 18 {
			long
		} else if k < 24 {
			1.0
		} else if k < 30 {
			math.sin(math.pi / 12.0 * (f64(k - 18) + 0.5))
		} else {
			0.0
		})
		e.win[72 + k] = f32(if k < 6 {
			0.0
		} else if k < 12 {
			math.sin(math.pi / 12.0 * (f64(k - 6) + 0.5))
		} else if k < 18 {
			1.0
		} else {
			long
		})
	}
	// absolute threshold of hearing if a full scale sine is 96 dB
	for b in 0..22 {
		lowest := 1.0e30
		for i in e.sfb[b]..e.sfb[b + 1] {
			khz := (f64(i) + 0.5) * f64(e.sample_rate) / 1152.0 / 1000.0
			if khz >= 0.02 {
				lowest = math.min(lowest, ath_db(khz))
			}
		}
		lowest = math.min(lowest, 90.0)
		e.ath[b] = f32(c_full_scale_energy * math.pow(10.0, (lowest - 96.0) / 10.0) * f64(e.sfb[b + 1] - e.sfb[b]))
	}
	for b in 0..13 {
		lowest := 1.0e30
		for i in e.sfb_short[b]..e.sfb_short[b + 1] {
			khz := (f64(i) + 0.5) * f64(e.sample_rate) / 384.0 / 1000.0
			if khz >= 0.02 {
				lowest = math.min(lowest, ath_db(khz))
			}
		}
		lowest = math.min(lowest, 90.0)
		e.ath_short[b] = f32(c_full_scale_energy / 3.0 * math.pow(10.0, (lowest - 96.0) / 10.0) * f64(e.sfb_short[b + 1] - e.sfb_short[b]))
	}
}

c_full_scale_energy :: 1.25 // largest MDCT line energy of a full scale sine

// init_psy initializes partitions of about a third of a bark and the spreading between them.
fn (e &Encoder) init_psy() {
	line_hz := f64(e.sample_rate) / 1152.0
	n := 0
	start := 0
	for start < 576 && n < c_max_parts {
		end := start + 1
		z0 := bark(f64(start) * line_hz)
		for end < 576 && bark(f64(end + 1) * line_hz) - z0 <= 0.34 {
			end++
		}
		if n == c_max_parts - 1 {
			end = 576
		}
		e.part_start[n] = start
		e.part_z[n] = f32(bark(f64(start + end) * 0.5 * line_hz))
		e.part_w[n] = f32(math.min(bark(f64(end) * line_hz) - z0, 1.0))
		n++
		start = end
	}
	e.part_start[n] = 576
	e.nparts = n
	for p in 0..n {
		e.spread_from[p] = n
		for q in 0..n {
			v := spreading(f64(e.part_z[p] - e.part_z[q]))
			e.spread[q * c_max_parts + p] = v
			if v > 0 {
				e.spread_from[p] = math.min(e.spread_from[p], q)
				e.spread_to[p] = q + 1
			}
		}
	}
	for b in 0..22 {
		for i in e.sfb[b]..e.sfb[b + 1] {
			e.line_band[i] = u8(b)
		}
	}
	short_hz := f64(e.sample_rate) / 384.0
	for b in 0..13 {
		lo := bark(f64(e.sfb_short[b]) * short_hz)
		hi := bark(f64(e.sfb_short[b + 1]) * short_hz)
		e.short_z[b] = f32((lo + hi) * 0.5)
		e.short_w[b] = f32(math.min(hi - lo, 1.0))
	}
	for q in 0..13 {
		for p in 0..13 {
			e.spread_short[q * 13 + p] = spreading(f64(e.short_z[p] - e.short_z[q]))
		}
	}
}

// mp3_frame_bytes returns the size of the MP3 frame of `bitrate_index` with `padding`.
fn (e &Encoder) mp3_frame_bytes(bitrate_index int, padding int) int {
	row := if e.mpeg1 { 3 * 15 } else { 0 }
	kbps := 2 * int(c_half_rate[row + bitrate_index])
	return e.pcm_frames_per_mp3_frame * kbps * 125 / e.sample_rate + padding
}

fn (e &Encoder) write_header(bw &BitWriter, bitrate_index int, padding int) {
	mode := if e.channels == 1 { 3 } else { 1 }
	mode_ext := if e.ms { 2 } else { 0 }
	bw.put(0x7FF, 11)
	bw.put(u32(e.version_bits), 2)
	bw.put(1, 2) // layer III
	bw.put(1, 1) // no CRC
	bw.put(u32(bitrate_index), 4)
	bw.put(u32(e.sr_index), 2)
	bw.put(u32(padding), 1)
	bw.put(0, 1)
	bw.put(u32(mode), 2)
	bw.put(u32(mode_ext), 2)
	bw.put(0, 1) // copyright
	bw.put(1, 1) // original
	bw.put(0, 2) // emphasis
}

// info_index returns a bitrate index of the `Info` frame that is large enough for the tag.
fn (e &Encoder) info_index() int {
	index := e.bitrate_index
	for index < 14 && e.mp3_frame_bytes(index, 0) < 4 + e.side_info_len + c_info_tag_len {
		index++
	}
	return index
}

// write_info_mp3_frame writes an `Info` MP3 frame that `finish` fills in.
fn (e &Encoder) write_info_mp3_frame() ! {
	index := e.info_index()
	e.info_len = e.mp3_frame_bytes(index, 0)
	e.info_pos = i64(e.w.tell())
	e.fill_info_mp3_frame(index, 0, 0)
	e.w.write(&e.main_buf[0], e.info_len)!
	e.bytes_written = i64(e.info_len)
	e.stream_pos = i64(e.info_len)
}

// toc_entry returns the seek table entry of `percent` of `mp3_frames` MP3 frames.
fn (e &Encoder) toc_entry(percent int, mp3_frames int) u8 {
	if mp3_frames == 0 || e.toc_n == 0 || e.bytes_written == 0 {
		return u8(percent * 256 / 100)
	}
	k := int(i64(percent) * i64(mp3_frames) / 100 / i64(e.toc_step))
	if k >= e.toc_n {
		k = e.toc_n - 1
	}
	v := e.toc_pos[k] * 256 / e.bytes_written
	return u8(if v > 255 { i64(255) } else { v })
}

// fill_info_mp3_frame fills `main_buf` with the `Info` MP3 frame of `mp3_frames` MP3 frames and `padding` samples.
fn (e &Encoder) fill_info_mp3_frame(bitrate_index int, mp3_frames int, padding int) {
	for i in 0..e.info_len {
		e.main_buf[i] = 0
	}
	ms := e.ms
	e.ms = false
	bw := BitWriter{
		buf: &e.main_buf[0]
	}
	e.write_header(&bw, bitrate_index, 0)
	e.ms = ms
	p := &e.main_buf[0]
	at := 4 + e.side_info_len
	tag := if e.vbr { 'Xing' } else { 'Info' }
	for i in 0..4 {
		p[at + i] = tag.at(i)
	}
	put_be32(p, at + 4, 15)
	put_be32(p, at + 8, u32(mp3_frames))
	put_be32(p, at + 12, u32(e.bytes_written))
	for i in 0..100 {
		p[at + 16 + i] = e.toc_entry(i, mp3_frames)
	}
	put_be32(p, at + 116, 0)
	lame := at + 120
	version := 'Wmp3'
	for i in 0..4 {
		p[lame + i] = version.at(i)
	}
	delay := c_encoder_delay
	p[lame + 9] = if e.vbr { u8(0x04) } else { u8(0x01) } // tag revision 0 with VBR or CBR
	p[lame + 21] = u8(delay >> 4)
	p[lame + 22] = u8((delay & 15) << 4 | (padding >> 8) & 15)
	p[lame + 23] = u8(padding & 0xFF)
	put_be32(p, lame + 28, u32(e.bytes_written))
	crc := crc16(p, lame + 34)
	p[lame + 34] = u8(crc >> 8)
	p[lame + 35] = u8(crc & 0xFF)
}

fn put_be32(p &u8, at int, v u32) {
	p[at] = u8(v >> 24)
	p[at + 1] = u8((v >> 16) & 0xFF)
	p[at + 2] = u8((v >> 8) & 0xFF)
	p[at + 3] = u8(v & 0xFF)
}

// crc16 returns the CRC-16 of the LAME tag of the `n` bytes at `p`.
fn crc16(p &u8, n int) u32 {
	crc := u32(0)
	for i in 0..n {
		crc ^= u32(p[i])
		for _ in 0..8 {
			crc = if (crc & 1) != 0 { (crc >> 1) ^ 0xA001 } else { crc >> 1 }
		}
	}
	return crc
}

// write_f32 writes and encodes `pcm_frames` interleaved PCM frames at `src`.
pub fn (e &Encoder) write_f32(src &f32, pcm_frames int) ! {
	if e.finished {
		return error('mp3: write after finish')
	}
	done := 0
	for done < pcm_frames {
		n := e.pcm_frames_per_mp3_frame - e.input_len
		if n > pcm_frames - done {
			n = pcm_frames - done
		}
		for f in 0..n {
			for c in 0..e.channels {
				e.input[c * 1152 + e.input_len + f] = src[(done + f) * e.channels + c]
			}
		}
		e.input_len += n
		done += n
		e.samples += i64(n)
		if e.input_len == e.pcm_frames_per_mp3_frame {
			e.encode_mp3_frame()!
			e.input_len = 0
		}
	}
}

// finish finishes the stream. It encodes the buffered samples and writes the `Info` frame.
pub fn (e &Encoder) finish() ! {
	if e.finished {
		return
	}
	spf := i64(e.pcm_frames_per_mp3_frame)
	total := (e.samples + i64(c_encoder_delay + c_decoder_delay) + spf - 1) / spf
	for i64(e.mp3_frames) < total {
		for c in 0..e.channels {
			for i in e.input_len..e.pcm_frames_per_mp3_frame {
				e.input[c * 1152 + i] = 0
			}
		}
		e.encode_mp3_frame()!
		e.input_len = 0
	}
	e.flush_pending(e.pending_len)!
	e.finished = true
	padding := int(total * spf - e.samples) - c_encoder_delay
	end := i64(e.w.tell())
	e.fill_info_mp3_frame(e.info_index(), e.mp3_frames, padding)
	e.w.seek(u64(e.info_pos))!
	e.w.write(&e.main_buf[0], e.info_len)!
	e.w.seek(u64(end))!
}

// free frees the encoder.
pub fn (e &Encoder) free() {
	e.alloc.free(e)
}

fn (e &Encoder) flush_pending(n int) ! {
	e.w.write(&e.pending[0], n)!
	e.bytes_written += i64(n)
	for i in n..e.pending_len {
		e.pending[i - n] = e.pending[i]
	}
	e.pending_len -= n
	for r in 0..e.regions {
		e.region_mp3_frame[r] -= n
		e.region_pending[r] -= n
	}
}

// analyze analyzes 18 x 32 samples of channel `ch` at `input` offset `at` into `sb` at `dst`.
// It uses the polyphase filterbank.
fn (e &Encoder) analyze(ch int, at int, dst int) {
	y := [64]f32{}
	base := ch * 512
	for t in 0..18 {
		off := e.fifo_off[ch]
		for i in 0..32 {
			e.fifo[base + ((off + 31 - i) & 511)] = e.input[ch * 1152 + at + t * 32 + i]
		}
		for i in 0..64 {
			s := f32(0)
			for k in 0..8 {
				s += e.fifo[base + ((off + i + 64 * k) & 511)] * c_enwindow[i + 64 * k]
			}
			y[i] = s
		}
		e.fifo_off[ch] = (off + 480) & 511
		for band in 0..32 {
			s := f32(0)
			row := band * 64
			for k in 0..64 {
				s += e.analysis_matrix[row + k] * y[k]
			}
			// compensate the frequency inversion of the synthesis
			if (band & 1) != 0 && (t & 1) != 0 {
				s = -s
			}
			e.sb[dst + t * 32 + band] = s
		}
	}
}

// detect_attack returns bits `1`, `2` and `4` for the segments of 6 subband samples.
// Segments are in the granule at `sb` offset `src` of channel `ch`.
fn (e &Encoder) detect_attack(ch int, src int) int {
	mask := 0
	h := &e.seg_energy[ch * 3]
	for k in 0..3 {
		s := f32(0)
		for t in k * 6..k * 6 + 6 {
			for band in 1..32 {
				v := e.sb[src + t * 32 + band]
				s += v * v
			}
		}
		top := if h[0] > h[1] { h[0] } else { h[1] }
		if h[2] > top {
			top = h[2]
		}
		if s > c_attack_ratio * top && s > c_attack_floor {
			mask |= 1 << k
		}
		h[0] = h[1]
		h[1] = h[2]
		h[2] = s
	}
	return mask
}

// block_type returns the block type of the granule between the attacks of `attack_prev` and `attack_next`.
fn (e &Encoder) block_type() int {
	short_cur := e.attack_cur != 0 || (e.attack_prev & 6) != 0
	short_next := e.attack_next != 0 || (e.attack_cur & 6) != 0
	if short_cur {
		return 2
	}
	if e.prev_type == 2 {
		return if short_next { 2 } else { 3 }
	}
	return if short_next { 1 } else { 0 }
}

// mdct transforms the subband samples at `sb` offsets `prev` and `cur` with the window of `block_type` into `xr`
// at `xr_at`. Short blocks are in coding order by band, window and frequency.
fn (e &Encoder) mdct(prev int, cur int, block_type int, xr_at int) {
	input := [36]f32{}
	row := if block_type == 1 { 36 } else if block_type == 3 { 72 } else { 0 }
	for band in 0..32 {
		for k in 0..18 {
			input[k] = e.sb[prev + k * 32 + band]
			input[k + 18] = e.sb[cur + k * 32 + band]
		}
		if block_type == 2 {
			for w in 0..3 {
				for m in 0..6 {
					s := f32(0)
					for k in 0..12 {
						s += input[6 + 6 * w + k] * e.short_cos[m * 12 + k]
					}
					e.short_tmp[w * 192 + band * 6 + m] = s
				}
			}
			continue
		}
		for k in 0..36 {
			input[k] *= e.win[row + k]
		}
		for m in 0..18 {
			s := f32(0)
			for k in 0..36 {
				s += input[k] * e.mdct_cos[m * 36 + k]
			}
			e.xr[xr_at + band * 18 + m] = s
		}
		if band > 0 {
			// inverse of the alias reduction of the decoder
			at := xr_at + band * 18
			for i in 0..8 {
				u := e.xr[at + i]
				d := e.xr[at - 1 - i]
				e.xr[at + i] = u * c_aa[i] + d * c_aa[8 + i]
				e.xr[at - 1 - i] = d * c_aa[i] - u * c_aa[8 + i]
			}
		}
	}
	if block_type == 2 {
		at := xr_at
		for b in 0..13 {
			from := e.sfb_short[b]
			n := e.sfb_short[b + 1] - from
			for w in 0..3 {
				for i in 0..n {
					e.xr[at] = e.short_tmp[w * 192 + from + i]
					at++
				}
			}
		}
	}
}

// psy_long puts the allowed noise of the long bands of `xr` at `xr_at` in `allowed` and returns the perceptual entropy.
fn (e &Encoder) psy_long(xr_at int, allowed &f32) f32 {
	// the energy of partitions of a third of a bark spreads to the neighbours and is lowered by 5.5 dB for noise and
	// up to 24 dB for tones. The spectral flatness around a partition gives its tonality.
	peak := f64(0)
	for i in 0..576 {
		x := f64(e.xr[xr_at + i])
		e.cum_e[i + 1] = e.cum_e[i] + x * x
		peak = math.max(peak, x * x)
	}
	floor := peak * 1.0e-10 + 1.0e-30
	for i in 0..576 {
		x := f64(e.xr[xr_at + i])
		e.cum_l[i + 1] = e.cum_l[i] + math.log(x * x + floor)
	}
	n := e.nparts
	for p in 0..n {
		e.part_e[p] = f32(e.cum_e[e.part_start[p + 1]] - e.cum_e[e.part_start[p]])
	}
	thr := [22]f32{}
	tonal := [22]bool{}
	for p in 0..n {
		s := f32(0)
		for q in e.spread_from[p]..e.spread_to[p] {
			s += e.part_e[q] * e.spread[q * c_max_parts + p]
		}
		from := e.part_start[p]
		to := e.part_start[p + 1]
		c := (from + to) / 2
		a := if c >= 7 { c - 7 } else { 0 }
		b := if c + 8 <= 576 { c + 8 } else { 576 }
		am := (e.cum_e[b] - e.cum_e[a]) / f64(b - a) + floor
		lgm := (e.cum_l[b] - e.cum_l[a]) / f64(b - a)
		sfm_db := f32(4.3429448 * (lgm - math.log(am))) // 10 / ln(10)
		tonality := (sfm_db + 6) / -24
		tonality = if tonality < 0 { f32(0) } else if tonality > 1 { f32(1) } else { tonality }
		tmn := f32(14.5) + e.part_z[p]
		if tmn > e.tmn_max {
			tmn = e.tmn_max
		}
		offset := tonality * tmn + (1 - tonality) * f32(9.0)
		line_thr := s * e.part_w[p] * math.powf(10, -offset / 10) / f32(to - from)
		for i in from..to {
			thr[e.line_band[i]] += line_thr
			if tonality > f32(0.5) {
				tonal[e.line_band[i]] = true
			}
		}
	}
	pe := f32(0)
	for b in 0..22 {
		a := if thr[b] > e.ath[b] { thr[b] } else { e.ath[b] }
		en := f32(e.cum_e[e.sfb[b + 1]] - e.cum_e[e.sfb[b]])
		allowed[b] = e.vbr_allowed(a, if tonal[b] { en } else { f32(0) })
		if en > a {
			pe += f32(e.sfb[b + 1] - e.sfb[b]) * math.log10f(en / a)
		}
	}
	return pe
}

// psy_short puts the allowed noise of the short bands of the 3 windows of `xr` at `xr_at` in `allowed` and returns
// the perceptual entropy.
fn (e &Encoder) psy_short(xr_at int, allowed &f32) f32 {
	pe := f32(0)
	en := [13]f32{}
	for w in 0..3 {
		for b in 0..13 {
			j := b * 3 + w
			s := f32(0)
			for i in e.cb_short[j]..e.cb_short[j + 1] {
				s += e.xr[xr_at + i] * e.xr[xr_at + i]
			}
			en[b] = s
		}
		for b in 0..13 {
			s := f32(0)
			for q in 0..13 {
				s += en[q] * e.spread_short[q * 13 + b]
			}
			a := s * e.short_w[b] * c_short_mask
			if a < e.ath_short[b] {
				a = e.ath_short[b]
			}
			allowed[b * 3 + w] = e.vbr_allowed(a, 0)
			if en[b] > a {
				pe += f32(e.sfb_short[b + 1] - e.sfb_short[b]) * math.log10f(en[b] / a)
			}
		}
	}
	return pe
}

// vbr_allowed returns the allowed noise `a` of a band scaled for `vbr_quality`. The noise of a tonal band of energy
// `en` stays at least `vbr_snr` below its energy, but not far below `a`.
fn (e &Encoder) vbr_allowed(a f32, en f32) f32 {
	if e.vbr_snr == 0 {
		return a
	}
	scaled := a * e.vbr_scale
	if scaled > en * e.vbr_snr && en * e.vbr_snr > a * f32(0.001) {
		return en * e.vbr_snr
	}
	return scaled
}

fn (e &Encoder) encode_mp3_frame() ! {
	for gr in 0..e.granules {
		// the granule is analyzed a granule ahead of its MDCT, to find the block type
		next := ((e.sb_ring + 2) % 3) * 1152
		mask := 0
		for ch in 0..e.channels {
			e.analyze(ch, gr * 576, next + ch * 576)
			mask |= e.detect_attack(ch, next + ch * 576)
		}
		e.attack_next = mask
		bt := e.block_type()
		prev := e.sb_ring * 1152
		cur := ((e.sb_ring + 1) % 3) * 1152
		for ch in 0..e.channels {
			e.mdct(prev + ch * 576, cur + ch * 576, bt, (gr * 2 + ch) * 576)
		}
		e.gr_type[gr] = bt
		e.prev_type = bt
		e.sb_ring = (e.sb_ring + 1) % 3
		e.attack_prev = e.attack_cur
		e.attack_cur = e.attack_next
	}
	e.ms = false
	if e.channels == 2 {
		side := f64(0)
		mid := f64(0)
		for gr in 0..e.granules {
			for i in 0..576 {
				l := f64(e.xr[gr * 1152 + i])
				r := f64(e.xr[gr * 1152 + 576 + i])
				mid += (l + r) * (l + r)
				side += (l - r) * (l - r)
			}
		}
		e.ms = side < 0.3 * mid
		if e.ms {
			for gr in 0..e.granules {
				for i in 0..576 {
					l := e.xr[gr * 1152 + i]
					r := e.xr[gr * 1152 + 576 + i]
					e.xr[gr * 1152 + i] = (l + r) * f32(0.70710678)
					e.xr[gr * 1152 + 576 + i] = (l - r) * f32(0.70710678)
				}
			}
		}
	}
	for gr in 0..e.granules {
		for ch in 0..e.channels {
			at := gr * 2 + ch
			e.pe[at] = if e.gr_type[gr] == 2 {
				e.psy_short(at * 576, &e.allowed[at * c_max_bands])
			} else {
				e.psy_long(at * 576, &e.allowed[at * c_max_bands])
			}
		}
	}
	free := e.slot_end - e.data_end
	reservoir := if free < i64(e.max_reservoir) { int(free) } else { e.max_reservoir }
	for i in 0..c_main_buf_len {
		e.main_buf[i] = 0
	}
	padding := 0
	bitrate_index := e.bitrate_index
	if e.vbr {
		max_slot := e.mp3_frame_bytes(14, 0) - 4 - e.side_info_len
		cap_total := (reservoir + max_slot) * 8
		count := e.granules * e.channels
		used := 0
		k := 0
		for gr in 0..e.granules {
			for ch in 0..e.channels {
				cap := (cap_total - used) / (count - k)
				used += e.quantize_vbr(gr, ch, if cap > 4095 { 4095 } else { cap })
				k++
			}
		}
		bitrate_index = 14
		for i in 1..15 {
			if (reservoir + e.mp3_frame_bytes(i, 0) - 4 - e.side_info_len) * 8 >= used {
				bitrate_index = i
				break
			}
		}
	} else {
		e.pad_acc += (e.pcm_frames_per_mp3_frame * e.bitrate * 125) % e.sample_rate
		if e.pad_acc >= e.sample_rate {
			e.pad_acc -= e.sample_rate
			padding = 1
		}
		e.allocate_cbr(e.mp3_frame_bytes(bitrate_index, padding) - 4 - e.side_info_len, reservoir)
	}
	mp3_frame_len := e.mp3_frame_bytes(bitrate_index, padding)
	slot_len := mp3_frame_len - 4 - e.side_info_len
	bw := BitWriter{
		buf: &e.main_buf[0]
	}
	for gr in 0..e.granules {
		for ch in 0..e.channels {
			e.write_granule(&bw, gr, ch)
		}
	}
	main_len := (bw.pos + 7) / 8
	// header and side info
	head := [40]u8{}
	hw := BitWriter{
		buf: &head[0]
	}
	e.write_header(&hw, bitrate_index, padding)
	e.write_side_info(&hw, reservoir)
	e.save_toc_position()
	e.place_mp3_frame(&head[0], 4 + e.side_info_len, slot_len, main_len, reservoir)!
	e.stream_pos += i64(mp3_frame_len)
	e.mp3_frames++
}

// allocate_cbr quantizes the granules of an MP3 frame of `slot_len` main data bytes and `reservoir` bytes of the bit
// reservoir.
fn (e &Encoder) allocate_cbr(slot_len int, reservoir int) {
	// a tenth of the bits stays in the reservoir until it is nearly full. Granules of short blocks and of a high
	// perceptual entropy get these bits.
	total_bits := (reservoir + slot_len) * 8
	mean_bits := slot_len * 8 / e.granules
	res_max := e.max_reservoir * 8
	used := 0
	for gr in 0..e.granules {
		left_after := (e.granules - 1 - gr) * mean_bits
		res_now := total_bits - used - left_after - mean_bits
		target := mean_bits
		add := 0
		if res_now > res_max * 9 / 10 {
			add = res_now - res_max * 9 / 10
			target += add
		} else {
			target -= mean_bits / 20
		}
		extra := (if res_now < res_max * 6 / 10 { res_now } else { res_max * 6 / 10 }) - add
		if extra < 0 {
			extra = 0
		}
		share := target / e.channels
		adds := [2]int{}
		sum := 0
		for ch in 0..e.channels {
			at := gr * 2 + ch
			if e.gr_type[gr] == 2 {
				adds[ch] = share
			} else if e.pe_avg[ch] > 0 && e.pe[at] > e.pe_avg[ch] {
				r := e.pe[at] / e.pe_avg[ch] - 1
				adds[ch] = int(f32(share) * (if r > f32(1.5) { f32(1.5) } else { r }))
			}
			sum += adds[ch]
		}
		carry := 0
		for ch in 0..e.channels {
			a := if sum > extra { int(i64(adds[ch]) * i64(extra) / i64(sum)) } else { adds[ch] }
			bits := share + a + carry
			room := total_bits - used - left_after
			if bits > room {
				bits = room
			}
			if bits > 4095 {
				bits = 4095
			}
			if bits < 0 {
				bits = 0
			}
			got := e.quantize(gr, ch, bits)
			carry = share + a + carry - got
			if carry < 0 {
				carry = 0
			}
			used += got
		}
		if e.gr_type[gr] != 2 {
			for ch in 0..e.channels {
				pe := e.pe[gr * 2 + ch]
				e.pe_avg[ch] = if e.pe_avg[ch] == 0 { pe } else { e.pe_avg[ch] * f32(0.9) + pe * f32(0.1) }
			}
		}
	}
}

// save_toc_position saves the stream position of the MP3 frame for the seek table.
// It only saves positions of MP3 frames whose count is a multiple of `toc_step`.
fn (e &Encoder) save_toc_position() {
	if e.mp3_frames % e.toc_step != 0 {
		return
	}
	if e.toc_n == c_toc_len {
		for i in 0..c_toc_len / 2 {
			e.toc_pos[i] = e.toc_pos[2 * i]
		}
		e.toc_n = c_toc_len / 2
		e.toc_step *= 2
		if e.mp3_frames % e.toc_step != 0 {
			return
		}
	}
	e.toc_pos[e.toc_n] = e.stream_pos
	e.toc_n++
}

fn (e &Encoder) write_side_info(bw &BitWriter, main_data_begin int) {
	if e.mpeg1 {
		bw.put(u32(main_data_begin), 9)
		bw.put(0, if e.channels == 1 { 5 } else { 3 })
		bw.put(0, 4 * e.channels) // no scfsi
	} else {
		bw.put(u32(main_data_begin), 8)
		bw.put(0, e.channels)
	}
	for gr in 0..e.granules {
		for ch in 0..e.channels {
			gi := &e.gi[gr * 2 + ch]
			bw.put(u32(gi.part2_3_length), 12)
			bw.put(u32(gi.big_values), 9)
			bw.put(u32(gi.global_gain), 8)
			bw.put(u32(gi.scalefac_compress), if e.mpeg1 { 4 } else { 9 })
			if gi.block_type != 0 {
				bw.put(1, 1) // window switching
				bw.put(u32(gi.block_type), 2)
				bw.put(0, 1) // not mixed
				for r in 0..2 {
					bw.put(u32(gi.table_select[r]), 5)
				}
				bw.put(0, 9) // no subblock gain
			} else {
				bw.put(0, 1)
				for r in 0..3 {
					bw.put(u32(gi.table_select[r]), 5)
				}
				bw.put(u32(gi.region0_count), 4)
				bw.put(u32(gi.region1_count), 3)
			}
			if e.mpeg1 {
				bw.put(u32(gi.preflag), 1)
			}
			bw.put(u32(gi.scalefac_scale), 1)
			bw.put(u32(gi.count1_table), 1)
		}
	}
}

// place_mp3_frame places a new MP3 frame at the end.
// It writes its `main_len` main data bytes `main_data_begin` bytes back.
fn (e &Encoder) place_mp3_frame(head &u8, head_len int, slot_len int, main_len int, main_data_begin int) ! {
	if e.pending_len + head_len + slot_len > c_pending_len || e.regions == c_max_regions {
		panic('(${@code.file}:${@code.line}) bit reservoir buffer overflow')
	}
	mp3_frame_at := e.pending_len
	for i in 0..head_len {
		e.pending[e.pending_len + i] = head[i]
	}
	e.pending_len += head_len
	r := e.regions
	e.region_mp3_frame[r] = mp3_frame_at
	e.region_pending[r] = e.pending_len
	e.region_slot[r] = e.slot_end
	e.region_len[r] = slot_len
	e.regions++
	for i in 0..slot_len {
		e.pending[e.pending_len + i] = 0
	}
	e.pending_len += slot_len
	start := e.slot_end - i64(main_data_begin)
	e.slot_end += i64(slot_len)
	region := 0
	for i in 0..main_len {
		pos := start + i64(i)
		for pos >= e.region_slot[region] + i64(e.region_len[region]) {
			region++
		}
		e.pending[e.region_pending[region] + int(pos - e.region_slot[region])] = e.main_buf[i]
	}
	e.data_end = start + i64(main_len)
	// MP3 frames before the reach of the next main data are done
	keep := e.slot_end - i64(e.max_reservoir)
	if e.data_end > keep {
		keep = e.data_end
	}
	done := 0
	for done < e.regions - 1 && e.region_slot[done] + i64(e.region_len[done]) <= keep {
		done++
	}
	if done > 0 {
		e.flush_pending(e.region_mp3_frame[done])!
		for k in done..e.regions {
			e.region_mp3_frame[k - done] = e.region_mp3_frame[k]
			e.region_pending[k - done] = e.region_pending[k]
			e.region_slot[k - done] = e.region_slot[k]
			e.region_len[k - done] = e.region_len[k]
		}
		e.regions -= done
	}
}

fn (e &Encoder) bands(gi &EncGranule) &int {
	return if gi.block_type == 2 { &e.cb_short[0] } else { &e.sfb[0] }
}

// sf_split returns the first coding band of the second half of the scalefactors of the block type of `gi`.
// Scalefactors of the first half have up to 4 bits and of the second half up to 3 bits.
fn sf_split(gi &EncGranule) int {
	return if gi.block_type == 2 { 18 } else { 11 }
}

// sf_count returns the count of scalefactors coded for the block type of `gi`.
fn sf_count(gi &EncGranule) int {
	return if gi.block_type == 2 { 36 } else { 21 }
}

// scalefac_bits sets `scalefac_compress` of `gi` and returns the bits of its scalefactors, or `-1` if they do not fit.
fn (e &Encoder) scalefac_bits(gi &EncGranule) int {
	split := sf_split(gi)
	count := sf_count(gi)
	if e.mpeg1 {
		max1 := 0
		max2 := 0
		for j in 0..split {
			max1 = math.max(max1, gi.sf[j])
		}
		for j in split..count {
			max2 = math.max(max2, gi.sf[j])
		}
		best := -1
		for c in 0..16 {
			if max1 < (1 << c_slen1[c]) && max2 < (1 << c_slen2[c]) {
				bits := c_slen1[c] * split + c_slen2[c] * (count - split)
				if best < 0 || bits < best {
					best = bits
					gi.scalefac_compress = c
				}
			}
		}
		return best
	}
	// MPEG-2 partitions of 6, 5, 5 and 5 long bands or 9 short band windows each have up to 4, 4, 3 and 3 bits
	slen := [4]int{}
	starts := [5]int{0, 6, 11, 16, 21}
	if gi.block_type == 2 {
		starts = [5]int{0, 9, 18, 27, 36}
	}
	for p in 0..4 {
		top := 0
		for j in starts[p]..starts[p + 1] {
			top = math.max(top, gi.sf[j])
		}
		for (1 << slen[p]) <= top {
			slen[p]++
		}
	}
	if slen[0] > 4 || slen[1] > 4 || slen[2] > 3 || slen[3] > 3 {
		return -1
	}
	gi.scalefac_compress = ((slen[0] * 5 + slen[1]) << 4) + (slen[2] << 2) + slen[3]
	bits := 0
	for p in 0..4 {
		bits += slen[p] * (starts[p + 1] - starts[p])
	}
	return bits
}

// quantize_with quantizes `xr34` into `try_ix` with `global_gain` and the scalefactors of `gi`.
// It returns `false` on overflow.
fn (e &Encoder) quantize_with(gi &EncGranule, global_gain int) bool {
	cb := e.bands(gi)
	nb := if gi.block_type == 2 { 39 } else { 22 }
	for j in 0..nb {
		step := math.powf(2, f32(3 * (gi.amp(j) - global_gain + 210)) / 16.0)
		for i in cb[j]..cb[j + 1] {
			v := e.xr34[i] * step + f32(0.4054)
			if v >= f32(c_max_quant + 1) {
				return false
			}
			e.try_ix[i] = int(v)
		}
	}
	return true
}

// count_bits returns the Huffman bits of `try_ix` and sets region, table and count1 fields of `gi`.
// If `best_regions` is `false`, the regions of long blocks are a third of the bands each.
fn (e &Encoder) count_bits(gi &EncGranule, best_regions bool) int {
	ix := &e.try_ix[0]
	cb := e.bands(gi)
	nb := if gi.block_type == 2 { 39 } else { 22 }
	end := 576
	for end > 0 && ix[end - 1] == 0 {
		end--
	}
	if (end & 1) != 0 {
		end++
	}
	// count1 region of quadruples with values up to 1
	c1_start := end
	for c1_start >= 4 && ix[c1_start - 1] <= 1 && ix[c1_start - 2] <= 1 && ix[c1_start - 3] <= 1 && ix[c1_start - 4] <= 1 {
		c1_start -= 4
	}
	quads := (end - c1_start) / 4
	bits_a := 0
	bits_b := 0
	for q in 0..quads {
		at := c1_start + 4 * q
		v := ix[at] * 8 + ix[at + 1] * 4 + ix[at + 2] * 2 + ix[at + 3]
		signs := ix[at] + ix[at + 1] + ix[at + 2] + ix[at + 3]
		bits_a += int(c_huff_lens[int(c_huff_offset[32]) + v]) + signs
		bits_b += 4 + signs
	}
	gi.count1 = quads
	gi.count1_table = if bits_b < bits_a { 1 } else { 0 }
	bits := if bits_b < bits_a { bits_b } else { bits_a }
	bv_end := c1_start
	gi.big_values = bv_end / 2
	// bits of each band for all code tables
	nbands := 0
	for nbands < nb && cb[nbands] < bv_end {
		nbands++
	}
	for b in 0..nbands {
		from := cb[b]
		to := if cb[b + 1] < bv_end { cb[b + 1] } else { bv_end }
		top := 0
		esc := 0
		signs := 0
		for i in from..to {
			v := ix[i]
			if v > top {
				top = v
			}
			if v >= 15 {
				esc++
			}
			if v != 0 {
				signs++
			}
		}
		e.band_max[b] = top
		e.band_esc[b] = esc
		bits += signs
		for t, table in c_code_tables {
			xlen := int(c_huff_xlen[table])
			if top >= xlen && table < 16 {
				e.band_bits[t * c_max_bands + b] = -1
				continue
			}
			off := int(c_huff_offset[table])
			sum := 0
			for i := from; i < to; i += 2 {
				x := if ix[i] > 15 { 15 } else { ix[i] }
				y := if ix[i + 1] > 15 { 15 } else { ix[i + 1] }
				sum += int(c_huff_lens[off + x * xlen + y])
			}
			e.band_bits[t * c_max_bands + b] = sum
		}
	}
	if gi.block_type != 0 {
		// two regions, split after 8 long bands or 3 short bands
		split := if gi.block_type == 2 { 9 } else { 8 }
		b1 := if split < nbands { split } else { nbands }
		gi.region0_count = split - 1
		gi.region1_count = 0
		gi.table_select[0] = e.region_table(0, b1)
		gi.table_select[1] = e.region_table(b1, nbands)
		gi.table_select[2] = 0
		return bits + e.region_cost(gi.table_select[0], 0, b1) + e.region_cost(gi.table_select[1], b1, nbands)
	}
	// best division into three regions
	best := -1
	if !best_regions {
		r0 := if nbands / 3 < 16 { nbands / 3 } else { 15 }
		r1 := if nbands / 3 < 8 { nbands / 3 } else { 7 }
		b1 := if r0 + 1 < nbands { r0 + 1 } else { nbands }
		b2 := if r0 + r1 + 2 < nbands { r0 + r1 + 2 } else { nbands }
		gi.region0_count = r0
		gi.region1_count = r1
		gi.table_select[0] = e.region_table(0, b1)
		gi.table_select[1] = e.region_table(b1, b2)
		gi.table_select[2] = e.region_table(b2, nbands)
		return bits + e.region_cost(gi.table_select[0], 0, b1) + e.region_cost(gi.table_select[1], b1, b2) + e.region_cost(gi.table_select[2], b2, nbands)
	}
	for r0 in 0..16 {
		b1 := if r0 + 1 < nbands { r0 + 1 } else { nbands }
		for r1 in 0..8 {
			b2 := if r0 + r1 + 2 < nbands { r0 + r1 + 2 } else { nbands }
			t0 := e.region_table(0, b1)
			t1 := e.region_table(b1, b2)
			t2 := e.region_table(b2, nbands)
			sum := e.region_cost(t0, 0, b1) + e.region_cost(t1, b1, b2) + e.region_cost(t2, b2, nbands)
			if best < 0 || sum < best {
				best = sum
				gi.region0_count = r0
				gi.region1_count = r1
				gi.table_select[0] = t0
				gi.table_select[1] = t1
				gi.table_select[2] = t2
			}
			if b2 >= nbands {
				break
			}
		}
		if b1 >= nbands {
			break
		}
	}
	return bits + best
}

// region_table returns the Huffman table of fewest bits for bands `from` until `to`.
fn (e &Encoder) region_table(from int, to int) int {
	top := 0
	for b in from..to {
		if e.band_max[b] > top {
			top = e.band_max[b]
		}
	}
	if top == 0 {
		return 0
	}
	best := -1
	best_table := 0
	for t, table in c_code_tables {
		coded_table := table
		if table >= 16 {
			// the escape table of fewest linbits that reaches `top`
			if top < 15 {
				continue
			}
			coded_table = table
			for coded_table < table + 7 && top - 15 >= (1 << int(c_linbits[coded_table])) {
				coded_table++
			}
			if top - 15 >= (1 << int(c_linbits[coded_table])) {
				continue
			}
		}
		sum := 0
		valid := true
		for b in from..to {
			bb := e.band_bits[t * c_max_bands + b]
			if bb < 0 {
				valid = false
				break
			}
			sum += bb + e.band_esc[b] * int(c_linbits[coded_table])
		}
		if valid && (best < 0 || sum < best) {
			best = sum
			best_table = coded_table
		}
	}
	return best_table
}

// region_cost returns the bits of bands `from` until `to` coded with `table`.
fn (e &Encoder) region_cost(table int, from int, to int) int {
	if table == 0 {
		return 0
	}
	code := if table >= 24 { 24 } else if table >= 16 { 16 } else { table }
	t := 0
	for code != c_code_tables[t] {
		t++
	}
	sum := 0
	for b in from..to {
		sum += e.band_bits[t * c_max_bands + b] + e.band_esc[b] * int(c_linbits[table])
	}
	return sum
}

// inner_loop finds the smallest global gain of `gi` from `lowest` whose bits fit `max_bits` and returns the bits.
fn (e &Encoder) inner_loop(gi &EncGranule, max_bits int, lowest int) int {
	lo := lowest
	hi := 255
	for lo < hi {
		mid := (lo + hi) / 2
		if e.quantize_with(gi, mid) && e.count_bits(gi, false) <= max_bits {
			hi = mid
		} else {
			lo = mid + 1
		}
	}
	gi.global_gain = lo
	e.quantize_with(gi, lo)
	return e.count_bits(gi, true)
}

// prepare prepares `|xr|^(3/4)` of the granule at `xr_at` in `xr34` and returns `true` if it is silent.
fn (e &Encoder) prepare(xr_at int) bool {
	silent := true
	for i in 0..576 {
		a := e.xr[xr_at + i]
		if a < 0 {
			a = -a
		}
		e.xr34[i] = math.sqrtf(a * math.sqrtf(a))
		if a > f32(1.0e-9) {
			silent = false
		}
	}
	if silent {
		for i in 0..576 {
			e.ix[xr_at + i] = 0
		}
	}
	return silent
}

// band_noise returns the energy of the quantization error of `try_ix` in lines `from` until `to` of coding band `j`
// of `gi`.
fn (e &Encoder) band_noise(xr_at int, gi &EncGranule, j int, from int, to int) f32 {
	step := math.powf(2, f32(gi.global_gain - 210 - gi.amp(j)) / 4.0)
	noise := f32(0)
	for i in from..to {
		a := e.xr[xr_at + i]
		if a < 0 {
			a = -a
		}
		d := a - e.pow43[e.try_ix[i]] * step
		noise += d * d
	}
	return noise
}

// quantize quantizes granule `gr` of channel `ch` in at most `max_bits` and returns the bits used.
fn (e &Encoder) quantize(gr int, ch int, max_bits int) int {
	// the outer loop amplifies the bands whose noise is above the allowed noise. It changes to `scalefac_scale` if a
	// scalefactor is too large and to `preflag` if it saves scalefactor bits.
	at := gr * 2 + ch
	xr_at := at * 576
	gi := &e.gi[at]
	*gi = EncGranule{
		block_type: e.gr_type[gr]
	}
	if e.prepare(xr_at) {
		gi.global_gain = 210
		return 0
	}
	cb := e.bands(gi)
	count := sf_count(gi)
	split := sf_split(gi)
	allowed := &e.allowed[at * c_max_bands]
	best := EncGranule{}
	best_bits := 0
	best_over := f32(-1)
	iterations := 2 + (9 - e.quality) * 3
	for _ in 0..iterations {
		part2 := e.scalefac_bits(gi)
		if part2 < 0 {
			break
		}
		gi.part2_length = part2
		// amplified bands only need more bits, so the gain does not decrease
		bits := e.inner_loop(gi, max_bits - part2, gi.global_gain)
		over := f32(0)
		noisy := [c_max_bands]bool{}
		for j in 0..count {
			noise := e.band_noise(xr_at, gi, j, cb[j], cb[j + 1])
			if noise > allowed[j] {
				over += math.log10f(noise / allowed[j])
				noisy[j] = true
			}
		}
		// amplified bands that do not fit even with the coarsest global gain end the loop
		fits := bits <= max_bits - part2
		if (fits && (best_over < 0 || over < best_over)) || best_over < 0 {
			best_over = over
			best = *gi
			best_bits = bits
			for i in 0..576 {
				e.ix[xr_at + i] = e.try_ix[i]
			}
		}
		if over == 0 || !fits {
			break
		}
		amplified := false
		full := false
		for j in 0..count {
			if noisy[j] {
				if gi.sf[j] < (if j < split { 15 } else { 7 }) {
					gi.sf[j]++
					amplified = true
				} else {
					full = true
				}
			}
		}
		if full && gi.scalefac_scale == 0 {
			// double steps reach twice as far, the bands keep at least their amplification
			gi.scalefac_scale = 1
			for j in 0..count {
				gi.sf[j] = (gi.sf[j] + 1) / 2
			}
			amplified = true
		}
		if e.mpeg1 && gi.block_type != 2 && gi.preflag == 0 {
			all := true
			for k in 0..10 {
				if gi.sf[11 + k] < int(c_preamp[k]) {
					all = false
				}
			}
			if all {
				gi.preflag = 1
				for k in 0..10 {
					gi.sf[11 + k] -= int(c_preamp[k])
				}
			}
		}
		if !amplified {
			break
		}
	}
	*gi = best
	gi.part2_3_length = best_bits + gi.part2_length
	return gi.part2_3_length
}

// eff_noise returns the noise of lines `from` until `to` of the granule at `xr_at` quantized with the effective gain
// `eff`, or `0` if a value is too large to quantize. `eff` is the global gain less the amplification of the band.
fn (e &Encoder) eff_noise(xr_at int, eff int, from int, to int) f32 {
	qstep := math.powf(2, f32(3 * (210 - eff)) / 16.0)
	step := math.powf(2, f32(eff - 210) / 4.0)
	noise := f32(0)
	for i in from..to {
		v := e.xr34[i] * qstep + f32(0.4054)
		if v >= f32(c_max_quant + 1) {
			// too fine a step for the Huffman codes, the global gain gets coarser
			return 0
		}
		q := int(v)
		a := e.xr[xr_at + i]
		if a < 0 {
			a = -a
		}
		d := a - e.pow43[q] * step
		noise += d * d
	}
	return noise
}

// quantize_vbr quantizes granule `gr` of channel `ch` in at most `max_bits` and returns the bits used. Each band gets
// the coarsest steps that keep its noise below the allowed noise.
fn (e &Encoder) quantize_vbr(gr int, ch int, max_bits int) int {
	at := gr * 2 + ch
	xr_at := at * 576
	gi := &e.gi[at]
	bt := e.gr_type[gr]
	*gi = EncGranule{
		block_type: bt
	}
	if e.prepare(xr_at) {
		gi.global_gain = 210
		return 0
	}
	cb := e.bands(gi)
	count := sf_count(gi)
	split := sf_split(gi)
	allowed := &e.allowed[at * c_max_bands]
	eff := [c_max_bands]int{}
	top := 0
	for j in 0..count {
		lo := 0
		hi := 255
		for lo < hi {
			mid := (lo + hi + 1) / 2
			if e.eff_noise(xr_at, mid, cb[j], cb[j + 1]) <= allowed[j] {
				lo = mid
			} else {
				hi = mid - 1
			}
		}
		eff[j] = lo
		top = math.max(top, lo)
	}
	best := EncGranule{}
	best_bits := -1
	// the noise is not monotonic in the step, so a band noisier with the step of its scalefactor gets a finer step
	for pass in 0..4 {
		retry := false
		for scale in 0..2 {
			step := if scale == 0 { 2 } else { 4 }
			gg := top
			for j in 0..count {
				gg = math.min(gg, eff[j] + step * (if j < split { 15 } else { 7 }))
			}
			*gi = EncGranule{
				block_type:     bt
				scalefac_scale: scale
			}
			for j in 0..count {
				need := gg - eff[j]
				s := if need > 0 { (need + step - 1) / step } else { 0 }
				gi.sf[j] = math.min(s, if j < split { 15 } else { 7 })
			}
			if e.mpeg1 && bt != 2 {
				all := true
				for k in 0..10 {
					if gi.sf[11 + k] < int(c_preamp[k]) {
						all = false
					}
				}
				if all {
					gi.preflag = 1
					for k in 0..10 {
						gi.sf[11 + k] -= int(c_preamp[k])
					}
				}
			}
			part2 := e.scalefac_bits(gi)
			for part2 >= 0 && gg <= 255 && !e.quantize_with(gi, gg) {
				gg++
			}
			if part2 >= 0 && gg <= 255 {
				gi.global_gain = gg
				gi.part2_length = part2
				for j in 0..count {
					if pass < 3 && e.band_noise(xr_at, gi, j, cb[j], cb[j + 1]) > allowed[j] {
						eff[j] = math.max(gg - gi.amp(j) - 1, 0)
						retry = true
					}
				}
			}
			if retry {
				break
			}
			if part2 >= 0 && gg <= 255 {
				bits := part2 + e.count_bits(gi, true)
				if best_bits < 0 || bits < best_bits {
					best = *gi
					best_bits = bits
					for i in 0..576 {
						e.ix[xr_at + i] = e.try_ix[i]
					}
				}
			}
			if gg == top {
				break
			}
		}
		if !retry {
			break
		}
	}
	if best_bits < 0 || best_bits > max_bits {
		return e.quantize(gr, ch, max_bits)
	}
	*gi = best
	gi.part2_3_length = best_bits
	return best_bits
}

fn (e &Encoder) write_granule(bw &BitWriter, gr int, ch int) {
	gi := &e.gi[gr * 2 + ch]
	start := bw.pos
	split := sf_split(gi)
	count := sf_count(gi)
	if e.mpeg1 {
		s1 := c_slen1[gi.scalefac_compress]
		s2 := c_slen2[gi.scalefac_compress]
		for j in 0..count {
			bw.put(u32(gi.sf[j]), if j < split { s1 } else { s2 })
		}
	} else {
		sfc := gi.scalefac_compress
		slen := [4]int{(sfc >> 4) / 5, (sfc >> 4) % 5, (sfc & 15) >> 2, sfc & 3}
		starts := [5]int{0, 6, 11, 16, 21}
		if gi.block_type == 2 {
			starts = [5]int{0, 9, 18, 27, 36}
		}
		for p in 0..4 {
			for j in starts[p]..starts[p + 1] {
				bw.put(u32(gi.sf[j]), slen[p])
			}
		}
	}
	xr_at := (gr * 2 + ch) * 576
	bv_end := gi.big_values * 2
	r1_start := 576
	r2_start := 576
	if gi.block_type == 2 {
		r1_start = e.cb_short[9]
	} else if gi.block_type != 0 {
		r1_start = e.sfb[8]
	} else {
		r1_start = e.sfb[if gi.region0_count + 1 < 22 { gi.region0_count + 1 } else { 22 }]
		r2_at := gi.region0_count + gi.region1_count + 2
		r2_start = e.sfb[if r2_at < 22 { r2_at } else { 22 }]
	}
	for i := 0; i < bv_end; i += 2 {
		table := if i < r1_start {
			gi.table_select[0]
		} else if i < r2_start {
			gi.table_select[1]
		} else {
			gi.table_select[2]
		}
		if table == 0 {
			continue
		}
		x := e.ix[xr_at + i]
		y := e.ix[xr_at + i + 1]
		xlen := int(c_huff_xlen[table])
		linbits := int(c_linbits[table])
		cx := if x > 15 { 15 } else { x }
		cy := if y > 15 { 15 } else { y }
		at := int(c_huff_offset[table]) + cx * xlen + cy
		bw.put(u32(c_huff_codes[at]), int(c_huff_lens[at]))
		if linbits > 0 && cx == 15 {
			bw.put(u32(x - 15), linbits)
		}
		if x != 0 {
			bw.put(if e.xr[xr_at + i] < 0 { u32(1) } else { u32(0) }, 1)
		}
		if linbits > 0 && cy == 15 {
			bw.put(u32(y - 15), linbits)
		}
		if y != 0 {
			bw.put(if e.xr[xr_at + i + 1] < 0 { u32(1) } else { u32(0) }, 1)
		}
	}
	c1 := if gi.count1_table != 0 { 33 } else { 32 }
	for q in 0..gi.count1 {
		at := xr_at + bv_end + 4 * q
		v := e.ix[at] * 8 + e.ix[at + 1] * 4 + e.ix[at + 2] * 2 + e.ix[at + 3]
		code := int(c_huff_offset[c1]) + v
		bw.put(u32(c_huff_codes[code]), int(c_huff_lens[code]))
		for k in 0..4 {
			if e.ix[at + k] != 0 {
				bw.put(if e.xr[at + k] < 0 { u32(1) } else { u32(0) }, 1)
			}
		}
	}
	if bw.pos - start != gi.part2_3_length {
		panic('(${@code.file}:${@code.line}) granule bits ${bw.pos - start} != ${gi.part2_3_length}')
	}
}
