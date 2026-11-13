// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub struct DataSourceVTable {
	read_   fn (obj &void, dst &f32, pcm_frames int) int
	seek_   fn (obj &void, pcm_frame i64) bool
	format_ fn (obj &void) DataFormat
	cursor_ fn (obj &void) i64
	length_ fn (obj &void) i64 // `-1` if unknown or infinite
	busy_   fn (obj &void) bool = nil // `true` while frames are still loading
}

pub struct ReadResult {
	pcm_frames int
	looped     bool // read wrapped to loop point
	at_end     bool // source or chain ended
}

// DataSource is a seekable source of interleaved `f32` frames.
// Decoders, audio buffers, streams, generators and custom sources can all be a `DataSource`.
pub struct DataSource {
	obj         &void
	vtable      DataSourceVTable
	range_begin i64
	range_end   i64 = -1 // `-1` == end of source
	loop_begin  i64
	loop_end    i64 = -1 // `-1` == end of range
	looping     bool
	next        &DataSource // next data source to play (if not looping)
	current     &DataSource // source of the chain that is read now. `nil` if this is the source
}

// make_data_source returns a data source of `obj` and its `vtable`.
pub fn make_data_source(obj &void, vtable DataSourceVTable) DataSource {
	return DataSource{
		obj:     obj
		vtable:  vtable
		next:    nil
		current: nil
	}
}

// format returns `.f32` as the format of `ds`.
pub fn (ds &DataSource) format() DataFormat {
	return ds.vtable.format_(ds.obj)
}

// cursor returns frame position of `ds` relative to the start of the source.
pub fn (ds &DataSource) cursor() i64 {
	return ds.vtable.cursor_(ds.obj)
}

// length returns frame count of `ds`, or `-1` if unknown or infinite.
pub fn (ds &DataSource) length() i64 {
	return ds.vtable.length_(ds.obj)
}

// seek seeks `ds` to `pcm_frame` relative to the start of source. Chains are restarted.
pub fn (ds &DataSource) seek(pcm_frame i64) ! {
	ds.current = nil
	if !ds.vtable.seek_(ds.obj, pcm_frame) {
		return error('audio: seek to frame ${pcm_frame} failed'@error)
	}
}

// set_range sets playback range to `begin`..`end`. `end` == `-1` means end of source.
pub fn (ds &DataSource) set_range(begin i64, end i64) ! {
	if begin < 0 || (end >= 0 && end < begin) {
		return error('audio: invalid range ${begin}..${end}'@error)
	}
	ds.range_begin = begin
	ds.range_end = end
	cursor :: ds.cursor()
	if cursor < begin || (end >= 0 && cursor > end) {
		ds.seek(begin)!
	}
}

// set_loop_points sets loop points so looping wraps from `end` to `begin`. `end` == `-1` means end of source.
pub fn (ds &DataSource) set_loop_points(begin i64, end i64) ! {
	if begin < 0 || (end >= 0 && end < begin) {
		return error('audio: invalid loop points ${begin}..${end}'@error)
	}
	ds.loop_begin = begin
	ds.loop_end = end
}

// set_looping sets whether `ds` loops.
pub fn (ds &DataSource) set_looping(looping bool) {
	ds.looping = looping
}

// set_next sets `next` as the next source in the chain of `ds`. It plays after `ds` ends.
pub fn (ds &DataSource) set_next(next &DataSource) {
	ds.next = next
}

// end_pcm_frame returns the frame `ds` stops or wraps at, or `-1` if it is the end of the source.
fn (ds &DataSource) end_pcm_frame() i64 {
	if ds.looping && ds.loop_end >= 0 {
		return if ds.range_end >= 0 && ds.range_end < ds.loop_end { ds.range_end } else { ds.loop_end }
	}
	return ds.range_end
}

// read reads up to `pcm_frames` frames into `dst` and returns a `ReadResult`. loops will wrap.
// read will continue with the `next` sources of the chain if set.
pub fn (ds &DataSource) read(dst &f32, pcm_frames int) ReadResult {
	result := ReadResult{}
	empty_loops := 0
	for result.pcm_frames < pcm_frames {
		src := if ds.current == nil { ds } else { ds.current }
		channels :: src.format().channels
		want := pcm_frames - result.pcm_frames
		end :: src.end_pcm_frame()
		if end >= 0 {
			left :: end - src.cursor()
			if left < i64(want) {
				want = if left < 0 { 0 } else { int(left) }
			}
		}
		got := 0
		if want > 0 {
			got = src.vtable.read_(src.obj, &dst[result.pcm_frames * channels], want)
		}
		result.pcm_frames += got
		if got == want && result.pcm_frames == pcm_frames {
			break
		}
		if got < want && src.vtable.busy_ != nil && src.vtable.busy_(src.obj) {
			break
		}
		if got > 0 {
			empty_loops = 0
		}
		if src.looping {
			// empty loop prevention. stop instead of keep going around
			empty_loops++
			if empty_loops > 2 {
				result.at_end = true
				break
			}
			src.vtable.seek_(src.obj, if src.loop_begin > src.range_begin { src.loop_begin } else { src.range_begin })
			result.looped = true
			continue
		}
		if src.next != nil {
			ds.current = src.next
			ds.current.vtable.seek_(ds.current.obj, ds.current.range_begin)
			continue
		}
		result.at_end = true
		break
	}
	return result
}

// skip skips `pcm_frames` frames and returns the amount of frames skipped.
pub fn (ds &DataSource) skip(pcm_frames int, scratch []f32) int {
	channels :: ds.format().channels
	block :: scratch.len / channels
	done := 0
	for done < pcm_frames {
		n :: if pcm_frames - done < block { pcm_frames - done } else { block }
		r :: ds.read(scratch.data, n)
		done += r.pcm_frames
		if r.at_end || r.pcm_frames == 0 {
			break
		}
	}
	return done
}

// data_source returns `w` as an infinite `DataSource`.
pub fn (w &Waveform) data_source() DataSource {
	return make_data_source(w, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			return (&Waveform(obj)).read(dst, pcm_frames)
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			(&Waveform(obj)).seek(pcm_frame)
			return true
		}
		format_: fn(obj &void) DataFormat {
			w :: &Waveform(obj)
			return DataFormat{
				channels:    w.config.channels
				sample_rate: w.config.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return 0
		}
		length_: fn(obj &void) i64 {
			return -1
		}
	})
}

// data_source returns `n` as an infinite `DataSource` of `sample_rate`.
pub fn (n &Noise) data_source(sample_rate int) DataSource {
	n.sample_rate = sample_rate
	return make_data_source(n, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			return (&Noise(obj)).read(dst, pcm_frames)
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			return true
		}
		format_: fn(obj &void) DataFormat {
			n :: &Noise(obj)
			return DataFormat{
				channels:    n.config.channels
				sample_rate: n.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return 0
		}
		length_: fn(obj &void) i64 {
			return -1
		}
	})
}
