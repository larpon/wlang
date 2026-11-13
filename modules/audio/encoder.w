// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import io
$import audio.wav
$import audio.flac
$import audio.mp3
$import audio.ogg

@[params]
pub struct EncoderConfig {
	encoding    EncodingFormat = .wav // `.unknown` selects the encoding of the file extension in `new_encoder_to_file`
	format      Format = .s16 // sample format of `.wav` and `.flac` with `.f32` for float WAV and 24 bit FLAC
	channels    int = 2
	sample_rate int = c_default_sample_rate
	bitrate     int = 192 // kbit/s of `.mp3`
	quality     f32 = f32(0.5) // quality of `.vorbis` in -0.1..1.0
	level       int = 5 // compression level of `.flac` in 0..8
	allocator   mem.Allocator
}

// Encoder encodes interleaved frames to WAV, FLAC, MP3 or Ogg Vorbis.
pub struct Encoder {
	config     EncoderConfig
	writer     &io.Writer
	owned      &io.Writer // owned if encoder made the writer
	wav        &wav.Encoder
	flac       &flac.Encoder
	mp3        &mp3.Encoder
	vorbis     &ogg.Encoder
	scratch    []f32
	pcm_frames i64
}

// new_encoder returns a heap allocated encoder that writes to `w`. `w` must be seekable and outlive the encoder.
pub fn new_encoder(w &io.Writer, cfg EncoderConfig) !&Encoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported encoder format ${cfg.channels} channels at ${cfg.sample_rate} Hz'@error)
	}
	e := &Encoder{
		config:     EncoderConfig{
			...cfg
			allocator: alloc
		}
		writer:     w
		owned:      nil
		wav:        nil
		flac:       nil
		mp3:        nil
		vorbis:     nil
		scratch:    []f32{len: c_block_pcm_frames * cfg.channels, @allocator: alloc}
		@allocator: alloc
	}
	e.open_codec(w, cfg, alloc) or {
		e.scratch.free()
		alloc.free(e)
		return err
	}
	return e
}

fn (e &Encoder) open_codec(w &io.Writer, cfg EncoderConfig, alloc mem.Allocator) ! {
	match cfg.encoding {
		.wav {
			if cfg.format == .unknown {
				return error('audio: unknown sample format')
			}
			e.wav = wav.new_encoder(w,
				channels:    cfg.channels
				sample_rate: cfg.sample_rate
				bits:        cfg.format.bytes() * 8
				format:      if cfg.format == .f32 { .float } else { .pcm }
				allocator:   alloc
			)!
		}
		.flac {
			bits :: match cfg.format {
				.u8 { 8 }
				.s16 { 16 }
				else { 24 }
			}
			e.flac = flac.new_encoder(w,
				channels:    cfg.channels
				sample_rate: cfg.sample_rate
				bits:        bits
				level:       cfg.level
				allocator:   alloc
			)!
		}
		.mp3 {
			e.mp3 = mp3.new_encoder(w,
				channels:    cfg.channels
				sample_rate: cfg.sample_rate
				bitrate:     cfg.bitrate
				allocator:   alloc
			)!
		}
		.vorbis {
			e.vorbis = ogg.new_encoder(w,
				channels:    cfg.channels
				sample_rate: cfg.sample_rate
				quality:     cfg.quality
				allocator:   alloc
			)!
		}
		.unknown {
			return error('audio: unknown encoding')
		}
	}
}

// new_encoder_to_file returns a heap allocated encoder that writes to a new file at `path`.
pub fn new_encoder_to_file(path string, cfg EncoderConfig) !&Encoder {
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	encoding :: if cfg.encoding == .unknown { encoding_from_path(path) } else { cfg.encoding }
	file := io.new_writer_to_file(path, alloc)!
	e := new_encoder(file, EncoderConfig{
		...cfg
		encoding:  encoding
		allocator: alloc
	}) or {
		file.free()
		return err
	}
	e.owned = file
	return e
}

// write_f32 writes and encodes `pcm_frames` interleaved `f32` frames of `src`.
pub fn (e &Encoder) write_f32(src &f32, pcm_frames int) ! {
	match e.config.encoding {
		.wav { e.wav.write_f32(src, pcm_frames)! }
		.flac { e.flac.write_f32(src, pcm_frames)! }
		.mp3 { e.mp3.write_f32(src, pcm_frames)! }
		.vorbis { e.vorbis.write_f32(src, pcm_frames)! }
		.unknown {}
	}
	e.pcm_frames += i64(pcm_frames)
}

// write_pcm writes and encodes `pcm_frames` interleaved frames of `format` at `src`.
pub fn (e &Encoder) write_pcm(src &void, format Format, pcm_frames int) ! {
	if format == .f32 {
		e.write_f32(&f32(src), pcm_frames)!
		return
	}
	channels :: e.config.channels
	bytes :: pcm_frame_bytes(format, channels)
	done := 0
	for done < pcm_frames {
		chunk :: if pcm_frames - done < c_block_pcm_frames { pcm_frames - done } else { c_block_pcm_frames }
		pcm_to_f32(e.scratch.data, &u8(src) + isize(done * bytes), format, i64(chunk * channels))
		e.write_f32(e.scratch.data, chunk)!
		done += chunk
	}
}

// pcm_frames_written returns frames encoded so far.
pub fn (e &Encoder) pcm_frames_written() i64 {
	return e.pcm_frames
}

// finish finishes the stream of `e`.
// finishC should be called once after last write.
pub fn (e &Encoder) finish() ! {
	match e.config.encoding {
		.wav { e.wav.finish()! }
		.flac { e.flac.finish()! }
		.mp3 { e.mp3.finish()! }
		.vorbis { e.vorbis.finish()! }
		.unknown {}
	}
}

// free frees `e` and closes its file.
pub fn (e &Encoder) free() {
	alloc :: e.config.allocator
	match e.config.encoding {
		.wav { e.wav.free() }
		.flac { e.flac.free() }
		.mp3 { e.mp3.free() }
		.vorbis { e.vorbis.free() }
		.unknown {}
	}
	if e.owned != nil {
		e.owned.free()
	}
	e.scratch.free()
	alloc.free(e)
}

// encode_file encodes all frames of `b` to a new file at `path`.
pub fn encode_file(path string, b &AudioBuffer, cfg EncoderConfig) ! {
	e := new_encoder_to_file(path, EncoderConfig{
		...cfg
		channels:    b.channels
		sample_rate: b.sample_rate
	})!
	defer {
		e.free()
	}
	e.write_f32(b.data.data, int(b.pcm_frames))!
	e.finish()!
}
