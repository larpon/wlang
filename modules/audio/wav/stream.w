// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import io
$import encoding.binary

c_stream_bytes :: 16384 // bytes converted per read or write call

// is_wav returns `true` if the `n` bytes at `head` start a RIFF/WAVE file.
pub fn is_wav(head &u8, n int) bool {
	return n >= 12 && tag_eq(head, 0, 'RIFF') && tag_eq(head, 8, 'WAVE')
}

// Decoder reads samples of a WAV file from an `io.Reader`.
pub struct Decoder {
	reader           &io.Reader
	format_info      Info
	pcm_frame_cursor i64
	buffer           []u8
	allocator        mem.Allocator
}

// new_decoder returns a heap allocated `Decoder` of the WAV file in `r`.
pub fn new_decoder(r &io.Reader, a mem.Allocator) !&Decoder {
	alloc :: __pick_allocator(a, context.@allocator)
	head := [12]u8{}
	r.read_full(&head[0], 12)!
	if !is_wav(&head[0], 12) {
		return error('not a WAV file')
	}
	// walk the chunks to the data chunk and parse the fmt chunk with `parse`
	fmt_chunk := [48]u8{}
	fmt_len := 0
	off := i64(12)
	for {
		chunk := [8]u8{}
		r.read_full(&chunk[0], 8)!
		size :: i64(binary.read_le_u32_ptr(&chunk[0], 4))
		if tag_eq(&chunk[0], 0, 'fmt ') {
			if size < 16 || size > 40 {
				return error('unsupported fmt chunk of ${size} bytes'@error)
			}
			r.read_full(&fmt_chunk[8], int(size))!
			for i in 0..8 {
				fmt_chunk[i] = chunk[i]
			}
			fmt_len = int(size) + 8
			if size & 1 == 1 {
				r.seek(u64(off + 8 + size + 1))!
			}
		} else if tag_eq(&chunk[0], 0, 'data') {
			if fmt_len == 0 {
				return error('data chunk before fmt chunk')
			}
			// a minimal header of the fmt chunk and the data chunk header for `parse`
			total := (if r.has_size() { i64(r.size()) } else { i64(-1) })
			if total < 0 || size != 0xFFFFFFFF && off + 8 + size < total {
				total = off + 8 + size
			}
			header := []u8{len: 12 + fmt_len + 8, @allocator: alloc}
			for i in 0..12 {
				header[i] = head[i]
			}
			for i in 0..fmt_len {
				header[12 + i] = fmt_chunk[i]
			}
			for i in 0..8 {
				header[12 + fmt_len + i] = chunk[i]
			}
			parsed := parse(header.data, header.len, i64(header.len) + (total - off - 8)) or {
				header.free()
				return err
			}
			header.free()
			return &Decoder{
				reader:      r
				format_info: Info{
					...parsed
					data_off: off + 8
				}
				buffer:      []u8{len: c_stream_bytes, @allocator: alloc}
				allocator:   alloc
				@allocator:  alloc
			}
		} else {
			r.seek(u64(off + 8 + size + (size & 1)))!
		}
		off = i64(r.tell())
	}
	return error('no data chunk')
}

// info returns the format of the file.
pub fn (d &Decoder) info() Info {
	return d.format_info
}

// read_f32 reads up to `pcm_frames` interleaved frames into `dst` and returns number of frames read, or `0` at end.
pub fn (d &Decoder) read_f32(dst &f32, pcm_frames int) int {
	align :: d.format_info.block_align
	left :: d.format_info.pcm_frames - d.pcm_frame_cursor
	want := if i64(pcm_frames) < left { pcm_frames } else { int(left) }
	done := 0
	for done < want {
		chunk_pcm_frames := (want - done)
		if chunk_pcm_frames * align > d.buffer.len {
			chunk_pcm_frames = d.buffer.len / align
		}
		got :: (d.reader.read(d.buffer.data, chunk_pcm_frames * align) or { 0 }) / align
		size :: d.format_info.bits / 8
		for i in 0..got * d.format_info.channels {
			dst[done * d.format_info.channels + i] = decode_at(&d.buffer[i * size], d.format_info.format, d.format_info.bits)
		}
		done += got
		d.pcm_frame_cursor += i64(got)
		if got < chunk_pcm_frames {
			break
		}
	}
	return done
}

// seek seeks to frame `pcm_frame`.
pub fn (d &Decoder) seek(pcm_frame i64) ! {
	if pcm_frame < 0 || pcm_frame > d.format_info.pcm_frames {
		return error('seek to frame ${pcm_frame} of ${d.format_info.pcm_frames}'@error)
	}
	d.reader.seek(u64(d.format_info.data_off + pcm_frame * i64(d.format_info.block_align)))!
	d.pcm_frame_cursor = pcm_frame
}

// cursor returns frame position.
pub fn (d &Decoder) cursor() i64 {
	return d.pcm_frame_cursor
}

// free frees `d`.
pub fn (d &Decoder) free() {
	alloc :: d.allocator
	d.buffer.free()
	alloc.free(d)
}

// EncoderConfig configures `new_encoder`.
@[params]
pub struct EncoderConfig {
	channels    int = 2
	sample_rate int = 44100
	bits        int = 16
	format      Format = .pcm
	allocator   mem.Allocator
}

// Encoder writes samples to a WAV file in an `io.Writer`. `finish` completes the header.
pub struct Encoder {
	writer     &io.Writer
	config     EncoderConfig
	pcm_frames i64
	start      i64
	buffer     []u8
	allocator  mem.Allocator
}

// new_encoder returns a heap allocated `Encoder` that writes to `w`. `w` must be seekable.
pub fn new_encoder(w &io.Writer, cfg EncoderConfig) !&Encoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	header := []u8{len: c_max_header_len, @allocator: alloc}
	defer {
		header.free()
	}
	write_header(header.data, cfg.format, cfg.channels, cfg.sample_rate, cfg.bits, i64(0))!
	start :: i64(w.tell())
	w.write(header.data, header_len(cfg.format, cfg.channels))!
	return &Encoder{
		writer:     w
		config:     EncoderConfig{
			...cfg
			allocator: alloc
		}
		start:      start
		buffer:     []u8{len: c_stream_bytes, @allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
}

// write_f32 writes and encodes `pcm_frames` interleaved frames of samples in -1.0..1.0 at `src`.
pub fn (e &Encoder) write_f32(src &f32, pcm_frames int) ! {
	cfg :: e.config
	size :: cfg.bits / 8
	align :: size * cfg.channels
	done := 0
	for done < pcm_frames {
		chunk :: if (pcm_frames - done) * align > e.buffer.len { e.buffer.len / align } else { pcm_frames - done }
		for i in 0..chunk * cfg.channels {
			put_sample(&e.buffer[i * size], cfg.format, cfg.bits, src[done * cfg.channels + i])
		}
		e.writer.write(e.buffer.data, chunk * align)!
		done += chunk
	}
	e.pcm_frames += i64(pcm_frames)
}

// finish finishes the stream and writes the frame count to the header.
pub fn (e &Encoder) finish() ! {
	cfg :: e.config
	header := []u8{len: c_max_header_len, @allocator: e.allocator}
	defer {
		header.free()
	}
	write_header(header.data, cfg.format, cfg.channels, cfg.sample_rate, cfg.bits, e.pcm_frames)!
	end :: i64(e.writer.tell())
	e.writer.seek(u64(e.start))!
	e.writer.write(header.data, header_len(cfg.format, cfg.channels))!
	e.writer.seek(u64(end))!
}

// free frees `e`.
pub fn (e &Encoder) free() {
	alloc :: e.allocator
	e.buffer.free()
	alloc.free(e)
}
