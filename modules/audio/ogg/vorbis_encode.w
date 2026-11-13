// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math
$import io

c_enc_long :: 2048 // samples of a long block
c_enc_short :: 256 // samples of a short block
c_enc_hop :: c_enc_long / 2 // samples between the centers of two long blocks
c_enc_shorts :: 8 // short blocks in place of one long block
c_enc_buf :: c_enc_long + c_enc_hop / 2 // input samples of a channel needed to encode a long block slot
c_enc_chunk :: 128 // samples of a transient detection chunk
c_enc_attack :: 12.0 // chunk energy ratio of a transient
c_enc_attack_min :: 2e-4 // min chunk energy of a transient per channel
c_enc_part_size :: 32 // residue partition size
c_enc_classes :: 7 // residue classifications
c_enc_max_q :: 120 // max quantized residue value of a channel and half the max of coupled values
c_enc_serial :: u32(0x57414F56) // stream serial number
c_enc_range :: 128 // floor 1 range of multiplier 2
c_enc_long_posts :: [32]int{
	// floor 1 posts of a long block after `0` and `1024` from coarse to fine
	93, 18, 370, 6, 44, 193, 711, 2, 10, 26, 67, 139, 267, 513, 1, 3, 4, 8, 12, 15, 22, 31, 37, 52, 79, 109, 164, 227, 314,
	436, 604, 860,
}
c_enc_short_posts :: [16]int{
	// floor 1 posts of a short block after `0` and `128` from coarse to fine
	32, 8, 64, 4, 16, 2, 6, 12, 24, 44, 90, 1, 3, 10, 20, 110,
}
c_enc_vq_dims :: [6]int{
	// dimensions of residue books 2..7
	4, 2, 2, 2, 1, 1,
}
c_enc_vq_values :: [6]int{
	// values per dimension of residue books 2..7
	3, 5, 9, 17, 31, 31,
}
c_enc_vq_delta :: [6]int{
	// value step of residue books 2..7
	1, 1, 1, 1, 1, 16,
}
c_enc_book_lengths :: [715]u8{
	// code lengths of books 0..7 trained on music and speech
	2, 15, 4, 4, 5, 4, 6, 5, 6, 5, 6, 5, 7, 4, 5, 6, 7, 6, 8, 7, 8, 6, 7, 7, 7, 7, 8, 7,
	8, 7, 7, 8, 9, 7, 8, 7, 9, 7, 8, 8, 7, 8, 9, 8, 10, 7, 10, 8, 10, 7, 10, 8, 11, 8, 12, 8,
	10, 8, 12, 8, 10, 9, 11, 9, 11, 9, 11, 9, 10, 9, 12, 9, 10, 9, 11, 8, 8, 10, 11, 9, 9, 10, 10, 10,
	9, 11, 11, 10, 9, 11, 12, 11, 9, 11, 10, 12, 9, 12, 9, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,
	15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 14, 14, 1, 6, 8, 9, 9, 9, 6, 5, 5, 7, 8, 9,
	10, 8, 7, 6, 6, 7, 8, 10, 8, 7, 7, 7, 6, 7, 9, 8, 7, 8, 8, 7, 6, 7, 7, 8, 9, 9, 8, 6,
	6, 6, 5, 6, 7, 7, 6, 6, 4, 8, 11, 8, 10, 5, 10, 9, 12, 9, 13, 12, 13, 11, 8, 11, 12, 11, 12, 8,
	11, 8, 10, 5, 10, 9, 12, 9, 10, 11, 10, 7, 5, 6, 9, 10, 9, 5, 8, 5, 5, 1, 5, 5, 8, 6, 10, 10,
	9, 6, 5, 7, 9, 11, 10, 9, 12, 9, 10, 5, 9, 8, 11, 8, 12, 11, 12, 11, 8, 11, 12, 11, 13, 9, 13, 10,
	9, 5, 10, 8, 12, 8, 7, 6, 9, 6, 7, 7, 5, 7, 5, 7, 5, 3, 1, 4, 5, 6, 5, 7, 5, 7, 7, 9,
	9, 9, 7, 10, 10, 10, 13, 12, 12, 9, 9, 10, 11, 8, 8, 11, 11, 11, 8, 8, 11, 11, 9, 7, 7, 9, 7, 7,
	9, 10, 10, 8, 7, 6, 8, 5, 7, 8, 10, 7, 6, 5, 4, 1, 4, 5, 6, 7, 9, 8, 7, 5, 8, 6, 7, 8,
	9, 10, 9, 7, 10, 9, 10, 7, 9, 11, 10, 8, 8, 11, 11, 11, 8, 9, 11, 10, 10, 13, 12, 12, 13, 13, 10, 10,
	11, 10, 10, 10, 11, 11, 11, 11, 11, 11, 12, 12, 11, 10, 10, 11, 11, 11, 9, 10, 9, 10, 11, 10, 11, 10, 11, 10,
	10, 10, 9, 10, 9, 11, 11, 10, 9, 10, 9, 9, 11, 11, 10, 10, 10, 9, 9, 9, 9, 9, 11, 10, 10, 9, 9, 9,
	9, 10, 10, 10, 10, 10, 9, 9, 9, 10, 10, 11, 10, 10, 10, 9, 9, 9, 9, 10, 10, 10, 9, 9, 9, 9, 10, 10,
	11, 11, 10, 9, 9, 9, 8, 8, 10, 10, 10, 8, 8, 9, 9, 9, 10, 11, 11, 9, 9, 9, 9, 8, 7, 7, 9, 7,
	7, 8, 9, 9, 9, 10, 11, 10, 9, 9, 9, 8, 8, 7, 5, 8, 6, 7, 8, 8, 9, 9, 9, 10, 8, 7, 7, 7,
	6, 6, 6, 5, 2, 5, 6, 6, 6, 7, 7, 7, 8, 10, 9, 9, 8, 8, 8, 7, 6, 8, 6, 7, 8, 8, 9, 9,
	9, 10, 10, 9, 9, 9, 9, 8, 7, 9, 9, 10, 7, 8, 9, 9, 9, 9, 10, 11, 10, 10, 9, 9, 8, 8, 10, 10,
	10, 8, 8, 9, 9, 10, 10, 11, 11, 10, 9, 9, 9, 9, 10, 10, 10, 10, 10, 9, 9, 9, 9, 10, 11, 11, 10, 10,
	9, 9, 9, 10, 10, 10, 10, 10, 9, 9, 9, 9, 10, 11, 10, 10, 9, 9, 9, 10, 11, 10, 10, 10, 11, 11, 9, 9,
	9, 10, 11, 11, 9, 9, 9, 10, 10, 11, 11, 10, 10, 11, 10, 10, 9, 9, 9, 11, 11, 10, 11, 10, 10, 12, 12, 11,
	11, 11, 12, 12, 11, 10, 10, 10, 11, 9, 9, 8, 8, 7, 7, 7, 6, 6, 6, 6, 5, 5, 5, 4, 1, 4, 5, 5,
	5, 6, 6, 6, 7, 7, 7, 7, 8, 8, 9, 9, 12, 12, 12, 12, 11, 11, 11, 11, 10, 7, 8, 7, 7, 5, 2, 1,
	3, 5, 7, 7, 8, 7, 10, 11, 11, 11, 11, 12, 12, 12, 12,
}
c_enc_peak_ratio :: 100.0 // max ratio of a spectral peak to the floor
c_enc_deadzone :: 0.35 // rounding offset of residue values below 0.5 for more zeros
c_enc_class_max :: [7]int{
	// max residue value of each classification
	0, 1, 2, 4, 8, 15, 248,
}
c_enc_spread_up :: 12.0 // dB/bark masking slope towards higher frequencies
c_enc_spread_down :: 27.0 // dB/bark masking slope towards lower frequencies
c_enc_noise_offset :: 5.5 // dB of the mask below a noise masker
c_enc_tone_offset :: 28.0 // max dB of the mask below a tonal masker
c_enc_full_scale :: 96.0 // dB SPL of a full scale sine
c_enc_gain_db :: 4.0 // allowed noise above the masking threshold at quality `0`
c_enc_gain_slope_db :: 22.0 // allowed noise decrease from quality `0` to `1`
c_enc_ath_db :: 6.0 // raise of the threshold of hearing at quality `0`
c_enc_stereo_quality :: 0.25 // quality from which there is no point stereo
c_enc_vendor :: 'W audio.ogg'

// EncBlock is the configuration of the blocks of one size.
struct EncBlock {
	n           int
	half        int
	mode        int
	mdct        MDCT
	slope       []f32
	floor       Floor
	bands       int
	band_start  []int // first bin of each band and the end
	band_of     []int
	decay_up    []f64 // masking of band `b - 1` at band `b`
	decay_down  []f64 // masking of band `b + 1` at band `b`
	tone_db     []f64 // dB of the mask below a tone of each band
	bin_share   []f64 // share of the mask of each band in one of its bins
	ath         []f64 // power of the threshold of hearing in each band
	tonal_reach int // bins on each side measured for tonality
	stereo_from int // first bin of point stereo, or `half` if none
}

// Encoder encodes interleaved samples as an Ogg Vorbis stream.
pub struct Encoder {
	w            &io.Writer
	alloc        mem.Allocator
	arena        mem.Arena
	channels     int
	sample_rate  int
	noise_gain   f64 // allowed noise power relative to the masking threshold
	books        []Codebook
	long         EncBlock
	short        EncBlock
	pages        PageWriter
	bits         BitWriter
	held         []u8
	has_held     bool
	held_granule i64
	start_pos    i64
	audio_pos    i64
	input        []f32
	input_len    int
	pcm_frames   i64
	slots        i64
	is_short     bool
	was_short    bool
	time_buf     []f32
	spectrum     []f32
	power_sum    []f64
	log_sum      []f64
	band_mask    []f64
	spread_up    []f64
	spread_down  []f64
	curve        []f32
	quant        []int
	residue      []int
	part_classes []int
	floor_vals   []int
	floor_used   []bool
	desired      []int
	final_y      []int
	step2        []bool
	is_finished  bool
}

// new_encoder writes the Vorbis headers of `cfg` to `w` and returns an encoder.
pub fn new_encoder(w &io.Writer, cfg EncoderConfig) !&Encoder {
	if cfg.channels < 1 || cfg.channels > 255 {
		return error('ogg: unsupported channel count ${cfg.channels}'@error)
	}
	if cfg.sample_rate < 1 {
		return error('ogg: unsupported sample rate ${cfg.sample_rate}'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	quality :: if cfg.quality < -0.1 {
		-0.1
	} else if cfg.quality > 1.0 {
		1.0
	} else {
		f64(cfg.quality)
	}
	e := &Encoder{
		w:           w
		alloc:       alloc
		channels:    cfg.channels
		sample_rate: cfg.sample_rate
		noise_gain:  math.pow(10.0, (c_enc_gain_db - c_enc_gain_slope_db * quality) / 10.0)
		pages:       PageWriter{
			serial: c_enc_serial
		}
		start_pos:   i64(w.tell())
		@allocator:  alloc
	}
	e.arena = mem.make_arena(cap: 262144, grow: true, allocator: alloc)
	e.setup(quality)
	e.write_headers(e.estimate_bitrate(quality)) or {
		e.free()
		return err
	}
	e.audio_pos = i64(w.tell())
	return e
}

fn (e &Encoder) setup(quality f64) {
	aa :: e.arena.allocator()
	ch :: e.channels
	stereo_hz :: if ch == 2 && quality < c_enc_stereo_quality { 6000.0 + 24000.0 * quality } else { 1e9 }
	ath_shift :: c_enc_ath_db * (1.0 - quality)
	e.long = make_enc_block(c_enc_long, 1, e.sample_rate, stereo_hz, ath_shift, aa)
	e.short = make_enc_block(c_enc_short, 0, e.sample_rate, stereo_hz, ath_shift, aa)
	e.pages.body = []u8{cap: c_page_fill + 1024, @allocator: aa}
	e.bits.buf = []u8{cap: 8192, @allocator: aa}
	e.held = []u8{cap: 8192, @allocator: aa}
	e.input = []f32{len: ch * c_enc_buf, @allocator: aa}
	e.input_len = c_enc_hop
	e.time_buf = []f32{len: c_enc_long, @allocator: aa}
	e.spectrum = []f32{len: ch * c_enc_hop, @allocator: aa}
	e.power_sum = []f64{len: c_enc_hop + 1, @allocator: aa}
	e.log_sum = []f64{len: c_enc_hop + 1, @allocator: aa}
	e.band_mask = []f64{len: e.long.bands, @allocator: aa}
	e.spread_up = []f64{len: e.long.bands, @allocator: aa}
	e.spread_down = []f64{len: e.long.bands, @allocator: aa}
	e.curve = []f32{len: c_enc_hop, @allocator: aa}
	e.quant = []int{len: ch * c_enc_hop, @allocator: aa}
	e.residue = []int{len: ch * c_enc_hop, @allocator: aa}
	e.part_classes = []int{len: ch * c_enc_hop / c_enc_part_size, @allocator: aa}
	e.floor_vals = []int{len: ch * c_floor1_max_values, @allocator: aa}
	e.floor_used = []bool{len: ch, @allocator: aa}
	e.desired = []int{len: ch * c_floor1_max_values, @allocator: aa}
	e.final_y = []int{len: c_floor1_max_values, @allocator: aa}
	e.step2 = []bool{len: c_floor1_max_values, @allocator: aa}
	e.books = []Codebook{cap: 8, @allocator: aa}
	// book 0 codes floor values, book 1 pairs of residue classifications, books 2..7 residue vectors
	lengths := c_enc_book_lengths
	offset := 0
	for i in 0..8 {
		dims :: if i == 0 { 1 } else if i == 1 { 2 } else { c_enc_vq_dims[i - 2] }
		values :: if i == 0 { c_enc_range } else if i == 1 { c_enc_classes } else { c_enc_vq_values[i - 2] }
		e.books << make_book(dims, values, if i < 2 { 0 } else { 1 }, &lengths[offset], aa)
		offset += e.books[i].entries
	}
}

// hz_to_bark returns the critical band rate of `hz`.
fn hz_to_bark(hz f64) f64 {
	return 13.0 * math.atan(0.00076 * hz) + 3.5 * math.atan(hz * hz / (7500.0 * 7500.0))
}

// ath_db returns the threshold of hearing at `hz` in dB SPL.
fn ath_db(hz f64) f64 {
	khz :: (if hz < 30.0 { 30.0 } else { hz }) / 1000.0
	db :: 3.64 * math.pow(khz, -0.8) - 6.5 * math.exp(-0.6 * (khz - 3.3) * (khz - 3.3)) + 0.001 * khz * khz * khz * khz
	return if db > 110.0 { 110.0 } else { db }
}

// make_enc_block returns the configuration of blocks of `n` samples of `mode`.
fn make_enc_block(n int, mode int, rate int, stereo_hz f64, ath_shift f64, a mem.Allocator) EncBlock {
	half :: n / 2
	bs := EncBlock{
		n:           n
		half:        half
		mode:        mode
		mdct:        make_mdct(n, a)
		slope:       make_slope(half, a)
		band_start:  []int{cap: half + 1, @allocator: a}
		band_of:     []int{len: half, @allocator: a}
		tonal_reach: if n > c_enc_short { 4 } else { 2 }
	}

	// floor 1 of 4 posts per partition of class 0 that book 0 codes
	posts :: if mode == 1 { c_enc_long_posts.len } else { c_enc_short_posts.len }
	fl := Floor{
		kind:       1
		partitions: posts / 4
		multiplier: 2
		values:     2 + posts
	}
	fl.class_dims[0] = 4
	fl.subclass_books[0] = 0
	fl.xs[1] = half
	for i in 0..posts {
		fl.xs[2 + i] = if mode == 1 { c_enc_long_posts[i] } else { c_enc_short_posts[i] }
	}
	fl.prepare_floor1()
	bs.floor = fl
	// bands of a third of a bark
	bin_hz :: f64(rate) / f64(n)
	last := -1
	for i in 0..half {
		z :: hz_to_bark((f64(i) + 0.5) * bin_hz)
		third :: int(z * 3.0)
		if third != last {
			bs.band_start << i
			last = third
		}
		bs.band_of[i] = bs.band_start.len - 1
	}
	bs.bands = bs.band_start.len
	bs.band_start << half
	bs.decay_up = []f64{len: bs.bands, @allocator: a}
	bs.decay_down = []f64{len: bs.bands, @allocator: a}
	bs.tone_db = []f64{len: bs.bands, @allocator: a}
	bs.bin_share = []f64{len: bs.bands, @allocator: a}
	bs.ath = []f64{len: bs.bands, @allocator: a}
	prev_z := 0.0
	for b in 0..bs.bands {
		lo_hz :: f64(bs.band_start[b]) * bin_hz
		hi_hz :: f64(bs.band_start[b + 1]) * bin_hz
		lo_z :: hz_to_bark(lo_hz)
		hi_z :: hz_to_bark(hi_hz)
		z :: (lo_z + hi_z) / 2.0
		// a bin of a bark or wider gets the full mask
		width :: (hi_z - lo_z) / f64(bs.band_start[b + 1] - bs.band_start[b])
		bs.bin_share[b] = if width < 1.0 { width } else { 1.0 }
		lo_ath :: ath_db(lo_hz)
		hi_ath :: ath_db(hi_hz)
		ath :: if lo_ath < hi_ath { lo_ath } else { hi_ath }
		bs.ath[b] = math.pow(10.0, (ath + ath_shift - c_enc_full_scale) / 10.0)
		tone :: 14.5 + z
		bs.tone_db[b] = if tone < c_enc_tone_offset { tone } else { c_enc_tone_offset }
		if b > 0 {
			bs.decay_up[b] = math.pow(10.0, -c_enc_spread_up * (z - prev_z) / 10.0)
			bs.decay_down[b - 1] = math.pow(10.0, -c_enc_spread_down * (z - prev_z) / 10.0)
		}
		prev_z = z
	}
	// point stereo starts at a post
	bs.stereo_from = half
	from :: int(stereo_hz / bin_hz)
	for i in 1..fl.values {
		x :: fl.xs[i]
		if x >= from && x < bs.stereo_from {
			bs.stereo_from = x
		}
	}
	return bs
}

// make_book returns a codebook of `dims` dimensions over `values` scalars with the code `lengths`.
fn make_book(dims int, values int, lookup_type int, lengths &u8, a mem.Allocator) Codebook {
	entries := 1
	for _ in 0..dims {
		entries *= values
	}
	cb := Codebook{
		dims:        dims
		entries:     entries
		lookup_type: lookup_type
		lengths:     []u8{len: entries, @allocator: a}
	}
	for e in 0..entries {
		cb.lengths[e] = lengths[e]
	}
	cb.build_tables(a) or { panic('(${@code.file}:${@code.line}) ${err.msg()}') }
	return cb
}

// write_tag writes the packet type and `vorbis`.
fn (b &BitWriter) write_tag(packet_type int) {
	b.write_bits(u32(packet_type), 8)
	tag :: 'vorbis'
	for i in 0..6 {
		b.write_bits(u32(tag.at(i)), 8)
	}
}

// estimate_bitrate returns the expected bits/s at `quality`.
fn (e &Encoder) estimate_bitrate(quality f64) int {
	// measured average of music at 44.1 kHz per channel
	per_channel :: 17500.0 + 10000.0 * quality + 30000.0 * quality * quality
	return int(per_channel * f64(e.channels) * math.sqrt(f64(e.sample_rate) / 44100.0))
}

// write_id_header writes the identification header with a nominal bitrate of `bitrate` to `pages`.
fn (e &Encoder) write_id_header(pages &PageWriter, bitrate int) ! {
	b := &e.bits
	b.reset()
	b.write_tag(1)
	b.write_bits(0, 32)
	b.write_bits(u32(e.channels), 8)
	b.write_bits(u32(e.sample_rate), 32)
	b.write_bits(0, 32)
	b.write_bits(u32(bitrate), 32)
	b.write_bits(0, 32)
	b.write_bits(u32(ilog(c_enc_short - 1)), 4)
	b.write_bits(u32(ilog(c_enc_long - 1)), 4)
	b.write_flag(true)
	b.flush_bits()
	pages.add_packet(e.w, b.buf.data, b.buf.len, 0, false)!
	pages.flush(e.w, false)!
}

fn (e &Encoder) write_headers(bitrate int) ! {
	e.write_id_header(&e.pages, bitrate)!
	b := &e.bits
	b.reset()
	b.write_tag(3)
	b.write_bits(u32(c_enc_vendor.len), 32)
	for i in 0..int(c_enc_vendor.len) {
		b.write_bits(u32(c_enc_vendor.at(i)), 8)
	}
	b.write_bits(0, 32)
	b.write_flag(true)
	b.flush_bits()
	e.pages.add_packet(e.w, b.buf.data, b.buf.len, 0, false)!

	b.reset()
	b.write_tag(5)
	b.write_bits(u32(e.books.len - 1), 8)
	for i in 0..e.books.len {
		values :: if i >= 2 { c_enc_vq_values[i - 2] } else { 0 }
		delta :: if i >= 2 { c_enc_vq_delta[i - 2] } else { 0 }
		write_codebook(b, &e.books[i], values, -(values - 1) / 2 * delta, delta)
	}
	// one time domain transform, a floor, residue and mapping of each block size
	b.write_bits(0, 6)
	b.write_bits(0, 16)
	b.write_bits(1, 6)
	write_floor(b, &e.short.floor, c_enc_short / 2)
	write_floor(b, &e.long.floor, c_enc_long / 2)
	b.write_bits(1, 6)
	e.write_residue_header(c_enc_short / 2)
	e.write_residue_header(c_enc_long / 2)
	b.write_bits(1, 6)
	for m in 0..2 {
		b.write_bits(0, 16)
		b.write_flag(false)
		if e.channels == 2 {
			b.write_flag(true)
			b.write_bits(0, 8)
			b.write_bits(0, 1)
			b.write_bits(1, 1)
		} else {
			b.write_flag(false)
		}
		b.write_bits(0, 2)
		b.write_bits(0, 8)
		b.write_bits(u32(m), 8)
		b.write_bits(u32(m), 8)
	}
	// mode 0 of short blocks and mode 1 of long blocks
	b.write_bits(1, 6)
	for m in 0..2 {
		b.write_flag(m == 1)
		b.write_bits(0, 16)
		b.write_bits(0, 16)
		b.write_bits(u32(m), 8)
	}
	b.write_flag(true)
	b.flush_bits()
	e.pages.add_packet(e.w, b.buf.data, b.buf.len, 0, false)!
	e.pages.flush(e.w, false)!
}

// write_floor writes the setup header part of floor 1 `fl` of blocks with `half` bins.
fn write_floor(b &BitWriter, fl &Floor, half int) {
	b.write_bits(1, 16)
	b.write_bits(u32(fl.partitions), 5)
	for _ in 0..fl.partitions {
		b.write_bits(0, 4)
	}
	b.write_bits(u32(fl.class_dims[0] - 1), 3)
	b.write_bits(0, 2)
	b.write_bits(1, 8)
	b.write_bits(u32(fl.multiplier - 1), 2)
	range_bits :: ilog(half - 1)
	b.write_bits(u32(range_bits), 4)
	for i in 2..fl.values {
		b.write_bits(u32(fl.xs[i]), range_bits)
	}
}

// write_residue_header writes the setup header part of a residue of blocks with `half` bins.
fn (e &Encoder) write_residue_header(half int) {
	b := &e.bits
	b.write_bits(2, 16)
	b.write_bits(0, 24)
	b.write_bits(u32(half * e.channels), 24)
	b.write_bits(u32(c_enc_part_size - 1), 24)
	b.write_bits(u32(c_enc_classes - 1), 6)
	b.write_bits(1, 8)
	for c in 0..c_enc_classes {
		cascade :: if c == 0 {
			0
		} else if c == 6 {
			3
		} else {
			1
		}
		b.write_bits(u32(cascade), 3)
		b.write_flag(false)
	}
	for c in 1..c_enc_classes {
		if c == 6 {
			b.write_bits(7, 8)
			b.write_bits(5, 8)
		} else {
			b.write_bits(u32(c + 1), 8)
		}
	}
}

// write_codebook writes the setup header part of `cb`. If `values` is not `0`, `cb` is a lookup type 1 book of
// `values` scalars.
fn write_codebook(b &BitWriter, cb &Codebook, values int, minimum int, delta int) {
	b.write_bits(u32(0x564342), 24)
	b.write_bits(u32(cb.dims), 16)
	b.write_bits(u32(cb.entries), 24)
	b.write_flag(false)
	b.write_flag(false)
	for e in 0..cb.entries {
		b.write_bits(u32(cb.lengths[e] - 1), 5)
	}
	if values == 0 {
		b.write_bits(0, 4)
		return
	}
	b.write_bits(1, 4)
	b.write_bits(float32_pack(minimum), 32)
	b.write_bits(float32_pack(delta), 32)
	value_bits :: ilog(values - 1)
	b.write_bits(u32(value_bits - 1), 4)
	b.write_flag(false)
	for v in 0..values {
		b.write_bits(u32(v), value_bits)
	}
}

// write_f32 writes and encodes `pcm_frames` interleaved PCM frames at `src`.
pub fn (e &Encoder) write_f32(src &f32, pcm_frames int) ! {
	if e.is_finished {
		return error('ogg: write after finish')
	}
	ch :: e.channels
	for f in 0..pcm_frames {
		for c in 0..ch {
			e.input[c * c_enc_buf + e.input_len] = src[f * ch + c]
		}
		e.input_len++
		if e.input_len == c_enc_buf {
			e.encode_slot()!
		}
	}
	e.pcm_frames += i64(pcm_frames)
}

// finish finishes the stream. It encodes the buffered PCM frames and writes the last page.
pub fn (e &Encoder) finish() ! {
	if e.is_finished {
		return
	}
	e.is_finished = true
	// the last block is centered at or after the last PCM frame
	slots :: (e.pcm_frames + i64(c_enc_hop - 1)) / i64(c_enc_hop) + 1
	for e.slots < slots {
		for c in 0..e.channels {
			for i in e.input_len..c_enc_buf {
				e.input[c * c_enc_buf + i] = 0.0
			}
		}
		e.input_len = c_enc_buf
		e.encode_slot()!
	}
	e.pages.add_packet(e.w, e.held.data, e.held.len, e.pcm_frames, true)!
	e.write_bitrate()
}

// write_bitrate writes the identification header again with the average bitrate if `e.w` can seek.
fn (e &Encoder) write_bitrate() {
	end :: i64(e.w.tell())
	if e.pcm_frames == 0 || end <= e.audio_pos {
		return
	}
	bitrate :: (end - e.audio_pos) * 8 * i64(e.sample_rate) / e.pcm_frames
	pages := PageWriter{
		serial: c_enc_serial
		body:   []u8{cap: 64, @allocator: e.arena.allocator()}
	}
	e.w.seek(u64(e.start_pos)) or { return }
	e.write_id_header(&pages, int(bitrate)) or { return }
	e.w.seek(u64(end)) or { return }
}

// encode_slot encodes the long block at the start of the input or the short blocks in its place.
fn (e &Encoder) encode_slot() ! {
	// input starts half a long block before the center of the slot
	is_last :: e.is_finished && e.slots + 2 > (e.pcm_frames + i64(c_enc_hop - 1)) / i64(c_enc_hop) + 1
	next_short :: !is_last && e.has_transient()
	center :: e.slots * i64(c_enc_hop)
	if e.is_short {
		// short block centers
		for j in 0..c_enc_shorts {
			offset :: c_enc_short / 2 * j - c_enc_hop / 2 + c_enc_short / 4
			e.encode_block(&e.short, c_enc_hop + offset - c_enc_short / 2, true, true, center + i64(offset))!
		}
	} else {
		e.encode_block(&e.long, 0, !e.was_short, !next_short, center)!
	}
	for c in 0..e.channels {
		src := &e.input[c * c_enc_buf]
		for i in c_enc_hop..c_enc_buf {
			src[i - c_enc_hop] = src[i]
		}
	}
	e.input_len = c_enc_buf - c_enc_hop
	e.was_short = e.is_short
	e.is_short = next_short
	e.slots++
}

// has_transient returns `true` if the input of the next slot has an attack that needs short blocks.
fn (e &Encoder) has_transient() bool {
	// high passed energy of the chunks from half a slot before the current center to the end of the next slot
	chunks :: 2 * c_enc_hop / c_enc_chunk
	energy := [16]f64{}
	first :: c_enc_hop / 2
	for j in 0..chunks {
		sum := 0.0
		for c in 0..e.channels {
			src :: &e.input[c * c_enc_buf]
			for i in first + c_enc_chunk * j..first + c_enc_chunk * (j + 1) {
				d :: f64(src[i]) - f64(src[i - 1])
				sum += d * d
			}
		}
		energy[j] = sum
	}
	for j in chunks / 2..chunks {
		before := 0.0
		for k in j - chunks / 2..j {
			if energy[k] > before {
				before = energy[k]
			}
		}
		if energy[j] > c_enc_attack * before + c_enc_attack_min * f64(e.channels) {
			return true
		}
	}
	return false
}

// encode_block encodes the block of `bs` at input sample `start` as the packet ending at `granule`.
fn (e &Encoder) encode_block(bs &EncBlock, start int, prev_long bool, next_long bool, granule i64) ! {
	ch :: e.channels
	half :: bs.half
	t := &e.time_buf[0]
	for c in 0..ch {
		src :: &e.input[c * c_enc_buf + start]
		for i in 0..bs.n {
			t[i] = src[i]
		}
		e.apply_window(bs, t, prev_long, next_long)
		bs.mdct.forward(t, &e.spectrum[c * c_enc_hop])
	}
	if ch == 2 && bs.stereo_from < half {
		// point stereo: both channels get the energy of the two above `stereo_from`
		left := &e.spectrum[0]
		right := &e.spectrum[c_enc_hop]
		for i in bs.stereo_from..half {
			l :: f64(left[i])
			r :: f64(right[i])
			amp := f32(math.sqrt((l * l + r * r) / 2.0))
			if l + r < 0.0 {
				amp = -amp
			}
			left[i] = amp
			right[i] = amp
		}
	}
	for c in 0..ch {
		e.fit_floor(bs, c)
	}
	if ch == 2 && bs.stereo_from < half {
		fl :: &bs.floor
		for i in 0..fl.values {
			if fl.xs[i] >= bs.stereo_from {
				e.desired[c_floor1_max_values + i] = e.desired[i]
			}
		}
	}
	for c in 0..ch {
		e.quantize_channel(bs, c)
	}
	if ch == 2 && bs.stereo_from < half && e.floor_used[0] && e.floor_used[1] {
		for i in bs.stereo_from..half {
			e.quant[c_enc_hop + i] = e.quant[i]
		}
	}
	if ch == 2 && (e.floor_used[0] || e.floor_used[1]) {
		left := &e.quant[0]
		right := &e.quant[c_enc_hop]
		for i in 0..half {
			l :: left[i]
			r :: right[i]
			al :: if l < 0 { -l } else { l }
			ar :: if r < 0 { -r } else { r }
			if al > ar {
				left[i] = l
				right[i] = if l > 0 { l - r } else { r - l }
			} else {
				left[i] = r
				right[i] = if r > 0 { l - r } else { r - l }
			}
		}
	}
	b := &e.bits
	b.reset()
	b.write_flag(false)
	b.write_bits(u32(bs.mode), 1)
	if bs.mode == 1 {
		b.write_flag(prev_long)
		b.write_flag(next_long)
	}
	any_used := false
	for c in 0..ch {
		b.write_flag(e.floor_used[c])
		if !e.floor_used[c] {
			continue
		}
		any_used = true
		vals :: &e.floor_vals[c * c_floor1_max_values]
		b.write_bits(u32(vals[0]), 7)
		b.write_bits(u32(vals[1]), 7)
		for i in 2..bs.floor.values {
			e.books[0].write_entry(b, vals[i])
		}
	}
	if any_used {
		for i in 0..half {
			for c in 0..ch {
				e.residue[i * ch + c] = e.quant[c * c_enc_hop + i]
			}
		}
		e.write_residue(half * ch)
	}
	b.flush_bits()
	if e.has_held {
		e.pages.add_packet(e.w, e.held.data, e.held.len, e.held_granule, false)!
	}
	e.held.clear()
	for v in b.buf {
		e.held << v
	}
	e.held_granule = granule
	e.has_held = true
}

// apply_window applies the window of a block between blocks of the given sizes to the `bs.n` samples at `t`.
fn (e &Encoder) apply_window(bs &EncBlock, t &f32, prev_long bool, next_long bool) {
	n :: bs.n
	short_quarter :: c_enc_short / 4
	left_start := 0
	left_end := n / 2
	left_slope := &bs.slope[0]
	if bs.mode == 1 && !prev_long {
		left_start = n / 4 - short_quarter
		left_end = n / 4 + short_quarter
		left_slope = &e.short.slope[0]
	}
	right_start := n / 2
	right_end := n
	right_slope := &bs.slope[0]
	if bs.mode == 1 && !next_long {
		right_start = n * 3 / 4 - short_quarter
		right_end = n * 3 / 4 + short_quarter
		right_slope = &e.short.slope[0]
	}
	for i in 0..left_start {
		t[i] = 0.0
	}
	for i in left_start..left_end {
		t[i] = t[i] * left_slope[i - left_start]
	}
	right_len :: right_end - right_start
	for i in right_start..right_end {
		t[i] = t[i] * right_slope[right_len - 1 - (i - right_start)]
	}
	for i in right_end..n {
		t[i] = 0.0
	}
}

// floor_value returns the floor 1 value whose amplitude is at most `amp`.
fn floor_value(amp f64) int {
	if amp <= 1.0649863e-07 {
		return 0
	}
	step :: -math.log(1.0649863e-07) / 255.0
	y :: int(math.floor((math.log(amp) / step + 255.0) / 2.0))
	return if y < 0 {
		0
	} else if y >= c_enc_range {
		c_enc_range - 1
	} else {
		y
	}
}

// fit_floor sets desired floor posts of channel `c` to the masking threshold of its spectrum.
fn (e &Encoder) fit_floor(bs &EncBlock, c int) {
	half :: bs.half
	spec :: &e.spectrum[c * c_enc_hop]
	// prefix sums of the power and its log for the tonality of any bin range
	e.power_sum[0] = 0.0
	e.log_sum[0] = 0.0
	for i in 0..half {
		p :: f64(spec[i]) * f64(spec[i]) + 1e-20
		e.power_sum[i + 1] = e.power_sum[i] + p
		e.log_sum[i + 1] = e.log_sum[i] + math.log(p)
	}
	reach :: bs.tonal_reach
	for b in 0..bs.bands {
		lo :: bs.band_start[b]
		hi :: bs.band_start[b + 1]
		mid :: (lo + hi) / 2
		from := if mid - reach > 0 { mid - reach } else { 0 }
		if lo < from {
			from = lo
		}
		to := if mid + reach < half { mid + reach } else { half }
		if hi > to {
			to = hi
		}
		count :: f64(to - from)
		// the spectral flatness in dB is near -5.5 for noise and far below for tones
		mean_log :: (e.log_sum[to] - e.log_sum[from]) / count
		log_mean :: math.log((e.power_sum[to] - e.power_sum[from]) / count)
		flat_db :: 4.3429448 * (mean_log - log_mean)
		tonality := (-flat_db - 6.0) / 15.0
		if tonality < 0.0 {
			tonality = 0.0
		} else if tonality > 1.0 {
			tonality = 1.0
		}
		offset_db :: tonality * bs.tone_db[b] + (1.0 - tonality) * c_enc_noise_offset
		e.band_mask[b] = (e.power_sum[hi] - e.power_sum[lo]) * math.exp(-offset_db * 0.23025851)
	}
	// spreading of the maskers to their neighbor bands
	for b in 0..bs.bands {
		e.spread_up[b] = e.band_mask[b] + if b > 0 { e.spread_up[b - 1] * bs.decay_up[b] } else { 0.0 }
	}
	for b := bs.bands - 1; b >= 0; b-- {
		below :: if b + 1 < bs.bands { e.spread_down[b + 1] * bs.decay_down[b] } else { 0.0 }
		e.spread_down[b] = e.band_mask[b] + below
	}
	fl :: &bs.floor
	desired := &e.desired[c * c_floor1_max_values]
	for k in 0..fl.values {
		post :: fl.sorted[k]
		x :: fl.xs[post]
		// least allowed noise of the bins nearer to the post than to its neighbors
		lo :: if k > 0 { (fl.xs[fl.sorted[k - 1]] + x + 1) / 2 } else { 0 }
		hi :: if k + 1 < fl.values { (x + fl.xs[fl.sorted[k + 1]] + 1) / 2 } else { half }
		allowed := 1e30
		for i in lo..hi {
			band :: bs.band_of[i]
			mask :: (e.spread_up[band] + e.spread_down[band] - e.band_mask[band]) * bs.bin_share[band]
			level :: if mask > bs.ath[band] { mask } else { bs.ath[band] }
			if level < allowed {
				allowed = level
			}
		}
		// floor between the neighbor posts keeps the residue values in range
		from :: if k > 0 { fl.xs[fl.sorted[k - 1]] } else { 0 }
		to :: if k + 1 < fl.values { fl.xs[fl.sorted[k + 1]] } else { half }
		peak := f32(0.0)
		for i in from..to {
			if spec[i] > peak {
				peak = spec[i]
			} else if -spec[i] > peak {
				peak = -spec[i]
			}
		}
		least :: floor_value(f64(peak) / c_enc_peak_ratio) + 1
		value :: floor_value(math.sqrt(allowed * e.noise_gain))
		desired[post] = if value >= least { value } else if least < c_enc_range { least } else { c_enc_range - 1 }
	}
}

// quantize_channel quantizes channel `c`.
fn (e &Encoder) quantize_channel(bs &EncBlock, c int) {
	half :: bs.half
	spec :: &e.spectrum[c * c_enc_hop]
	quant := &e.quant[c * c_enc_hop]
	fl := &bs.floor
	desired :: &e.desired[c * c_floor1_max_values]
	vals := &e.floor_vals[c * c_floor1_max_values]
	final_y := &e.final_y[0]
	vals[0] = desired[0]
	vals[1] = desired[1]
	final_y[0] = desired[0]
	final_y[1] = desired[1]
	for i in 2..fl.values {
		low :: fl.low[i]
		high :: fl.high[i]
		predicted :: render_point(fl.xs[low], final_y[low], fl.xs[high], final_y[high], fl.xs[i])
		diff :: desired[i] - predicted
		// post close to the line of its neighbors costs least as the line
		if diff >= -1 && diff <= 0 {
			vals[i] = 0
			final_y[i] = predicted
			continue
		}
		final_y[i] = desired[i]
		high_room :: c_enc_range - predicted
		low_room :: predicted
		room :: if high_room < low_room { high_room * 2 } else { low_room * 2 }
		vals[i] = if diff > 0 {
			if 2 * diff < room {
				2 * diff
			} else {
				diff + low_room
			}
		} else {
			if -2 * diff - 1 < room {
				-2 * diff - 1
			} else {
				-diff + high_room - 1
			}
		}
	}
	for i in 0..half {
		e.curve[i] = 1.0
	}
	fl.floor1_final(vals, final_y, &e.step2[0])
	fl.floor1_apply(final_y, &e.step2[0], &e.curve[0], half)
	any_nonzero := false
	for i in 0..half {
		x :: f64(spec[i]) / f64(e.curve[i])
		q := if x < 0.0 { -int(-x + c_enc_deadzone) } else { int(x + c_enc_deadzone) }
		if q > c_enc_max_q {
			q = c_enc_max_q
		} else if q < -c_enc_max_q {
			q = -c_enc_max_q
		}
		quant[i] = q
		if q != 0 {
			any_nonzero = true
		}
	}
	e.floor_used[c] = any_nonzero
}

// write_residue writes the `size` interleaved residue values as residue partitions.
fn (e &Encoder) write_residue(size int) {
	parts :: size / c_enc_part_size
	for p in 0..parts {
		peak := 0
		for i in p * c_enc_part_size..(p + 1) * c_enc_part_size {
			a :: if e.residue[i] < 0 { -e.residue[i] } else { e.residue[i] }
			if a > peak {
				peak = a
			}
		}
		cls := 0
		for cls < c_enc_classes - 1 && c_enc_class_max[cls] < peak {
			cls++
		}
		e.part_classes[p] = cls
	}
	for pass in 0..2 {
		part := 0
		for part < parts {
			if pass == 0 {
				next :: if part + 1 < parts { e.part_classes[part + 1] } else { 0 }
				e.books[1].write_entry(&e.bits, e.part_classes[part] * c_enc_classes + next)
			}
			for _ in 0..2 {
				if part >= parts {
					break
				}
				e.write_partition(part, pass)
				part++
			}
		}
	}
}

// write_partition writes the values of partition `part` coded in `pass`.
fn (e &Encoder) write_partition(part int, pass int) {
	cls :: e.part_classes[part]
	if cls == 0 || (pass == 1 && cls != 6) {
		return
	}
	book :: if cls == 6 && pass == 0 {
		7
	} else if cls == 6 {
		5
	} else {
		cls + 1
	}
	dims :: c_enc_vq_dims[book - 2]
	values :: c_enc_vq_values[book - 2]
	half :: (values - 1) / 2
	base :: part * c_enc_part_size
	for i := 0; i < c_enc_part_size; i += dims {
		entry := 0
		mult := 1
		for k in 0..dims {
			v := e.residue[base + i + k]
			if cls == 6 {
				coarse := if v < 0 { -((-v + 8) / 16) } else { (v + 8) / 16 }
				if coarse > 15 {
					coarse = 15
				} else if coarse < -15 {
					coarse = -15
				}
				v = if pass == 0 { coarse } else { v - 16 * coarse }
			}
			entry += (v + half) * mult
			mult *= values
		}
		e.books[book].write_entry(&e.bits, entry)
	}
}

// free frees `e` and all its buffers.
// NOTE: free does NOT write the last page, unlike `finish`.
pub fn (e &Encoder) free() {
	alloc :: e.alloc
	e.arena.free()
	alloc.free(e)
}
