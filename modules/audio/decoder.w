// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import io
$import audio.wav
$import audio.flac
$import audio.mp3
$import audio.ogg

c_probe_bytes :: 64 // bytes read to detect the encoding

pub enum EncodingFormat {
	unknown
	wav
	flac
	mp3
	vorbis // Ogg Vorbis
}

// encoding_from_path returns the encoding of the extension of `path`, or `.unknown`.
pub fn encoding_from_path(path string) EncodingFormat {
	lower :: path.to_lower(context.temp_allocator)
	return if lower.ends_with('.wav') || lower.ends_with('.wave') {
		EncodingFormat.wav
	} else if lower.ends_with('.flac') {
		EncodingFormat.flac
	} else if lower.ends_with('.mp3') {
		EncodingFormat.mp3
	} else if lower.ends_with('.ogg') || lower.ends_with('.oga') {
		EncodingFormat.vorbis
	} else {
		EncodingFormat.unknown
	}
}

// CodecInfo is the native format of an encoded stream.
pub struct CodecInfo {
	channels    int
	sample_rate int
	pcm_frames  i64 // `-1` if unknown
	bits        int // bits per sample of lossless encodings or `0` for lossy
	bitrate     int // bits per second or `0` if unknown
}

// DecodingBackend is a codec that `Decoder` can use. `open_` returns the decoder state `obj`.
pub struct DecodingBackend {
	name     string
	encoding EncodingFormat
	probe_   fn (head &u8, n int) bool
	open_    fn (r &io.Reader, a mem.Allocator) &void // `nil` on failure
	info_    fn (obj &void) CodecInfo
	read_    fn (obj &void, dst &f32, pcm_frames int) int
	seek_    fn (obj &void, pcm_frame i64) bool
	cursor_  fn (obj &void) i64
	free_    fn (obj &void)
}

// builtin_decoding_backends returns the codecs of the `audio` submodules.
pub fn builtin_decoding_backends() [4]DecodingBackend {
	return [4]DecodingBackend{
		wav_decoding_backend(),
		flac_decoding_backend(),
		mp3_decoding_backend(),
		vorbis_decoding_backend(),
	}
}

fn wav_decoding_backend() DecodingBackend {
	return DecodingBackend{
		name:     'wav'
		encoding: .wav
		probe_:   wav.is_wav
		open_:    fn(r &io.Reader, a mem.Allocator) &void {
			return wav.new_decoder(r, a) or { return nil }
		}
		info_:    fn(obj &void) CodecInfo {
			i :: (&wav.Decoder(obj)).info()
			return CodecInfo{
				channels:    i.channels
				sample_rate: i.sample_rate
				pcm_frames:  i.pcm_frames
				bits:        i.bits
				bitrate:     i.sample_rate * i.block_align * 8
			}
		}
		read_:    fn(obj &void, dst &f32, pcm_frames int) int {
			return (&wav.Decoder(obj)).read_f32(dst, pcm_frames)
		}
		seek_:    fn(obj &void, pcm_frame i64) bool {
			(&wav.Decoder(obj)).seek(pcm_frame) or { return false }
			return true
		}
		cursor_:  fn(obj &void) i64 {
			return (&wav.Decoder(obj)).cursor()
		}
		free_:    fn(obj &void) {
			(&wav.Decoder(obj)).free()
		}
	}
}

fn flac_decoding_backend() DecodingBackend {
	return DecodingBackend{
		name:     'flac'
		encoding: .flac
		probe_:   flac.is_flac
		open_:    fn(r &io.Reader, a mem.Allocator) &void {
			return flac.new_decoder(r, a) or { return nil }
		}
		info_:    fn(obj &void) CodecInfo {
			i :: (&flac.Decoder(obj)).info()
			return CodecInfo{
				channels:    i.channels
				sample_rate: i.sample_rate
				pcm_frames:  i.pcm_frames
				bits:        i.bits
				bitrate:     i.bitrate
			}
		}
		read_:    fn(obj &void, dst &f32, pcm_frames int) int {
			return (&flac.Decoder(obj)).read_f32(dst, pcm_frames)
		}
		seek_:    fn(obj &void, pcm_frame i64) bool {
			(&flac.Decoder(obj)).seek(pcm_frame) or { return false }
			return true
		}
		cursor_:  fn(obj &void) i64 {
			return (&flac.Decoder(obj)).cursor()
		}
		free_:    fn(obj &void) {
			(&flac.Decoder(obj)).free()
		}
	}
}

fn mp3_decoding_backend() DecodingBackend {
	return DecodingBackend{
		name:     'mp3'
		encoding: .mp3
		probe_:   mp3.is_mp3
		open_:    fn(r &io.Reader, a mem.Allocator) &void {
			return mp3.new_decoder(r, a) or { return nil }
		}
		info_:    fn(obj &void) CodecInfo {
			i :: (&mp3.Decoder(obj)).info()
			return CodecInfo{
				channels:    i.channels
				sample_rate: i.sample_rate
				pcm_frames:  i.pcm_frames
				bitrate:     i.bitrate
			}
		}
		read_:    fn(obj &void, dst &f32, pcm_frames int) int {
			return (&mp3.Decoder(obj)).read_f32(dst, pcm_frames)
		}
		seek_:    fn(obj &void, pcm_frame i64) bool {
			(&mp3.Decoder(obj)).seek(pcm_frame) or { return false }
			return true
		}
		cursor_:  fn(obj &void) i64 {
			return (&mp3.Decoder(obj)).cursor()
		}
		free_:    fn(obj &void) {
			(&mp3.Decoder(obj)).free()
		}
	}
}

fn vorbis_decoding_backend() DecodingBackend {
	return DecodingBackend{
		name:     'vorbis'
		encoding: .vorbis
		probe_:   ogg.is_ogg
		open_:    fn(r &io.Reader, a mem.Allocator) &void {
			return ogg.new_decoder(r, a) or { return nil }
		}
		info_:    fn(obj &void) CodecInfo {
			i :: (&ogg.Decoder(obj)).info()
			return CodecInfo{
				channels:    i.channels
				sample_rate: i.sample_rate
				pcm_frames:  i.pcm_frames
				bitrate:     i.bitrate
			}
		}
		read_:    fn(obj &void, dst &f32, pcm_frames int) int {
			return (&ogg.Decoder(obj)).read_f32(dst, pcm_frames)
		}
		seek_:    fn(obj &void, pcm_frame i64) bool {
			(&ogg.Decoder(obj)).seek(pcm_frame) or { return false }
			return true
		}
		cursor_:  fn(obj &void) i64 {
			return (&ogg.Decoder(obj)).cursor()
		}
		free_:    fn(obj &void) {
			(&ogg.Decoder(obj)).free()
		}
	}
}

@[params]
pub struct DecoderConfig {
	format      Format = .f32 // sample format of `read_pcm`
	channels    int
	sample_rate int
	encoding    EncodingFormat = .unknown // `.unknown` detects the encoding
	mix_mode    ChannelMixMode = .rectangular
	dither      DitherMode = .none
	algorithm   ResampleAlgorithm = .linear
	backends    []DecodingBackend // custom codecs are tried before the builtin ones
	allocator   mem.Allocator
}

// Decoder decodes WAV, FLAC, MP3, Ogg Vorbis or custom encodings
pub struct Decoder {
	config        DecoderConfig
	backend       DecodingBackend
	obj           &void
	native        CodecInfo
	output        DataFormat
	native_ds     DataSource
	reader        &SourceReader
	stream        &io.Reader
	owned         &io.Reader // owned if the decoder made the reader
	pcm_frame_pos i64 // output PCM frames read
	pcm_scratch   []f32
}

// new_decoder returns a heap allocated decoder of the encoded stream of `r`.
// NOTE: `r` must outlive the decoder
pub fn new_decoder(r &io.Reader, cfg DecoderConfig) !&Decoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	head := [c_probe_bytes]u8{}
	start :: i64(r.tell())
	n :: r.read(&head[0], c_probe_bytes) or { 0 }
	r.seek(u64(start))!
	builtins :: builtin_decoding_backends()
	for pass in 0..2 {
		count :: if pass == 0 { cfg.backends.len } else { builtins.len }
		for i in 0..count {
			backend :: if pass == 0 { cfg.backends[i] } else { builtins[i] }
			if cfg.encoding != .unknown && backend.encoding != cfg.encoding {
				continue
			}
			if cfg.encoding == .unknown && !backend.probe_(&head[0], n) {
				continue
			}
			obj :: backend.open_(r, alloc)
			if obj == nil {
				r.seek(u64(start))!
				continue
			}
			return new_backend_decoder(backend, obj, r, cfg, alloc)
		}
	}
	return error('audio: unsupported or invalid encoding')
}

fn new_backend_decoder(backend DecodingBackend, obj &void, r &io.Reader, cfg DecoderConfig, alloc mem.Allocator) !&Decoder {
	native :: backend.info_(obj)
	output :: DataFormat{
		format:      cfg.format
		channels:    if cfg.channels > 0 { cfg.channels } else { native.channels }
		sample_rate: if cfg.sample_rate > 0 { cfg.sample_rate } else { native.sample_rate }
	}
	d := &Decoder{
		config:      DecoderConfig{
			...cfg
			allocator: alloc
		}
		backend:     backend
		obj:         obj
		native:      native
		output:      output
		reader:      nil
		stream:      r
		owned:       nil
		pcm_scratch: []f32{len: c_block_pcm_frames * output.channels, @allocator: alloc}
		@allocator:  alloc
	}
	d.native_ds = make_data_source(d, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			dec :: &Decoder(obj)
			return dec.backend.read_(dec.obj, dst, pcm_frames)
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			dec :: &Decoder(obj)
			return dec.backend.seek_(dec.obj, pcm_frame)
		}
		format_: fn(obj &void) DataFormat {
			dec :: &Decoder(obj)
			return DataFormat{
				channels:    dec.native.channels
				sample_rate: dec.native.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			dec :: &Decoder(obj)
			return dec.backend.cursor_(dec.obj)
		}
		length_: fn(obj &void) i64 {
			return (&Decoder(obj)).native.pcm_frames
		}
	})
	d.reader = new_source_reader(
		source_format: d.native_ds.format()
		channels_out:  output.channels
		rate_out:      output.sample_rate
		algorithm:     cfg.algorithm
		mix_mode:      cfg.mix_mode
		allocator:     alloc
	) or {
		backend.free_(obj)
		d.pcm_scratch.free()
		alloc.free(d)
		return err
	}
	return d
}

// new_decoder_from_file returns a heap allocated decoder of the file at `path`.
pub fn new_decoder_from_file(path string, cfg DecoderConfig) !&Decoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	file := io.new_reader_from_file(path, alloc)!
	encoding :: if cfg.encoding == .unknown { encoding_from_path(path) } else { cfg.encoding }
	// extension is only a hint files may be named absurdly wrong - so we still probe for the format
	d := new_decoder(file, DecoderConfig{
		...cfg
		encoding:  encoding
		allocator: alloc
	}) or {
		if encoding == .unknown || cfg.encoding != .unknown {
			file.free()
			return err
		}
		file.seek(u64(0)) or {}
		new_decoder(file, DecoderConfig{
			...cfg
			allocator: alloc
		}) or {
			file.free()
			return err
		}
	}
	d.owned = file
	return d
}

// new_decoder_from_memory returns a heap allocated decoder of the encoded `data`.
// NOTE: `data` must outlive the decoder
pub fn new_decoder_from_memory(data []u8, cfg DecoderConfig) !&Decoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	m := io.new_reader_from_bytes(data, alloc)!
	d := new_decoder(m, DecoderConfig{
		...cfg
		allocator: alloc
	}) or {
		m.free()
		return err
	}
	d.owned = m
	return d
}

// free frees `d` and closes any associated file.
pub fn (d &Decoder) free() {
	alloc :: d.config.allocator
	d.backend.free_(d.obj)
	d.reader.free()
	d.pcm_scratch.free()
	if d.owned != nil {
		d.owned.free()
	}
	alloc.free(d)
}

// encoding returns the encoding format of the stream.
pub fn (d &Decoder) encoding() EncodingFormat {
	return d.backend.encoding
}

// native_info returns the native codec format information of the stream.
pub fn (d &Decoder) native_info() CodecInfo {
	return d.native
}

// output_format returns the format `d` decodes to.
pub fn (d &Decoder) output_format() DataFormat {
	return d.output
}

// length returns the length in output frames, or `-1` if unknown.
pub fn (d &Decoder) length() i64 {
	if d.native.pcm_frames < 0 {
		return -1
	}
	return d.native.pcm_frames * i64(d.output.sample_rate) / i64(d.native.sample_rate)
}

// cursor returns the position in output PCM frames.
pub fn (d &Decoder) cursor() i64 {
	return d.pcm_frame_pos
}

// read_f32 reads up to `pcm_frames` output frames as interleaved `f32` into `dst` and returns frames read.
pub fn (d &Decoder) read_f32(dst &f32, pcm_frames int) int {
	r :: d.reader.read(&d.native_ds, dst, pcm_frames, 1.0)
	d.pcm_frame_pos += i64(r.pcm_frames)
	return r.pcm_frames
}

// read_pcm reads up to `pcm_frames` output frames in the sample format of config into `dst` and returns frames read.
pub fn (d &Decoder) read_pcm(dst &void, pcm_frames int) int {
	if d.config.format == .f32 {
		return d.read_f32(&f32(dst), pcm_frames)
	}
	channels :: d.output.channels
	bytes :: pcm_frame_bytes(d.config.format, channels)
	rng := LCG{}
	done := 0
	for done < pcm_frames {
		chunk :: if pcm_frames - done < c_block_pcm_frames { pcm_frames - done } else { c_block_pcm_frames }
		got :: d.read_f32(d.pcm_scratch.data, chunk)
		to :: &u8(dst) + isize(done * bytes)
		f32_to_pcm(to, d.config.format, d.pcm_scratch.data, i64(got * channels), d.config.dither, &rng)
		done += got
		if got < chunk {
			break
		}
	}
	return done
}

// seek seeks to output frame `pcm_frame`.
pub fn (d &Decoder) seek(pcm_frame i64) ! {
	native_pcm_frame :: pcm_frame * i64(d.native.sample_rate) / i64(d.output.sample_rate)
	d.native_ds.seek(native_pcm_frame)!
	d.reader.reset()
	d.pcm_frame_pos = pcm_frame
}

// data_source returns `d` as a `DataSource` of output frames.
pub fn (d &Decoder) data_source() DataSource {
	return make_data_source(d, DataSourceVTable{
		read_:   fn(obj &void, dst &f32, pcm_frames int) int {
			return (&Decoder(obj)).read_f32(dst, pcm_frames)
		}
		seek_:   fn(obj &void, pcm_frame i64) bool {
			(&Decoder(obj)).seek(pcm_frame) or { return false }
			return true
		}
		format_: fn(obj &void) DataFormat {
			dec :: &Decoder(obj)
			return DataFormat{
				channels:    dec.output.channels
				sample_rate: dec.output.sample_rate
			}
		}
		cursor_: fn(obj &void) i64 {
			return (&Decoder(obj)).pcm_frame_pos
		}
		length_: fn(obj &void) i64 {
			return (&Decoder(obj)).length()
		}
	})
}

// decode_all returns a new `AudioBuffer` of all frames decoded from `d`.
pub fn (d &Decoder) decode_all() !&AudioBuffer {
	alloc :: d.config.allocator
	channels :: d.output.channels
	data := []f32{cap: if d.length() > 0 { int(d.length()) * channels } else { 0 }, @allocator: alloc}
	block := []f32{len: c_block_pcm_frames * channels, @allocator: alloc}
	defer {
		block.free()
	}
	for {
		got :: d.read_f32(block.data, c_block_pcm_frames)
		for i in 0..got * channels {
			data << block[i]
		}
		if got < c_block_pcm_frames {
			break
		}
	}
	b := new_audio_buffer(
		channels:    channels
		sample_rate: d.output.sample_rate
		data:        data
		allocator:   alloc
	) or {
		data.free()
		return err
	}
	b.owns_data = true
	return b
}

// decode_file returns a new `AudioBuffer` of all frames decoded from the file at `path`.
pub fn decode_file(path string, cfg DecoderConfig) !&AudioBuffer {
	d := new_decoder_from_file(path, cfg)!
	defer {
		d.free()
	}
	return d.decode_all()
}

// decode_memory returns a new `AudioBuffer` of all frames decoded from the encoded `data`.
pub fn decode_memory(data []u8, cfg DecoderConfig) !&AudioBuffer {
	d := new_decoder_from_memory(data, cfg)!
	defer {
		d.free()
	}
	return d.decode_all()
}
