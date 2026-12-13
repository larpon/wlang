// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math
$import io

c_floor1_max_values :: 256 // max posts of a floor 1
c_floor1_ranges :: [4]int{256, 128, 86, 64}
c_inverse_db :: $run make_inverse_db_table()
c_last_granule_window :: i64(65536) // bytes searched at the end for the last granule position
c_bisect_min :: i64(65536) // bytes left at which seek bisection changes to a linear page scan

// make_inverse_db_table returns the floor 1 amplitudes of the 256 floor values.
fn make_inverse_db_table() [256]f32 {
	table := [256]f32{}
	// a geometric series from 1.0649863e-07 to 1.0
	step :: -math.log(1.0649863e-07) / 255.0
	for i in 0..256 {
		table[i] = f32(math.exp(f64(i - 255) * step))
	}
	return table
}

struct Floor {
	kind            int
	order           int
	rate            int
	bark_map_size   int
	amp_bits        int
	amp_offset      int
	book_count      int
	books           [16]int
	partitions      int
	partition_class [32]int
	class_dims      [16]int
	class_subs      [16]int
	class_master    [16]int
	subclass_books  [128]int
	multiplier      int
	values          int
	xs              [256]int
	sorted          [256]int
	low             [256]int
	high            [256]int
}

struct Residue {
	kind            int
	begin           int
	end             int
	part_size       int
	classifications int
	classbook       int
	books           [512]int // book of class `c` in pass `p` at `c * 8 + p`, or `-1` if none
}

struct Mapping {
	submaps        int
	coupling_steps int
	magnitude      [256]int
	angle          [256]int
	mux            [256]int
	submap_floor   [16]int
	submap_residue [16]int
}

struct Mode {
	blockflag int
	mapping   int
}

pub struct Decoder {
	r                 &io.Reader
	alloc             mem.Allocator
	arena             mem.Arena
	// pages and packets
	serial            u32
	page_head         [282]u8
	page_body         []u8
	scan_buf          []u8
	page_flags        int
	page_granule      i64
	page_serial       u32
	page_seg_count    int
	page_off          i64
	page_end          i64
	seg_index         int
	body_pos          int
	last_complete_seg int
	packet            []u8
	packet_len        int
	in_packet         bool
	drop_fragment     bool
	packet_granule    i64
	packet_eos        bool
	at_stream_start   bool
	data_start        i64
	// headers
	channels          int
	sample_rate       int
	bitrate           int
	blocksizes        [2]int
	books             []Codebook
	floors            []Floor
	residues          []Residue
	mappings          []Mapping
	modes             []Mode
	mode_bits         int
	mdct_short        MDCT
	mdct_long         MDCT
	slope_short       []f32
	slope_long        []f32
	// buffers of one packet
	spectrum          []f32
	time_buf          []f32
	prev              []f32
	out               []f32
	interleaved       []f32
	classes           []int
	floor_y           []int
	floor_final       []int
	floor_step2       []bool
	floor0_coeffs     []f32
	floor0_amp        []int
	floor_used        []bool
	nonzero           []bool
	res_ids           []int
	res_dnd           []bool
	one_id            [1]int
	one_dnd           [1]bool
	// position
	pcm_frames        i64
	prev_n            int
	has_prev          bool
	pos_known         bool
	cur_pos           i64
	discard_until     i64
	read_pos          i64
	pcm_start         int
	pcm_end           int
	is_overshoot      bool
}

// new_decoder reads the headers of the Ogg Vorbis stream of `r` and returns a decoder allocated with `a`.
pub fn new_decoder(r &io.Reader, a mem.Allocator) !&Decoder {
	alloc :: __pick_allocator(a, context.@allocator)
	d := &Decoder{
		r:          r
		alloc:      alloc
		pcm_frames: -1
		@allocator: alloc
	}
	d.arena = mem.make_arena(cap: 262144, grow: true, allocator: alloc)
	d.read_headers() or {
		d.free()
		return err
	}
	return d
}

fn (d &Decoder) read_headers() ! {
	aa :: d.arena.allocator()
	d.page_body = []u8{len: c_page_body_max, @allocator: aa}
	d.scan_buf = []u8{len: c_scan_len, @allocator: aa}
	d.packet = []u8{len: c_page_body_max, @allocator: aa}
	if d.load_page() != 1 || d.page_flags & c_flag_bos == 0 {
		return error('ogg: no Ogg page at start')
	}
	d.serial = d.page_serial
	if !d.next_packet() {
		return error('ogg: missing identification header')
	}
	d.read_identification()!
	if !d.next_packet() || d.packet_len < 7 || d.packet[0] != 3 {
		return error('ogg: missing comment header')
	}
	if !d.next_packet() || d.packet_len < 7 || d.packet[0] != 5 {
		return error('ogg: missing setup header')
	}
	b := BitReader{
		data: d.packet.data
		len:  d.packet_len
	}
	b.read_bits(32)
	b.read_bits(24)
	d.read_setup(&b)!
	d.data_start = d.page_end
	d.allocate_buffers()
	size :: (if d.r.has_size() { i64(d.r.size()) } else { i64(-1) })
	if size > 0 {
		d.pcm_frames = d.find_last_granule(size)
	}
	d.reset_to_start()!
}

fn (d &Decoder) read_identification() ! {
	b := BitReader{
		data: d.packet.data
		len:  d.packet_len
	}
	if b.read_bits(8) != 1 || !has_vorbis_tag(d.packet.data, d.packet_len) {
		return error('ogg: not a Vorbis stream')
	}
	b.read_bits(32)
	b.read_bits(16)
	if b.read_bits(32) != 0 {
		return error('ogg: unsupported Vorbis version')
	}
	d.channels = int(b.read_bits(8))
	d.sample_rate = int(b.read_bits(32))
	b.read_bits(32)
	d.bitrate = int(i32(b.read_bits(32)))
	b.read_bits(32)
	d.blocksizes[0] = 1 << int(b.read_bits(4))
	d.blocksizes[1] = 1 << int(b.read_bits(4))
	if !b.read_flag() || b.eop || d.channels == 0 || d.sample_rate == 0 || d.blocksizes[0] < 64 || d.blocksizes[1] > 8192
		|| d.blocksizes[0] > d.blocksizes[1] {
		return error('ogg: bad identification header')
	}
	if d.bitrate < 0 {
		d.bitrate = 0
	}
}

// has_vorbis_tag returns `true` if the `n` bytes at `p` have `vorbis` after the packet type.
fn has_vorbis_tag(p &u8, n int) bool {
	tag :: 'vorbis'
	if n < 7 {
		return false
	}
	for i in 0..6 {
		if p[1 + i] != tag.at(i) {
			return false
		}
	}
	return true
}

fn (d &Decoder) read_setup(b &BitReader) ! {
	aa :: d.arena.allocator()
	book_count :: int(b.read_bits(8)) + 1
	d.books = []Codebook{cap: book_count, @allocator: aa}
	for _ in 0..book_count {
		d.books << read_codebook(b, aa)!
	}
	time_count :: int(b.read_bits(6)) + 1
	for _ in 0..time_count {
		if b.read_bits(16) != 0 {
			return error('ogg: bad time domain transform')
		}
	}
	floor_count :: int(b.read_bits(6)) + 1
	d.floors = []Floor{cap: floor_count, @allocator: aa}
	for _ in 0..floor_count {
		d.floors << d.read_floor(b)!
	}
	residue_count :: int(b.read_bits(6)) + 1
	d.residues = []Residue{cap: residue_count, @allocator: aa}
	for _ in 0..residue_count {
		d.residues << d.read_residue(b)!
	}
	mapping_count :: int(b.read_bits(6)) + 1
	d.mappings = []Mapping{cap: mapping_count, @allocator: aa}
	for _ in 0..mapping_count {
		d.mappings << d.read_mapping(b)!
	}
	mode_count :: int(b.read_bits(6)) + 1
	d.modes = []Mode{cap: mode_count, @allocator: aa}
	for _ in 0..mode_count {
		blockflag :: int(b.read_bits(1))
		window_type :: b.read_bits(16)
		transform_type :: b.read_bits(16)
		mapping :: int(b.read_bits(8))
		if window_type != 0 || transform_type != 0 || mapping >= mapping_count {
			return error('ogg: bad mode')
		}
		d.modes << Mode{
			blockflag: blockflag
			mapping:   mapping
		}
	}
	d.mode_bits = ilog(mode_count - 1)
	if !b.read_flag() || b.eop {
		return error('ogg: bad setup header')
	}
}

fn (d &Decoder) book_index(index int) !int {
	if index < 0 || index >= d.books.len {
		return error('ogg: bad codebook number ${index}'@error)
	}
	return index
}

fn (d &Decoder) read_floor(b &BitReader) !Floor {
	fl := Floor{}
	fl.kind = int(b.read_bits(16))
	if fl.kind == 0 {
		fl.order = int(b.read_bits(8))
		fl.rate = int(b.read_bits(16))
		fl.bark_map_size = int(b.read_bits(16))
		fl.amp_bits = int(b.read_bits(6))
		fl.amp_offset = int(b.read_bits(8))
		fl.book_count = int(b.read_bits(4)) + 1
		for i in 0..fl.book_count {
			fl.books[i] = d.book_index(int(b.read_bits(8)))!
		}
		if fl.order < 1 || fl.rate == 0 || fl.bark_map_size == 0 {
			return error('ogg: bad floor 0')
		}
		return fl
	}
	if fl.kind != 1 {
		return error('ogg: unknown floor type ${fl.kind}'@error)
	}
	fl.partitions = int(b.read_bits(5))
	max_class := -1
	for i in 0..fl.partitions {
		fl.partition_class[i] = int(b.read_bits(4))
		if fl.partition_class[i] > max_class {
			max_class = fl.partition_class[i]
		}
	}
	for c in 0..max_class + 1 {
		fl.class_dims[c] = int(b.read_bits(3)) + 1
		fl.class_subs[c] = int(b.read_bits(2))
		if fl.class_subs[c] > 0 {
			fl.class_master[c] = d.book_index(int(b.read_bits(8)))!
		}
		for j in 0..1 << fl.class_subs[c] {
			book :: int(b.read_bits(8)) - 1
			fl.subclass_books[c * 8 + j] = if book < 0 { -1 } else { d.book_index(book)! }
		}
	}
	fl.multiplier = int(b.read_bits(2)) + 1
	range_bits :: int(b.read_bits(4))
	fl.xs[0] = 0
	fl.xs[1] = 1 << range_bits
	fl.values = 2
	for i in 0..fl.partitions {
		cls :: fl.partition_class[i]
		for _ in 0..fl.class_dims[cls] {
			if fl.values >= c_floor1_max_values {
				return error('ogg: too many floor 1 posts')
			}
			fl.xs[fl.values] = int(b.read_bits(range_bits))
			fl.values++
		}
	}
	fl.prepare_floor1()
	return fl
}

fn (fl &Floor) prepare_floor1() {
	for i in 0..fl.values {
		fl.sorted[i] = i
	}
	for i in 1..fl.values {
		j := i
		for j > 0 && fl.xs[fl.sorted[j - 1]] > fl.xs[fl.sorted[j]] {
			t :: fl.sorted[j]
			fl.sorted[j] = fl.sorted[j - 1]
			fl.sorted[j - 1] = t
			j--
		}
	}
	for i in 2..fl.values {
		low := 0
		high := 1
		for j in 0..i {
			if fl.xs[j] < fl.xs[i] && fl.xs[j] > fl.xs[low] {
				low = j
			}
			if fl.xs[j] > fl.xs[i] && fl.xs[j] < fl.xs[high] {
				high = j
			}
		}
		fl.low[i] = low
		fl.high[i] = high
	}
}

fn (d &Decoder) read_residue(b &BitReader) !Residue {
	res := Residue{}
	res.kind = int(b.read_bits(16))
	if res.kind > 2 {
		return error('ogg: unknown residue type ${res.kind}'@error)
	}
	res.begin = int(b.read_bits(24))
	res.end = int(b.read_bits(24))
	res.part_size = int(b.read_bits(24)) + 1
	res.classifications = int(b.read_bits(6)) + 1
	res.classbook = d.book_index(int(b.read_bits(8)))!
	cascade := [64]int{}
	for c in 0..res.classifications {
		low :: int(b.read_bits(3))
		high :: if b.read_flag() { int(b.read_bits(5)) } else { 0 }
		cascade[c] = high * 8 + low
	}
	for c in 0..res.classifications {
		for p in 0..8 {
			res.books[c * 8 + p] = if cascade[c] & (1 << p) != 0 {
				d.book_index(int(b.read_bits(8)))!
			} else {
				-1
			}
		}
	}
	for c in 0..res.classifications {
		for p in 0..8 {
			book :: res.books[c * 8 + p]
			if book >= 0 && d.books[book].values.len == 0 {
				return error('ogg: residue book without vector values')
			}
		}
	}
	if d.books[res.classbook].dims == 0 {
		return error('ogg: bad residue classification book')
	}
	return res
}

fn (d &Decoder) read_mapping(b &BitReader) !Mapping {
	if b.read_bits(16) != 0 {
		return error('ogg: unknown mapping type')
	}
	mp := Mapping{}
	mp.submaps = if b.read_flag() { int(b.read_bits(4)) + 1 } else { 1 }
	if b.read_flag() {
		mp.coupling_steps = int(b.read_bits(8)) + 1
		bits :: ilog(d.channels - 1)
		for s in 0..mp.coupling_steps {
			mp.magnitude[s] = int(b.read_bits(bits))
			mp.angle[s] = int(b.read_bits(bits))
			if mp.magnitude[s] == mp.angle[s] || mp.magnitude[s] >= d.channels || mp.angle[s] >= d.channels {
				return error('ogg: bad channel coupling')
			}
		}
	}
	if b.read_bits(2) != 0 {
		return error('ogg: bad mapping')
	}
	if mp.submaps > 1 {
		for ch in 0..d.channels {
			mp.mux[ch] = int(b.read_bits(4))
			if mp.mux[ch] >= mp.submaps {
				return error('ogg: bad mapping submap')
			}
		}
	}
	for s in 0..mp.submaps {
		b.read_bits(8)
		mp.submap_floor[s] = int(b.read_bits(8))
		mp.submap_residue[s] = int(b.read_bits(8))
		if mp.submap_floor[s] >= d.floors.len || mp.submap_residue[s] >= d.residues.len {
			return error('ogg: bad mapping submap')
		}
	}
	return mp
}

// make_slope returns the rising half of the Vorbis window of a slope of `len` samples.
fn make_slope(len int, a mem.Allocator) []f32 {
	slope := []f32{len: len, @allocator: a}
	for i in 0..len {
		s :: math.sin((f64(i) + 0.5) / f64(len) * math.pi / 2.0)
		slope[i] = f32(math.sin(math.pi / 2.0 * s * s))
	}
	return slope
}

fn (d &Decoder) allocate_buffers() {
	aa :: d.arena.allocator()
	ch :: d.channels
	half :: d.blocksizes[1] / 2
	d.mdct_short = make_mdct(d.blocksizes[0], aa)
	d.mdct_long = make_mdct(d.blocksizes[1], aa)
	d.slope_short = make_slope(d.blocksizes[0] / 2, aa)
	d.slope_long = make_slope(half, aa)
	d.spectrum = []f32{len: ch * half, @allocator: aa}
	d.time_buf = []f32{len: d.blocksizes[1], @allocator: aa}
	d.prev = []f32{len: ch * half, @allocator: aa}
	d.out = []f32{len: ch * half, @allocator: aa}
	d.interleaved = []f32{len: ch * half, @allocator: aa}
	classes_len := 0
	for res in d.residues {
		size :: if res.kind == 2 { half * ch } else { half }
		vectors :: if res.kind == 2 { 1 } else { ch }
		begin :: if res.begin < size { res.begin } else { size }
		end :: if res.end < size { res.end } else { size }
		parts :: if end > begin { (end - begin) / res.part_size } else { 0 }
		need :: vectors * (parts + d.books[res.classbook].dims)
		if need > classes_len {
			classes_len = need
		}
	}
	d.classes = []int{len: classes_len, @allocator: aa}
	d.floor_y = []int{len: ch * c_floor1_max_values, @allocator: aa}
	d.floor_final = []int{len: c_floor1_max_values, @allocator: aa}
	d.floor_step2 = []bool{len: c_floor1_max_values, @allocator: aa}
	d.floor0_coeffs = []f32{len: ch * 256, @allocator: aa}
	d.floor0_amp = []int{len: ch, @allocator: aa}
	d.floor_used = []bool{len: ch, @allocator: aa}
	d.nonzero = []bool{len: ch, @allocator: aa}
	d.res_ids = []int{len: ch, @allocator: aa}
	d.res_dnd = []bool{len: ch, @allocator: aa}
}

// find_last_granule returns the granule position of the last page of the stream, or `-1`.
fn (d &Decoder) find_last_granule(size i64) i64 {
	window := c_last_granule_window
	for {
		from := size - window
		if from < d.data_start {
			from = d.data_start
		}
		last := i64(-1)
		off := from
		for {
			at :: d.sync_page(off, size)
			if at < 0 {
				break
			}
			if d.page_serial == d.serial && d.page_granule >= 0 {
				last = d.page_granule
			}
			off = d.page_end
		}
		if last >= 0 || from == d.data_start {
			return last
		}
		window *= 2
	}
	return -1
}

fn (d &Decoder) reset_to_start() ! {
	d.reset_at(d.data_start)!
	d.at_stream_start = true
	d.pos_known = true
	d.cur_pos = 0
}

// reset_at resets `d` to the page at `offset` and sets position to unknown.
fn (d &Decoder) reset_at(offset i64) ! {
	d.r.seek(u64(offset))!
	d.seg_index = 0
	d.page_seg_count = 0
	d.packet_len = 0
	d.in_packet = false
	d.drop_fragment = false
	d.at_stream_start = false
	d.has_prev = false
	d.pos_known = false
	d.cur_pos = 0
	d.discard_until = 0
	d.read_pos = 0
	d.pcm_start = 0
	d.pcm_end = 0
	d.is_overshoot = false
}

// set_start_position sets position of the first audio page from its granule position and block sizes.
fn (d &Decoder) set_start_position() {
	d.cur_pos = 0
	if d.page_flags & c_flag_eos != 0 || d.page_granule < 0 {
		return
	}
	total := i64(0)
	prev_n := 0
	pos := 0
	seg := 0
	for seg < d.page_seg_count {
		start :: pos
		len := 0
		complete := false
		for seg < d.page_seg_count {
			lacing :: int(d.page_head[c_page_header_len + seg])
			len += lacing
			pos += lacing
			seg++
			if lacing < 255 {
				complete = true
				break
			}
		}
		if !complete {
			break
		}
		if len == 0 || d.page_body[start] & 1 != 0 {
			continue
		}
		mode :: (int(d.page_body[start]) >> 1) & ((1 << d.mode_bits) - 1)
		if mode >= d.modes.len {
			continue
		}
		n :: d.blocksizes[d.modes[mode].blockflag]
		if prev_n > 0 {
			total += i64(prev_n / 4 + n / 4)
		}
		prev_n = n
	}
	d.cur_pos = d.page_granule - total
}

// info returns the format of the stream.
pub fn (d &Decoder) info() Info {
	return Info{
		channels:    d.channels
		sample_rate: d.sample_rate
		pcm_frames:  d.pcm_frames
		bits:        0
		bitrate:     d.bitrate
	}
}

// cursor returns the position of the next PCM frame `read_f32` returns.
pub fn (d &Decoder) cursor() i64 {
	return d.read_pos
}

// read_f32 reads up to `pcm_frames` decoded interleaved PCM frames to `dst` and returns the PCM frame count, or `0` at
// end.
pub fn (d &Decoder) read_f32(dst &f32, pcm_frames int) int {
	ch :: d.channels
	stride :: d.blocksizes[1] / 2
	got := 0
	for got < pcm_frames {
		if d.pcm_start >= d.pcm_end {
			if !d.decode_next() {
				break
			}
			continue
		}
		left :: d.pcm_end - d.pcm_start
		count :: if pcm_frames - got < left { pcm_frames - got } else { left }
		for c in 0..ch {
			src :: &d.out[c * stride + d.pcm_start]
			for i in 0..count {
				dst[(got + i) * ch + c] = src[i]
			}
		}
		d.pcm_start += count
		d.read_pos += i64(count)
		got += count
	}
	return got
}

// seek seeks to PCM frame `pcm_frame`, or to the end if `pcm_frame` is past it.
pub fn (d &Decoder) seek(pcm_frame i64) ! {
	if pcm_frame < 0 {
		return error('ogg: seek to negative PCM frame ${pcm_frame}'@error)
	}
	target := pcm_frame
	if d.pcm_frames >= 0 && target > d.pcm_frames {
		target = d.pcm_frames
	}
	size :: (if d.r.has_size() { i64(d.r.size()) } else { i64(-1) })
	if size > 0 {
		page :: d.find_seek_page(target, size)
		if page >= 0 {
			d.reset_at(page)!
			if d.decode_to(target) {
				return
			}
		}
	}
	d.reset_to_start()!
	d.decode_to(target)
}

// find_seek_page returns the offset of the last page whose granule position is at most `target`, or `-1`.
fn (d &Decoder) find_seek_page(target i64, size i64) i64 {
	lo := d.data_start
	hi := size
	best := i64(-1)
	for hi - lo > c_bisect_min {
		mid :: lo + (hi - lo) / 2
		at := d.sync_page(mid, hi)
		for at >= 0 && (d.page_serial != d.serial || d.page_granule < 0) {
			at = d.sync_page(d.page_end, hi)
		}
		if at < 0 {
			hi = mid
			continue
		}
		if d.page_granule <= target {
			best = at
			lo = d.page_end
		} else {
			hi = mid
		}
	}
	off := lo
	for {
		at :: d.sync_page(off, size)
		if at < 0 {
			break
		}
		if d.page_serial == d.serial && d.page_granule >= 0 {
			if d.page_granule > target {
				break
			}
			best = at
		}
		off = d.page_end
	}
	return if best == d.data_start { i64(-1) } else { best }
}

// decode_to decodes until the PCM frame at `target` is next and returns `false` if the position got lost.
fn (d &Decoder) decode_to(target i64) bool {
	d.discard_until = target
	d.read_pos = target
	for d.pcm_start >= d.pcm_end {
		if !d.decode_next() {
			if !d.pos_known {
				return false
			}
			d.read_pos = d.cur_pos
			break
		}
		if d.is_overshoot {
			return false
		}
	}
	return true
}

// decode_next decodes the next audio packet and returns `false` at end.
fn (d &Decoder) decode_next() bool {
	for {
		if !d.next_packet() {
			return false
		}
		count := d.decode_audio_packet()
		if count < 0 {
			continue
		}
		start := d.cur_pos
		granule :: d.packet_granule
		if granule >= 0 {
			if d.packet_eos && d.pos_known {
				// the last page may end inside the last block
				if granule - start < i64(count) {
					count = if granule > start { int(granule - start) } else { 0 }
				}
			} else {
				if !d.pos_known && (d.packet_eos || granule - i64(count) > d.discard_until) {
					d.is_overshoot = true
				}
				start = granule - i64(count)
			}
			d.pos_known = true
		} else if !d.pos_known {
			count = 0
		}
		d.cur_pos = start + i64(count)
		skip := i64(0)
		if d.discard_until > start {
			skip = d.discard_until - start
			if skip > i64(count) {
				skip = i64(count)
			}
		}
		d.pcm_start = int(skip)
		d.pcm_end = count
		d.read_pos = start + skip
		return true
	}
	return false
}

// decode_audio_packet decodes `d.packet` to `d.out` and returns the PCM frame count in `d.out`, or `-1` if invalid.
fn (d &Decoder) decode_audio_packet() int {
	br := BitReader{
		data: d.packet.data
		len:  d.packet_len
	}
	if d.packet_len == 0 || br.read_flag() {
		return -1
	}
	mode_index :: int(br.read_bits(d.mode_bits))
	if br.eop || mode_index >= d.modes.len {
		return -1
	}
	blockflag :: d.modes[mode_index].blockflag
	n :: d.blocksizes[blockflag]
	half :: n / 2
	prev_long := true
	next_long := true
	if blockflag == 1 {
		prev_long = br.read_flag()
		next_long = br.read_flag()
	}
	if br.eop {
		return -1
	}
	mp := &d.mappings[d.modes[mode_index].mapping]
	stride :: d.blocksizes[1] / 2
	for ch in 0..d.channels {
		fl := &d.floors[mp.submap_floor[mp.mux[ch]]]
		d.floor_used[ch] = if fl.kind == 0 { d.decode_floor0(&br, fl, ch) } else { d.decode_floor1(&br, fl, ch) }
		d.nonzero[ch] = d.floor_used[ch]
	}
	for s in 0..mp.coupling_steps {
		if d.nonzero[mp.magnitude[s]] || d.nonzero[mp.angle[s]] {
			d.nonzero[mp.magnitude[s]] = true
			d.nonzero[mp.angle[s]] = true
		}
	}
	for i in 0..d.channels * stride {
		d.spectrum[i] = 0.0
	}
	for sm in 0..mp.submaps {
		count := 0
		for ch in 0..d.channels {
			if mp.mux[ch] == sm {
				d.res_ids[count] = ch
				d.res_dnd[count] = !d.nonzero[ch]
				count++
			}
		}
		d.decode_residue(&br, &d.residues[mp.submap_residue[sm]], half, count)
	}
	for s := mp.coupling_steps - 1; s >= 0; s-- {
		mag := &d.spectrum[mp.magnitude[s] * stride]
		ang := &d.spectrum[mp.angle[s] * stride]
		for i in 0..half {
			m :: mag[i]
			a :: ang[i]
			if m > 0.0 {
				if a > 0.0 {
					ang[i] = m - a
				} else {
					ang[i] = m
					mag[i] = m + a
				}
			} else {
				if a > 0.0 {
					ang[i] = m + a
				} else {
					ang[i] = m
					mag[i] = m - a
				}
			}
		}
	}
	for ch in 0..d.channels {
		v := &d.spectrum[ch * stride]
		if !d.floor_used[ch] {
			for i in 0..half {
				v[i] = 0.0
			}
			continue
		}
		fl := &d.floors[mp.submap_floor[mp.mux[ch]]]
		if fl.kind == 0 {
			d.apply_floor0(fl, ch, v, n)
		} else {
			fl.floor1_final(&d.floor_y[ch * c_floor1_max_values], &d.floor_final[0], &d.floor_step2[0])
			fl.floor1_apply(&d.floor_final[0], &d.floor_step2[0], v, half)
		}
	}
	mdct := if blockflag == 1 { &d.mdct_long } else { &d.mdct_short }
	count :: if d.has_prev { d.prev_n / 4 + n / 4 } else { 0 }
	t := &d.time_buf[0]
	for ch in 0..d.channels {
		mdct.inverse(&d.spectrum[ch * stride], t)
		d.apply_window(t, n, blockflag == 1, prev_long, next_long)
		prev := &d.prev[ch * stride]
		out := &d.out[ch * stride]
		if d.has_prev {
			off :: n / 4 - d.prev_n / 4
			prev_half :: d.prev_n / 2
			for i in 0..count {
				v := f32(0.0)
				if i < prev_half {
					v = prev[i]
				}
				j :: i + off
				if j >= 0 && j < n {
					v += t[j]
				}
				out[i] = v
			}
		}
		for i in 0..half {
			prev[i] = t[half + i]
		}
	}
	d.prev_n = n
	d.has_prev = true
	return count
}

// apply_window applies the window of a block to the `n` samples at `t`.
fn (d &Decoder) apply_window(t &f32, n int, is_long bool, prev_long bool, next_long bool) {
	short_quarter :: d.blocksizes[0] / 4
	left_start := 0
	left_end := n / 2
	left_slope := if is_long { &d.slope_long[0] } else { &d.slope_short[0] }
	if is_long && !prev_long {
		left_start = n / 4 - short_quarter
		left_end = n / 4 + short_quarter
		left_slope = &d.slope_short[0]
	}
	right_start := n / 2
	right_end := n
	right_slope := if is_long { &d.slope_long[0] } else { &d.slope_short[0] }
	if is_long && !next_long {
		right_start = n * 3 / 4 - short_quarter
		right_end = n * 3 / 4 + short_quarter
		right_slope = &d.slope_short[0]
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

// decode_floor1 decodes the floor 1 posts of channel `ch` and returns `false` if the floor is unused.
fn (d &Decoder) decode_floor1(br &BitReader, fl &Floor, ch int) bool {
	if !br.read_flag() {
		return false
	}
	ys := &d.floor_y[ch * c_floor1_max_values]
	range_bits :: ilog(c_floor1_ranges[fl.multiplier - 1] - 1)
	ys[0] = int(br.read_bits(range_bits))
	ys[1] = int(br.read_bits(range_bits))
	offset := 2
	for i in 0..fl.partitions {
		cls :: fl.partition_class[i]
		cdim :: fl.class_dims[cls]
		cbits :: fl.class_subs[cls]
		csub :: (1 << cbits) - 1
		cval := 0
		if cbits > 0 {
			cval = d.books[fl.class_master[cls]].decode_entry(br)
			if cval < 0 {
				return false
			}
		}
		for j in 0..cdim {
			book :: fl.subclass_books[cls * 8 + (cval & csub)]
			cval = cval >> cbits
			if book >= 0 {
				e :: d.books[book].decode_entry(br)
				if e < 0 {
					return false
				}
				ys[offset + j] = e
			} else {
				ys[offset + j] = 0
			}
		}
		offset += cdim
	}
	return !br.eop
}

// render_point returns the y of `x` on the line from `x0`,`y0` to `x1`,`y1`.
fn render_point(x0 int, y0 int, x1 int, y1 int, x int) int {
	dy :: y1 - y0
	adx :: x1 - x0
	ady :: if dy < 0 { -dy } else { dy }
	off :: ady * (x - x0) / adx
	return if dy < 0 { y0 - off } else { y0 + off }
}

// floor1_final writes the final post values of the decoded values `ys` to `final_y` and `step2`.
fn (fl &Floor) floor1_final(ys &int, final_y &int, step2 &bool) {
	range :: c_floor1_ranges[fl.multiplier - 1]
	step2[0] = true
	step2[1] = true
	final_y[0] = ys[0]
	final_y[1] = ys[1]
	for i in 2..fl.values {
		low :: fl.low[i]
		high :: fl.high[i]
		predicted :: render_point(fl.xs[low], final_y[low], fl.xs[high], final_y[high], fl.xs[i])
		val :: ys[i]
		high_room :: range - predicted
		low_room :: predicted
		room :: if high_room < low_room { high_room * 2 } else { low_room * 2 }
		if val != 0 {
			step2[low] = true
			step2[high] = true
			step2[i] = true
			if val >= room {
				final_y[i] = if high_room > low_room {
					val - low_room + predicted
				} else {
					predicted - val + high_room - 1
				}
			} else if val & 1 != 0 {
				final_y[i] = predicted - (val + 1) / 2
			} else {
				final_y[i] = predicted + val / 2
			}
		} else {
			step2[i] = false
			final_y[i] = predicted
		}
	}
}

// floor1_apply multiplies the `half` values at `v` with the floor curve of the posts `final_y`.
fn (fl &Floor) floor1_apply(final_y &int, step2 &bool, v &f32, half int) {
	lx := 0
	ly := final_y[fl.sorted[0]] * fl.multiplier
	for k in 1..fl.values {
		i :: fl.sorted[k]
		if step2[i] {
			hy :: final_y[i] * fl.multiplier
			hx :: fl.xs[i]
			render_line_mul(lx, ly, hx, hy, v, half)
			lx = hx
			ly = hy
		}
	}
	if lx < half {
		amp :: c_inverse_db[clamp_db(ly)]
		for x in lx..half {
			v[x] = v[x] * amp
		}
	}
}

fn clamp_db(y int) int {
	return if y < 0 {
		0
	} else if y > 255 {
		255
	} else {
		y
	}
}

// render_line_mul renders a line of floor values and multiplies the values at `v` below `half` in `x0..x1` including amplitudes.
fn render_line_mul(x0 int, y0 int, x1 int, y1 int, v &f32, half int) {
	dy :: y1 - y0
	adx :: x1 - x0
	if adx <= 0 {
		return
	}
	base :: dy / adx
	sy :: if dy < 0 { base - 1 } else { base + 1 }
	abs_base :: if base < 0 { -base } else { base }
	ady :: (if dy < 0 { -dy } else { dy }) - abs_base * adx
	y := y0
	err := 0
	end :: if x1 < half { x1 } else { half }
	if x0 < end {
		v[x0] = v[x0] * c_inverse_db[clamp_db(y)]
	}
	for x in x0 + 1..end {
		err += ady
		if err >= adx {
			err -= adx
			y += sy
		} else {
			y += base
		}
		v[x] = v[x] * c_inverse_db[clamp_db(y)]
	}
}

// decode_floor0 decodes the floor 0 coefficients of channel `ch` and returns `false` if the floor is unused.
fn (d &Decoder) decode_floor0(br &BitReader, fl &Floor, ch int) bool {
	amp :: int(br.read_bits(fl.amp_bits))
	if amp == 0 || br.eop {
		return false
	}
	book_number :: int(br.read_bits(ilog(fl.book_count)))
	if book_number >= fl.book_count || br.eop {
		return false
	}
	book := &d.books[fl.books[book_number]]
	if book.values.len == 0 {
		return false
	}
	coeffs := &d.floor0_coeffs[ch * 256]
	i := 0
	last := f32(0.0)
	for i < fl.order {
		e :: book.decode_entry(br)
		if e < 0 {
			return false
		}
		for k in 0..book.dims {
			if i + k < fl.order {
				coeffs[i + k] = book.values[e * book.dims + k] + last
			}
		}
		last = book.values[e * book.dims + book.dims - 1] + last
		i += book.dims
	}
	d.floor0_amp[ch] = amp
	return true
}

fn bark(x f64) f64 {
	return 13.1 * math.atan(0.00074 * x) + 2.24 * math.atan(0.0000000185 * x * x) + 0.0001 * x
}

// floor0_map returns the bark map value of spectral line `i` of a block of `n` samples.
fn floor0_map(fl &Floor, n int, i int) int {
	half :: n / 2
	scale :: f64(fl.bark_map_size) / bark(0.5 * f64(fl.rate))
	m :: int(math.floor(bark(f64(fl.rate) * f64(i) / (2.0 * f64(half))) * scale))
	return if m < fl.bark_map_size - 1 { m } else { fl.bark_map_size - 1 }
}

// apply_floor0 applies the floor 0 curve of channel `ch` to the `n / 2` values at `v`.
fn (d &Decoder) apply_floor0(fl &Floor, ch int, v &f32, n int) {
	half :: n / 2
	coeffs :: &d.floor0_coeffs[ch * 256]
	amp :: f64(d.floor0_amp[ch])
	i := 0
	for i < half {
		map_i :: floor0_map(fl, n, i)
		cos_w :: math.cos(math.pi * f64(map_i) / f64(fl.bark_map_size))
		p := 0.0
		q := 0.0
		if fl.order & 1 != 0 {
			p = 1.0 - cos_w * cos_w
			q = 0.25
		} else {
			p = (1.0 - cos_w) / 2.0
			q = (1.0 + cos_w) / 2.0
		}
		for j in 0..fl.order {
			t :: math.cos(f64(coeffs[j])) - cos_w
			if j & 1 != 0 {
				p *= 4.0 * t * t
			} else {
				q *= 4.0 * t * t
			}
		}
		level :: amp * f64(fl.amp_offset) / (f64((int(1) << fl.amp_bits) - 1) * math.sqrt(p + q))
		value :: f32(math.exp(0.11512925 * (level - f64(fl.amp_offset))))
		for i < half && floor0_map(fl, n, i) == map_i {
			v[i] = v[i] * value
			i++
		}
	}
}

// decode_residue decodes the residue vectors of the `count` channels in `d.res_ids` to `d.spectrum`.
fn (d &Decoder) decode_residue(br &BitReader, res &Residue, half int, count int) {
	stride :: d.blocksizes[1] / 2
	if res.kind != 2 {
		d.decode_partitions(br, res, &d.spectrum[0], half, &d.res_ids[0], &d.res_dnd[0], count)
		return
	}
	any_decoded := false
	for j in 0..count {
		if !d.res_dnd[j] {
			any_decoded = true
		}
	}
	if !any_decoded {
		return
	}
	size :: half * count
	for i in 0..size {
		d.interleaved[i] = 0.0
	}
	d.decode_partitions(br, res, &d.interleaved[0], size, &d.one_id[0], &d.one_dnd[0], 1)
	for j in 0..count {
		v := &d.spectrum[d.res_ids[j] * stride]
		for i in 0..half {
			v[i] = d.interleaved[i * count + j]
		}
	}
}

// decode_partitions decodes the residue partitions of `count` vectors of `size` values and adds them at `base` + `ids[j]` half blocks.
fn (d &Decoder) decode_partitions(br &BitReader, res &Residue, base &f32, size int, ids &int, dnd &bool, count int) {
	begin :: if res.begin < size { res.begin } else { size }
	end :: if res.end < size { res.end } else { size }
	if end <= begin {
		return
	}
	stride :: d.blocksizes[1] / 2
	parts :: (end - begin) / res.part_size
	classbook := &d.books[res.classbook]
	words :: classbook.dims
	class_stride :: parts + words
	for pass in 0..8 {
		part := 0
		for part < parts {
			if pass == 0 {
				for j in 0..count {
					if dnd[j] {
						continue
					}
					temp := classbook.decode_entry(br)
					if temp < 0 {
						return
					}
					for i := words - 1; i >= 0; i-- {
						d.classes[j * class_stride + i + part] = temp % res.classifications
						temp /= res.classifications
					}
				}
			}
			for _ in 0..words {
				if part >= parts {
					break
				}
				for j in 0..count {
					if dnd[j] {
						continue
					}
					book :: res.books[d.classes[j * class_stride + part] * 8 + pass]
					if book >= 0 {
						v :: &base[ids[j] * stride]
						if !decode_partition(br, &d.books[book], v, begin + part * res.part_size, res.part_size, res.kind == 0) {
							return
						}
					}
				}
				part++
			}
		}
	}
}

// decode_partition decodes one partition of `size` values and adds it at `v` + `offset`.
fn decode_partition(br &BitReader, book &Codebook, v &f32, offset int, size int, is_strided bool) bool {
	dims :: book.dims
	if is_strided {
		step :: size / dims
		for j in 0..step {
			e :: book.decode_entry(br)
			if e < 0 {
				return false
			}
			for k in 0..dims {
				v[offset + j + k * step] += book.values[e * dims + k]
			}
		}
		return true
	}
	i := 0
	for i < size {
		e :: book.decode_entry(br)
		if e < 0 {
			return false
		}
		for k in 0..dims {
			if i < size {
				v[offset + i] += book.values[e * dims + k]
			}
			i++
		}
	}
	return true
}

// free frees `d` and all its buffers.
pub fn (d &Decoder) free() {
	alloc :: d.alloc
	d.arena.free()
	alloc.free(d)
}
